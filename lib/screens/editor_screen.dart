import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../intelligence/error_guard.dart';
import '../intelligence/general_shortcuts.dart';
import '../models/invoice.dart';
import '../services/editor_provider.dart';
import '../services/invoices_provider.dart';
import '../services/settings_provider.dart';
import '../widgets/header_form.dart';
import '../widgets/keyboard_shortcuts_scope.dart';
import '../widgets/payment_sheet.dart';
import '../widgets/item_card.dart';
import '../widgets/items_toolbar.dart';
import '../widgets/totals_bar.dart';
import 'pdf_preview_screen.dart';
import 'whatsapp_invoice_sheet.dart';
import 'zatca_stamp_actions.dart';

/// شاشة إنشاء/تعديل فاتورة أو جدول جرد.
class EditorScreen extends StatelessWidget {
  const EditorScreen({super.key, required this.doc});

  final InvoiceDoc doc;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<EditorProvider>(
      create: (providerContext) => EditorProvider(
        doc: doc,
        defaultCurrency: providerContext
            .read<SettingsProvider>()
            .defaultCurrency,
        // R6 (المرحلة 1): سياق الفحص الوقائي من ذاكرة المزود القائم
        // بدل إعادة تحميل كل المستندات من القاعدة عند كل حفظ.
        guardDocsSource: () =>
            providerContext.read<InvoicesProvider>().allInvoices,
      ),
      child: const _EditorScaffold(),
    );
  }
}

class _EditorScaffold extends StatefulWidget {
  const _EditorScaffold();

  @override
  State<_EditorScaffold> createState() => _EditorScaffoldState();
}

