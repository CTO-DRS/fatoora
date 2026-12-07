/// سندات القبض: قائمة بالسندات الصادرة وإنشاء سند جديد ثم مشاركته أو طباعته PDF.
library;

import 'scan_attachments_sheet.dart';
import '../services/pdf_image_share.dart';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:provider/provider.dart';

import '../database/db_helper.dart';
import '../models/payment.dart';
import '../models/receipt_voucher.dart';
import '../services/receipt_voucher_pdf_service.dart';
import '../services/file_service.dart';
import '../services/settings_provider.dart';
import '../services/voucher_csv.dart';
import '../utils/arabic_amount_words.dart';
import '../utils/formatters.dart';
import 'vouchers_report_screen.dart';

class ReceiptVouchersScreen extends StatefulWidget {
  const ReceiptVouchersScreen({super.key});

  @override
  State<ReceiptVouchersScreen> createState() => _ReceiptVouchersScreenState();
}

class _ReceiptVouchersScreenState extends State<ReceiptVouchersScreen> {
  List<ReceiptVoucher> _items = const [];
  bool _loading = true;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<ReceiptVoucher> get _filtered {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return _items;
    return [
      for (final v in _items)
        if ('${v.number} ${v.payerName} ${v.purpose}'.toLowerCase().contains(q))
          v,
    ];
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await DbHelper.instance.getReceiptVouchers();
      if (mounted) setState(() => _items = list);
    } catch (_) {
      if (mounted) setState(() => _items = const []);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openForm([ReceiptVoucher? initial]) async {
    final saved = await showModalBottomSheet<ReceiptVoucher>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _VoucherForm(initial: initial),
    );
    if (saved != null) {
      await _load();
      if (mounted) await _share(saved);
    }
  }

