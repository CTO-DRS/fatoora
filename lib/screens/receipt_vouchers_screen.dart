/// سندات القبض: قائمة بالسندات الصادرة وإنشاء سند جديد ثم مشاركته أو طباعته PDF.
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../database/db_helper.dart';
import '../models/payment.dart';
import '../models/receipt_voucher.dart';
import '../services/receipt_voucher_pdf_service.dart';
import '../services/settings_provider.dart';
import '../utils/arabic_amount_words.dart';
import '../utils/formatters.dart';

class ReceiptVouchersScreen extends StatefulWidget {
  const ReceiptVouchersScreen({super.key});

  @override
  State<ReceiptVouchersScreen> createState() => _ReceiptVouchersScreenState();
}

class _ReceiptVouchersScreenState extends State<ReceiptVouchersScreen> {
  List<ReceiptVoucher> _items = const [];
  bool _loading = true;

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

  Future<void> _openForm() async {
    final saved = await showModalBottomSheet<ReceiptVoucher>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _VoucherForm(),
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

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('سندات القبض')),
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
            : ListView.separated(
                key: const Key('voucher_list'),
                padding: const EdgeInsets.only(bottom: 90),
                itemCount: _items.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final v = _items[i];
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
                    onTap: () => _share(v),
                  );
                },
              ),
      ),
    );
  }
}

class _VoucherForm extends StatefulWidget {
  const _VoucherForm();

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
        number: await db.nextReceiptNumber(),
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
      final saved = await db.saveReceiptVoucher(
        v,
        applyToInvoice: _applyToInvoice && v.invoiceRef.trim().isNotEmpty,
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
                'سند قبض جديد',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              Autocomplete<String>(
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
