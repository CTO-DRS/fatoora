import 'dart:typed_data';

import 'scan_attachments_sheet.dart';
import '../services/docs_summary_pdf_service.dart';
import '../services/pdf_image_share.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../invoices/recurring_schedule.dart';
import '../database/db_helper.dart';
import '../models/invoice.dart';
import '../models/payment.dart';
import '../models/receipt_voucher.dart';
import '../security/access_control.dart';
import '../services/invoices_provider.dart';
import '../services/pdf_service.dart';
import '../services/settings_provider.dart';
import '../utils/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/invoice_card.dart';
import '../widgets/ui_kit.dart';
import 'command_center_screen.dart';
import 'open_editor.dart';
import 'pdf_preview_screen.dart';

/// شاشة المستندات: بحث + حبوب فلترة + ترتيب + قائمة بطاقات
/// حديثة بحركة دخول متدرجة، مع الحذف والتراجع وكل الإجراءات.
/// فواتير مؤهلة للسداد الجماعي: فاتورة غير مسودة ولا ملغاة ولها متبقٍ.
List<InvoiceDoc> payableDocs(List<InvoiceDoc> picked) => [
  for (final d in picked)
    if (d.docType == DocType.invoice &&
        !d.isDraft &&
        d.docStatus != DocStatus.cancelled &&
        d.remaining > 0.004)
      d,
];

class DocumentsScreen extends StatefulWidget {
  const DocumentsScreen({super.key});

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// تنفيذ إجراءات بطاقة المستند (تصدير/مشاركة/نسخ/تحويل/حذف) —
  /// مع فحص صلاحية صارم قبل أي إجراء كتابة: إنشاء المستندات
  /// للنسخ والتحويل والإشعارات والاعتماد والتكرار، وحذف المستندات
  /// للحذف. القائمة مُرشّحة أصلاً وهذا فحص الدفاع الثانوي.
  /// التحديد المتعدد: معرّفات المستندات المحدّدة.
  final Set<int> _sel = {};

  void _toggle(InvoiceDoc d) {
    final id = d.id;
    if (id == null) return;
    setState(() => _sel.contains(id) ? _sel.remove(id) : _sel.add(id));
  }