class _EditorScaffoldState extends State<_EditorScaffold> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleShortcut);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleShortcut);
    super.dispose();
  }

  /// معالج اختصارات لوحة المفاتيح لشاشة المحرر (بند 14).
  bool _handleShortcut(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    final ctrl = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    final intent = GeneralShortcutsEngine.resolve(
      event.logicalKey,
      ctrl,
      shift,
    );
    if (intent == null) return false;
    // تحقق أن القصد متاح لشاشة المحرر.
    final available = GeneralShortcutsEngine.bindingsFor(ShortcutScreen.editor);
    final isAvailable = available.any((b) => b.intent == intent) ||
        intent == GeneralShortcutIntent.back;
    if (!isAvailable) return false;
    WidgetsBinding.instance.addPostFrameCallback((_) => _runShortcut(intent));
    return true;
  }

  void _runShortcut(GeneralShortcutIntent intent) {
    if (!mounted) return;
    final editor = context.read<EditorProvider>();
    switch (intent) {
      case GeneralShortcutIntent.save:
        _save(context, editor);
        break;
      case GeneralShortcutIntent.print:
        _openPdf(context, editor);
        break;
      case GeneralShortcutIntent.delete:
        _toast(context, 'استخدم زر الحذف على السطر المطلوب');
        break;
      case GeneralShortcutIntent.addItem:
        editor.addItem();
        break;
      case GeneralShortcutIntent.back:
        Navigator.of(context).maybePop();
        break;
      default:
        break;
    }
  }

  void _toast(BuildContext context, String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<bool> _confirmWarnings(
    BuildContext context,
    List<GuardMessage> warnings,
  ) async {
    if (!context.mounted) return false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('مراجعة قبل الحفظ'),
        content: SizedBox(
          width: 360,
          height: 260,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('رصدنا ملاحظات غير مانعة. راجعها ثم اختر المتابعة:'),
              const SizedBox(height: 8),
              Expanded(
                child: ListView.separated(
                  itemCount: warnings.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (_, index) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(
                      Icons.warning_amber_rounded,
                      color: Color(0xFFD97706),
                    ),
                    title: Text(
                      warnings[index].message,
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('العودة للمراجعة'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('حفظ رغم التنبيهات'),
          ),
        ],
      ),
    );
    return context.mounted && confirmed == true;
  }

  Future<void> _showBlockedMessages(
    BuildContext context,
    List<GuardMessage> messages,
  ) async {
    final errors = messages
        .where((m) => m.severity == GuardSeverity.error)
        .toList(growable: false);
    if (errors.isEmpty || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تعذر الحفظ قبل تصحيح الأخطاء'),
        content: SizedBox(
          width: 360,
          height: 230,
          child: ListView.separated(
            itemCount: errors.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (_, index) => ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.error_outline, color: Colors.red),
              title: Text(
                errors[index].message,
                style: const TextStyle(fontSize: 12.5),
              ),
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('مراجعة المستند'),
          ),
        ],
      ),
    );
  }

  Future<EditorSaveResult> _saveDocument(
    BuildContext context,
    EditorProvider editor, {
    bool showSavedToast = true,
    bool showFailureToast = true,
  }) async {
    final result = await editor.save(
      confirmWarnings: (warnings) => _confirmWarnings(context, warnings),
    );
    if (!context.mounted) return result;
    switch (result.status) {
      case EditorSaveStatus.saved:
        if (showSavedToast) _toast(context, 'تم حفظ المستند بنجاح');
      case EditorSaveStatus.blocked:
        await _showBlockedMessages(context, result.messages);
      case EditorSaveStatus.failed:
        if (showFailureToast) {
          _toast(context, 'تعذر حفظ المستند، حاول مرة أخرى');
        }
      case EditorSaveStatus.confirmationRequired:
        await _showBlockedMessages(context, result.messages);
      case EditorSaveStatus.cancelled:
        break;
    }
    return result;
  }

  Future<void> _save(BuildContext context, EditorProvider editor) async {
    await _saveDocument(context, editor);
  }

  Future<void> _approveDraft(
    BuildContext context,
    EditorProvider editor,
  ) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('اعتماد المستند نهائياً؟'),
        content: const Text(
          'سيُحفظ المستند دون علامة المسودة، ويصبح مؤهلاً للظهور في '
          'ملخصات التحليل المحلية. راجع العميل والأسعار والكميات أولاً.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('العودة للمراجعة'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('اعتماد وحفظ'),
          ),
        ],
      ),
    );
    if (approved != true || !context.mounted) return;
    editor.setDraft(false);
    final result = await _saveDocument(context, editor);
    if (!result.isSaved && context.mounted) editor.setDraft(true);
  }

  /// حفظ التعديلات المعلقة إن وُجدت ثم فتح معاينة PDF.
  Future<void> _openPdf(BuildContext context, EditorProvider editor) async {
    if (editor.isDirty &&
        (editor.doc.items.any((e) => !e.isEmpty) ||
            editor.doc.clientName.trim().isNotEmpty)) {
      final result = await _saveDocument(
        context,
        editor,
        showSavedToast: false,
        showFailureToast: false,
      );
      if (context.mounted && !result.isSaved) {
        _toast(context, 'ستُعرض المعاينة بالتعديلات الحالية غير المحفوظة');
      }
    }
    if (!context.mounted) return;
    final org = context.read<SettingsProvider>().org;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PdfPreviewScreen(doc: editor.doc, org: org),
      ),
    );
  }

  /// حماية التعديلات غير المحفوظة عند الرجوع للخلف.
  Future<void> _handlePop(BuildContext context, EditorProvider editor) async {
    if (!editor.isDirty) {
      Navigator.of(context).pop();
      return;
    }
    final res = await showDialog<String>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('تغييرات غير محفوظة'),
        content: const Text('لديك تعديلات لم تُحفظ بعد. ماذا تريد أن تفعل؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx, 'cancel'),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dCtx, 'leave'),
            child: const Text('خروج بدون حفظ'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dCtx, 'save'),
            child: const Text('حفظ والخروج'),
          ),
        ],
      ),
    );
    if (!context.mounted || res == null || res == 'cancel') return;
    if (res == 'leave') {
      Navigator.of(context).pop();
      return;
    }
    final result = await _saveDocument(
      context,
      editor,
      showSavedToast: false,
      showFailureToast: false,
    );
    if (!context.mounted) return;
    if (result.isSaved) {
      Navigator.of(context).pop();
    } else if (result.status == EditorSaveStatus.failed) {
      _toast(context, 'تعذر حفظ المستند، حاول مرة أخرى');
    }
  }

  Widget _buildHeader(BuildContext context, EditorProvider editor) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: HeaderForm(editor: editor),
    );
  }

  Widget _buildToolbar(EditorProvider editor) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: ItemsToolbar(editor: editor),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<EditorProvider>(
      builder: (context, editor, _) {
        final type = editor.doc.docType.label;
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, result) {
            if (didPop) return;
            _handlePop(context, editor);
          },
          child: Scaffold(
            appBar: AppBar(
              title: Text(
                '${editor.isNew ? 'إنشاء' : 'تعديل'} $type'
                '${editor.doc.isDraft ? ' • مسودة' : ''}',
              ),
              actions: [
                if (editor.doc.isDraft)
                  IconButton(
                    icon: const Icon(Icons.task_alt_rounded),
                    tooltip: 'اعتماد المستند بعد مراجعته',
                    onPressed: () => _approveDraft(context, editor),
                  ),
                if (editor.doc.docType == DocType.invoice)
                  IconButton(
                    icon: const Icon(Icons.payments_rounded),
                    tooltip: 'إدارة الدفعات',
                    onPressed: () => PaymentsSheet.show(context, editor),
                  ),
                if (ZatcaStampActions.availableFor(editor.doc))
                  IconButton(
                    icon: Icon(
                      editor.doc.isZatcaStamped
                          ? Icons.verified_rounded
                          : Icons.verified_outlined,
                      color: editor.doc.isZatcaStamped
                          ? const Color(0xFF059669)
                          : null,
                    ),
                    tooltip: editor.doc.isZatcaStamped
                        ? 'حالة ختم ZATCA والإبلاغ'
                        : 'ختم ZATCA المرحلة الثانية',
                    onPressed: () =>
                        ZatcaStampActions.open(context, editor),
                  ),
                IconButton(
                  icon: const Icon(Icons.save_rounded),
                  tooltip: 'حفظ',
                  onPressed: () => _save(context, editor),
                ),
                IconButton(
                  icon: const Icon(Icons.picture_as_pdf_rounded),
                  tooltip: 'معاينة وتصدير PDF',
                  onPressed: () => _openPdf(context, editor),
                ),
                IconButton(
                  icon: const Icon(Icons.chat_rounded),
                  tooltip: 'مشاركة فاتورة واتساب بصور المنتجات',
                  color: const Color(0xFF12B886),
                  onPressed: () =>
                      showWhatsAppInvoiceSheet(context, editor.doc),
                ),
                buildShortcutsHelpButton(context, ShortcutScreen.editor),
              ],
            ),
            // قائمة مبنية بترفيل (ListView.builder) لدعم مئات الصفوف
            // دون بناء كل البطاقات دفعة واحدة.
            body: ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
              itemCount: editor.visibleItems.length + 3,
              itemBuilder: (context, i) {
                if (i == 0) return _buildHeader(context, editor);
                if (i == 1) return _buildToolbar(editor);
                final items = editor.visibleItems;
                final idx = i - 2;
                if (idx < items.length) {
                  return ItemCard(
                    key: ValueKey(items[idx].id),
                    item: items[idx],
                    index: idx + 1,
                    editor: editor,
                  );
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: OutlinedButton.icon(
                    onPressed: editor.addItem,
                    icon: const Icon(Icons.add),
                    label: const Text('إضافة سطر جديد'),
                  ),
                );
              },
            ),
            floatingActionButton: FloatingActionButton.extended(
              onPressed: editor.addItem,
              icon: const Icon(Icons.add),
              label: const Text('إضافة سطر'),
            ),
            bottomNavigationBar: TotalsBar(
              editor: editor,
              onPreviewPdf: () => _openPdf(context, editor),
            ),
          ),
        );
      },
    );
  }
}