  Future<void> _share(ReceiptVoucher v) async {
    try {
      final org = context.read<SettingsProvider>().org;
      final bytes = await ReceiptVoucherPdfService.build(v, org: org);
      await Printing.sharePdf(
        bytes: Uint8List.fromList(bytes),
        filename: ReceiptVoucherPdfService.fileName(v),
        subject: 'سند قبض ${v.number}',
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('تعذر توليد ملف السند')));
    }
  }

  Future<void> _exportCsv() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (_filtered.isEmpty) {
        messenger.showSnackBar(
          const SnackBar(content: Text('لا توجد سندات للتصدير')),
        );
        return;
      }
      final bytes = Uint8List.fromList(
        VoucherCsv.bytes(VoucherCsv.receipts(_filtered)),
      );
      final path = await FileService.saveBytes(
        bytes,
        'fatoora_receipts_vouchers_${DateTime.now().millisecondsSinceEpoch}.csv',
        folder: 'Fatoora_Exports',
      );
      await Share.shareXFiles([XFile(path, mimeType: 'text/csv')]);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('تعذر التصدير')));
    }
  }

  Future<void> _shareImage(ReceiptVoucher v) async {
    try {
      final org = context.read<SettingsProvider>().org;
      final bytes = await ReceiptVoucherPdfService.build(v, org: org);
      await PdfImageShare.share(
        bytes,
        baseName: ReceiptVoucherPdfService.fileName(
          v,
        ).replaceAll(RegExp(r'\.pdf$'), ''),
        subject: 'سند قبض ${v.number}',
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('تعذر توليد صورة السند')));
    }
  }

  Future<void> _print(ReceiptVoucher v) async {
    try {
      final org = context.read<SettingsProvider>().org;
      final bytes = await ReceiptVoucherPdfService.build(v, org: org);
      await Printing.layoutPdf(
        name: ReceiptVoucherPdfService.fileName(v),
        onLayout: (_) async => Uint8List.fromList(bytes),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('تعذرت الطباعة')));
    }
  }

  Future<void> _delete(ReceiptVoucher v) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('حذف سند قبض ${v.number}؟'),
          content: const Text(
            'سيُحذف السند ويُعكس أثره المحاسبي. لا يمكن التراجع.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء'),
            ),
            TextButton(
              key: const Key('voucher_delete_confirm'),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('حذف'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await DbHelper.instance.deleteReceiptVoucher(v);
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('تعذر الحذف: $e')));
    }
  }

  Future<void> _actions(ReceiptVoucher v) async {
    final a = await showModalBottomSheet<String>(
      context: context,
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                key: const Key('voucher_act_share'),
                leading: const Icon(Icons.share_rounded),
                title: const Text('مشاركة PDF'),
                onTap: () => Navigator.pop(context, 'share'),
              ),
              ListTile(
                key: const Key('voucher_act_image'),
                leading: const Icon(Icons.image_rounded),
                title: const Text('مشاركة كصورة'),
                onTap: () => Navigator.pop(context, 'image'),
              ),
              ListTile(
                key: const Key('voucher_act_print'),
                leading: const Icon(Icons.print_rounded),
                title: const Text('طباعة'),
                onTap: () => Navigator.pop(context, 'print'),
              ),
              ListTile(
                key: const Key('voucher_act_attach'),
                leading: const Icon(Icons.attach_file_rounded),
                title: const Text('المرفقات (مسح مستند)'),
                onTap: () => Navigator.pop(context, 'attach'),
              ),
              ListTile(
                key: const Key('voucher_act_edit'),
                leading: const Icon(Icons.edit_rounded),
                title: const Text('تعديل'),
                onTap: () => Navigator.pop(context, 'edit'),
              ),
              ListTile(
                key: const Key('voucher_act_delete'),
                leading: const Icon(Icons.delete_outline_rounded),
                title: const Text('حذف'),
                onTap: () => Navigator.pop(context, 'delete'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || a == null) return;
    switch (a) {
      case 'share':
        await _share(v);
      case 'image':
        await _shareImage(v);
      case 'print':
        await _print(v);
      case 'attach':
        if (v.id != null) {
          await showScanAttachments(
            context,
            linkedType: 'receipt_voucher',
            linkedId: v.id!,
            label: 'سند قبض ${v.number}',
          );
        }
      case 'edit':
        final saved = await showModalBottomSheet<ReceiptVoucher>(
          context: context,
          isScrollControlled: true,
          builder: (_) => _VoucherForm(initial: v),
        );
        if (saved != null) await _load();
      case 'delete':
        await _delete(v);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('سندات القبض'),
          actions: [
            IconButton(
              key: const Key('voucher_report'),
              tooltip: 'تقرير السندات',
              icon: const Icon(Icons.bar_chart_rounded),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const VouchersReportScreen()),
              ),
            ),
            IconButton(
              key: const Key('voucher_export'),
              tooltip: 'تصدير CSV',
              icon: const Icon(Icons.download_rounded),
              onPressed: _exportCsv,
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          key: const Key('voucher_new'),
          onPressed: _openForm,
          icon: const Icon(Icons.add),
          label: const Text('سند قبض جديد'),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _items.isEmpty
            ? const Center(
                child: Text('لا توجد سندات بعد. اضغط «سند قبض جديد».'),
              )
            : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                    child: TextField(
                      key: const Key('voucher_search'),
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'بحث بالرقم أو الاسم أو البيان',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('${_filtered.length} سند'),
                        Text(
                          'الإجمالي: ${fmtMoney(_filtered.fold<double>(0, (s, v) => s + v.amount))}',
                          key: const Key('voucher_total'),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView.separated(
                      key: const Key('voucher_list'),
                      padding: const EdgeInsets.only(bottom: 90),
                      itemCount: _filtered.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final v = _filtered[i];
                        return ListTile(
                          title: Text('${v.number}  ·  ${v.payerName}'),
                          subtitle: Text(
                            '${fmtDate(v.dateIso)}  ·  ${v.method.label}'
                            '${v.purpose.isEmpty ? '' : '  ·  ${v.purpose}'}',
                          ),
                          trailing: Text(
                            '${fmtMoney(v.amount)} ${v.currency}',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          onTap: () => _actions(v),
                        );
                      },
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _VoucherForm extends StatefulWidget {
  const _VoucherForm({this.initial});

  final ReceiptVoucher? initial;

  @override
  State<_VoucherForm> createState() => _VoucherFormState();
}

class _VoucherFormState extends State<_VoucherForm> {
  final _payer = TextEditingController();
  final _amount = TextEditingController();
  final _purpose = TextEditingController();
  final _invoiceRef = TextEditingController();
  PaymentMethod _method = PaymentMethod.cash;
  DateTime _date = DateTime.now();
  String? _error;
  bool _saving = false;
  bool _applyToInvoice = false;
  List<String> _customers = const [];

  @override
  void initState() {
    super.initState();
    final i = widget.initial;
    if (i != null) {
      _payer.text = i.payerName;
      _amount.text = i.amount.toString();
      _purpose.text = i.purpose;
      _method = i.method;
      _date = DateTime.tryParse(i.dateIso) ?? DateTime.now();
      _invoiceRef.text = i.invoiceRef;
      _applyToInvoice = i.invoiceId != null;
    }
    DbHelper.instance
        .getCustomers()
        .then((l) {
          if (mounted) setState(() => _customers = [for (final c in l) c.name]);
        })
        .catchError((_) {});
  }

  @override
  void dispose() {
    _payer.dispose();
    _amount.dispose();
    _purpose.dispose();
    _invoiceRef.dispose();
    super.dispose();
  }

  double? get _amountValue {
    final m = RegExp(r'\d+(?:\.\d+)?').firstMatch(_normDigits(_amount.text));
    return m == null ? null : double.tryParse(m.group(0)!);
  }

  static String _normDigits(String s) {
    const ar = '٠١٢٣٤٥٦٧٨٩';
    final b = StringBuffer();
    for (final c in s.runes) {
      final ch = String.fromCharCode(c);
      final i = ar.indexOf(ch);
      b.write(i >= 0 ? '$i' : (ch == '٫' || ch == '،' ? '.' : ch));
    }
    return b.toString();
  }

  Future<void> _save() async {
    if (_saving) return;
    final currency = context.read<SettingsProvider>().defaultCurrency;
    final db = DbHelper.instance;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final v = ReceiptVoucher(
        number: widget.initial?.number ?? await db.nextReceiptNumber(),
        dateIso: _date.toIso8601String().substring(0, 10),
        payerName: _payer.text,
        amount: _amountValue ?? 0,
        currency: currency,
        method: _method,
        purpose: _purpose.text,
        invoiceRef: _invoiceRef.text,
      );
      final errors = v.validate();
      if (errors.isNotEmpty) {
        setState(() {
          _error = errors.first;
          _saving = false;
        });
        return;
      }
      final apply = _applyToInvoice && v.invoiceRef.trim().isNotEmpty;
      final saved = widget.initial == null
          ? await db.saveReceiptVoucher(v, applyToInvoice: apply)
          : await db.updateReceiptVoucher(
              widget.initial!,
              v,
              applyToInvoice: apply,
            );
      if (mounted) Navigator.pop(context, saved);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'تعذر حفظ السند: $e';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final currency = context.read<SettingsProvider>().defaultCurrency;
    final amount = _amountValue;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
          left: 16,
          right: 16,
          top: 16,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.initial == null
                    ? 'سند قبض جديد'
                    : 'تعديل سند قبض ${widget.initial!.number}',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              Autocomplete<String>(
                initialValue: TextEditingValue(text: _payer.text),
                optionsBuilder: (t) => t.text.isEmpty
                    ? const Iterable<String>.empty()
                    : _customers.where((c) => c.contains(t.text)),
                onSelected: (s) => _payer.text = s,
                fieldViewBuilder: (c, ctrl, focus, _) {
                  ctrl.addListener(() => _payer.text = ctrl.text);
                  return TextField(
                    key: const Key('voucher_payer'),
                    controller: ctrl,
                    focusNode: focus,
                    decoration: const InputDecoration(
                      labelText: 'استلمنا من (اسم الدافع)',
                      border: OutlineInputBorder(),
                    ),
                  );
                },
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('voucher_amount'),
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'المبلغ ($currency)',
                  border: const OutlineInputBorder(),
                  helperText: amount != null && amount > 0
                      ? amountInArabicWords(amount, currency)
                      : null,
                  helperMaxLines: 3,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                children: [
                  for (final m in PaymentMethod.values)
                    ChoiceChip(
                      label: Text(m.label),
                      selected: _method == m,
                      onSelected: (_) => setState(() => _method = m),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('voucher_purpose'),
                controller: _purpose,
                decoration: const InputDecoration(
                  labelText: 'البيان (اختياري)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _invoiceRef,
                decoration: const InputDecoration(
                  labelText: 'عن الفاتورة رقم (اختياري)',
                  border: OutlineInputBorder(),
                ),
              ),
              SwitchListTile(
                key: const Key('voucher_apply_invoice'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'تسجيله كدفعة على الفاتورة وخصمه من رصيد العميل',
                ),
                subtitle: const Text('اختياري: يتطلب رقم فاتورة صحيح'),
                value: _applyToInvoice,
                onChanged: (b) => setState(() => _applyToInvoice = b),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Text('التاريخ: ${fmtDate(_date.toIso8601String())}'),
                  TextButton(
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: context,
                        initialDate: _date,
                        firstDate: DateTime(2020),
                        lastDate: DateTime.now().add(const Duration(days: 365)),
                      );
                      if (d != null) setState(() => _date = d);
                    },
                    child: const Text('تغيير'),
                  ),
                ],
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Colors.red),
                  ),
                ),
              FilledButton.icon(
                key: const Key('voucher_save'),
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.check),
                label: const Text('حفظ وإصدار السند'),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}