  Future<void> _shareSelectedImage(List<InvoiceDoc> all) async {
    final picked = all.where((d) => _sel.contains(d.id)).toList();
    if (picked.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final org = context.read<SettingsProvider>().org;
      final b = await DocsSummaryPdfService.build(picked, org: org);
      await PdfImageShare.share(b, baseName: 'ملخص المستندات');
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('تعذر توليد الصورة')),
      );
    }
  }

  Future<void> _shareSelectedPdf(List<InvoiceDoc> all) async {
    final picked = all.where((d) => _sel.contains(d.id)).toList();
    if (picked.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final org = context.read<SettingsProvider>().org;
      final b = await DocsSummaryPdfService.build(picked, org: org);
      await Printing.sharePdf(
        bytes: Uint8List.fromList(b),
        filename: 'ملخص المستندات.pdf',
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('تعذر توليد الملخص')),
      );
    }
  }

  /// تسجيل سداد المتبقي كاملاً للمحدد بسند قبض لكل فاتورة (يقيّد في الدفتر).
  /// يطلب تأكيداً صريحاً بالمبالغ وطريقة الدفع قبل أي كتابة.
  Future<void> _payAllSelected(List<InvoiceDoc> all) async {
    final list = payableDocs(all.where((d) => _sel.contains(d.id)).toList());
    final messenger = ScaffoldMessenger.of(context);
    if (list.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('لا توجد فواتير غير مسددة في التحديد')),
      );
      return;
    }
    final totals = <String, double>{};
    for (final d in list) {
      totals[d.currency] = (totals[d.currency] ?? 0) + d.remaining;
    }
    var method = PaymentMethod.cash;
    final ok = await showDialog<PaymentMethod>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('تسجيل السداد الكامل'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${list.length} فاتورة، المبلغ المتبقي:'),
                for (final e in totals.entries)
                  Text(
                    '${e.value.toStringAsFixed(2)} ${e.key.isEmpty ? 'ر.س' : e.key}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                const SizedBox(height: 8),
                DropdownButton<PaymentMethod>(
                  key: const Key('bulk_pay_method'),
                  value: method,
                  isExpanded: true,
                  items: [
                    for (final m in PaymentMethod.values)
                      DropdownMenuItem(value: m, child: Text(m.label)),
                  ],
                  onChanged: (v) => setS(() => method = v ?? method),
                ),
                const SizedBox(height: 4),
                const Text(
                  'يُنشأ سند قبض لكل فاتورة ويُقيَّد في الدفتر.',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                key: const Key('bulk_pay_confirm'),
                onPressed: () => Navigator.pop(ctx, method),
                child: const Text('تأكيد وتسجيل'),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok == null || !mounted) return;
    final db = DbHelper.instance;
    final provider = context.read<InvoicesProvider>();
    final today = DateTime.now().toIso8601String().substring(0, 10);
    var done = 0;
    String? failed;
    for (final d in list) {
      try {
        await db.saveReceiptVoucher(
          ReceiptVoucher(
            number: await db.nextReceiptNumber(),
            dateIso: today,
            payerName: d.clientName.trim().isEmpty ? d.docNumber : d.clientName,
            amount: d.remaining,
            currency: d.currency.isEmpty ? 'ر.س' : d.currency,
            method: ok,
            purpose: 'سداد ${d.docNumber}',
            invoiceRef: d.docNumber,
          ),
          applyToInvoice: true,
        );
        await provider.refreshInvoice(d.id);
        done++;
      } catch (_) {
        failed = d.docNumber;
        break;
      }
    }
    if (!mounted) return;
    setState(_sel.clear);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          failed == null
              ? 'سُجّل سداد $done فاتورة'
              : 'سُجّل $done وتوقف عند $failed',
        ),
      ),
    );
  }

  Future<void> _handleAction(InvoiceDoc doc, String action) async {
    final provider = context.read<InvoicesProvider>();
    final session = context.read<AccessSession>();
    const createActions = {
      'duplicate',
      'convert',
      'credit',
      'debit',
      'finalize',
      'recurring',
    };
    if (createActions.contains(action) &&
        !session.can(AppPermission.createDocuments)) {
      _toast('لا تملك صلاحية إنشاء المستندات');
      return;
    }
    if (action == 'delete' && !session.can(AppPermission.deleteDocuments)) {
      _toast('لا تملك صلاحية حذف المستندات');
      return;
    }
    switch (action) {
      case 'attachments':
        if (doc.id != null) {
          await showScanAttachments(
            context,
            linkedType: 'invoice',
            linkedId: doc.id!,
            label: '${doc.docType.label} ${doc.docNumber}',
          );
        }
        break;
      case 'pdf':
        final full = await provider.getFull(doc.id!);
        if (full == null) {
          _toast('تعذر فتح المستند');
          return;
        }
        if (!mounted) return;
        await Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => PdfPreviewScreen(doc: full)));
        break;
      case 'share':
        final full = await provider.getFull(doc.id!);
        if (full == null) {
          _toast('تعذر فتح المستند');
          return;
        }
        if (!mounted) return;
        final settings = context.read<SettingsProvider>();
        final bytes = await PdfService.buildPdf(
          full,
          org: settings.org,
          options: PdfTemplateOptions(
            template: settings.pdfTemplate,
            paperSize: settings.pdfPaperSize,
            headerColorInt: settings.headerColor,
            secondaryColorInt: settings.secondaryColor,
            a4MarginMm: settings.a4MarginMm,
            thermalMarginMm: settings.thermalMarginMm,
            fontScale: settings.fontScale,
            logoBytes: settings.logoBytes,
            showUnitColumn: settings.showUnitColumn,
            showWholesaleColumns: settings.showWholesaleColumns,
            showNotesColumn: settings.showNotesColumn,
            showPaymentsTable: settings.showPaymentsTable,
          ),
        );
        try {
          await Printing.sharePdf(
            bytes: bytes,
            filename: PdfService.fileName(full),
          );
        } catch (_) {
          _toast('تعذر إنشاء ملف PDF');
        }
        break;
      case 'duplicate':
        final copy = await provider.duplicate(doc);
        _toast(
          copy == null
              ? 'تعذر إنشاء النسخة'
              : 'تم إنشاء النسخة: ${copy.docNumber}',
        );
        break;
      case 'convert':
        final converted = await provider.duplicate(
          doc,
          asType: DocType.invoice,
        );
        _toast(
          converted == null
              ? 'تعذر التحويل إلى فاتورة'
              : 'تم إنشاء فاتورة: ${converted.docNumber}',
        );
        break;
      case 'credit':
      case 'debit':
        final noteType = action == 'credit'
            ? DocType.creditNote
            : DocType.debitNote;
        final note = await provider.createNote(doc, noteType);
        _toast(
          note == null
              ? 'تعذر إنشاء الإشعار'
              : 'تم إنشاء ${noteType.label}: ${note.docNumber} — عدّل أسطره من المحرر',
        );
        break;
      case 'finalize':
        final fin = await provider.finalizeDraft(doc);
        _toast(fin ? 'تم اعتماد المسودة' : 'تعذر اعتماد المسودة');
        break;
      case 'recurring':
        final freq = await showDialog<RecurFrequency>(
          context: context,
          builder: (dCtx) => SimpleDialog(
            title: const Text('تكرار الفاتورة'),
            children: [
              for (final f in RecurFrequency.values)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(dCtx, f),
                  child: Text(f.label),
                ),
            ],
          ),
        );
        if (freq != null) {
          final ok = await provider.makeRecurring(doc, freq);
          _toast(
            ok ? 'ستُنشأ مسودة ${freq.label} تلقائياً' : 'تعذر تفعيل التكرار',
          );
        }
        break;
      case 'delete':
        final ok = await showDialog<bool>(
          context: context,
          builder: (dCtx) => AlertDialog(
            title: const Text('حذف المستند'),
            content: Text(
              'سيتم حذف ${doc.docType.label} ${doc.docNumber} نهائياً. هل تريد المتابعة؟',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dCtx, false),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dCtx, true),
                child: const Text('حذف'),
              ),
            ],
          ),
        );
        if (ok == true) {
          final done = await provider.deleteInvoice(doc.id!);
          if (done && mounted) {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(
                  content: Text('تم حذف ${doc.docType.label} ${doc.docNumber}'),
                  duration: const Duration(seconds: 5),
                  action: SnackBarAction(
                    label: 'تراجع',
                    onPressed: () async {
                      final restored = await provider.restoreInvoice(doc);
                      if (mounted && restored) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('تم استعادة المستند')),
                        );
                      }
                    },
                  ),
                ),
              );
          } else {
            _toast(done ? 'تم الحذف' : 'تعذر الحذف');
          }
        }
        break;
    }
  }

  /// ورقة اختيار ترتيب القائمة.
  void _showSortSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Consumer<InvoicesProvider>(
          builder: (context, p, _) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  'ترتيب القائمة',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
              ),
              for (final option in const [
                (DocSort.newest, 'الأحدث تعديلاً أولاً'),
                (DocSort.oldest, 'الأقدم أولاً'),
                (DocSort.amountDesc, 'الأعلى مبلغاً أولاً'),
                (DocSort.amountAsc, 'الأقل مبلغاً أولاً'),
                (DocSort.client, 'حسب اسم العميل (أ - ي)'),
              ])
                ListTile(
                  leading: Icon(
                    p.sort == option.$1
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    color: Theme.of(sheetCtx).colorScheme.primary,
                    size: 20,
                  ),
                  title: Text(option.$2),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    context.read<InvoicesProvider>().setSort(option.$1);
                  },
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(_sel.isEmpty ? 'المستندات' : 'محدد: ${_sel.length}'),
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        leading: _sel.isEmpty
            ? null
            : IconButton(
                key: const Key('docs_sel_clear'),
                icon: const Icon(Icons.close_rounded),
                tooltip: 'إلغاء التحديد',
                onPressed: () => setState(_sel.clear),
              ),
        actions: _sel.isNotEmpty
            ? [
                IconButton(
                  key: const Key('docs_sel_all'),
                  icon: const Icon(Icons.select_all_rounded),
                  tooltip: 'تحديد الكل',
                  onPressed: () => setState(() {
                    for (final d in context.read<InvoicesProvider>().invoices) {
                      if (d.id != null) _sel.add(d.id!);
                    }
                  }),
                ),
                IconButton(
                  key: const Key('docs_sel_pay'),
                  icon: const Icon(Icons.price_check_rounded),
                  tooltip: 'تسجيل سداد المحدد',
                  onPressed: () => _payAllSelected(
                    context.read<InvoicesProvider>().invoices,
                  ),
                ),
                IconButton(
                  key: const Key('docs_sel_image'),
                  icon: const Icon(Icons.image_rounded),
                  tooltip: 'ملخص كصورة',
                  onPressed: () => _shareSelectedImage(
                    context.read<InvoicesProvider>().invoices,
                  ),
                ),
                IconButton(
                  key: const Key('docs_sel_pdf'),
                  icon: const Icon(Icons.picture_as_pdf_rounded),
                  tooltip: 'ملخص PDF للمحدد',
                  onPressed: () => _shareSelectedPdf(
                    context.read<InvoicesProvider>().invoices,
                  ),
                ),
              ]
            : [
                IconButton(
                  icon: const Icon(Icons.terminal_rounded),
                  tooltip: 'مركز الأوامر والبحث الشامل',
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const CommandCenterScreen(),
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.sort_rounded),
                  tooltip: 'ترتيب القائمة',
                  onPressed: _showSortSheet,
                ),
                IconButton(
                  icon: const Icon(Icons.refresh_rounded),
                  tooltip: 'تحديث',
                  onPressed: () => context.read<InvoicesProvider>().load(),
                ),
              ],
      ),
      body: Consumer<InvoicesProvider>(
        builder: (context, provider, _) {
          if (provider.loading && provider.totalCount == 0) {
            return const Center(child: CircularProgressIndicator());
          }
          if (provider.error != null) {
            return EmptyState(
              title: 'حدث خطأ',
              message: provider.error!,
              isError: true,
              actionLabel: 'إعادة المحاولة',
              onAction: provider.load,
            );
          }
          if (provider.totalCount == 0) {
            return EmptyState(
              title: 'لا توجد مستندات بعد',
              message:
                  'ابدأ بإنشاء أول فاتورة أو جدول جرد، وكل البيانات تُحفظ محلياً على جهازك دون إنترنت.',
              icon: Icons.receipt_long_outlined,
              actionLabel: 'إنشاء مستند',
              onAction: () => showNewDocSheet(context),
            );
          }
          final docs = provider.invoices;
          return Column(
            children: [
              // شريط البحث.
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) =>
                      context.read<InvoicesProvider>().setQuery(v),
                  decoration:
                      AppTheme.fieldOf(
                        context,
                        'ابحث برقم المستند أو اسم العميل',
                        icon: Icons.search_rounded,
                      ).copyWith(
                        suffixIcon: _searchCtrl.text.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.close_rounded, size: 18),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  context.read<InvoicesProvider>().setQuery('');
                                },
                              ),
                      ),
                ),
              ),
              const SizedBox(height: 6),
              // حبوب الفلترة.
              FilterPills<DocFilter>(
                selected: provider.filter,
                onSelect: (v) => provider.setFilter(v),
                items: const [
                  (DocFilter.all, 'الكل', Icons.apps_rounded),
                  (DocFilter.invoice, 'فواتير', Icons.receipt_long_rounded),
                  (DocFilter.quotation, 'عروض', Icons.request_quote_rounded),
                  (DocFilter.inventory, 'جرد', Icons.inventory_2_rounded),
                  (DocFilter.zatca, 'مختومة', Icons.verified_outlined),
                ],
              ),
              const SizedBox(height: 4),
              Expanded(
                child: docs.isEmpty
                    ? EmptyState(
                        title: 'لا توجد نتائج',
                        message: provider.query.trim().isEmpty
                            ? 'لا توجد مستندات من هذا النوع بعد.'
                            : 'لم نجد مستنداً يطابق كلمة البحث.',
                        icon: Icons.search_off_rounded,
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(0, 4, 0, 96),
                        itemCount: docs.length,
                        itemBuilder: (context, i) => StaggeredEntrance(
                          index: i,
                          child: Builder(
                            builder: (cardCtx) {
                              final session = cardCtx.watch<AccessSession>();
                              return InvoiceCard(
                                doc: docs[i],
                                selected: _sel.contains(docs[i].id),
                                onLongPress: () => _toggle(docs[i]),
                                onOpen: () => _sel.isNotEmpty
                                    ? _toggle(docs[i])
                                    : openEditor(context, existing: docs[i]),
                                onAction: (a) => _handleAction(docs[i], a),
                                canCreateDocuments: session.can(
                                  AppPermission.createDocuments,
                                ),
                                canDeleteDocuments: session.can(
                                  AppPermission.deleteDocuments,
                                ),
                              );
                            },
                          ),
                        ),
                      ),
              ),
            ],
          );
        },
      ),
      floatingActionButton:
          context.watch<AccessSession>().can(AppPermission.createDocuments)
          ? FloatingActionButton.extended(
              onPressed: () => showNewDocSheet(context),
              icon: const Icon(Icons.add),
              label: const Text('مستند جديد'),
            )
          : null,
    );
  }
}
