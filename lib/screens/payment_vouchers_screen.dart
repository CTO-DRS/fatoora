/// سندات الصرف: قائمة بالسندات الصادرة وإنشاء سند جديد ثم مشاركته أو طباعته PDF.
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../database/db_helper.dart';
import '../models/payment.dart';
import '../models/payment_voucher.dart';
import '../services/payment_voucher_pdf_service.dart';
import '../services/settings_provider.dart';
import '../utils/arabic_amount_words.dart';
import '../utils/formatters.dart';

class PaymentVouchersScreen extends StatefulWidget {
  const PaymentVouchersScreen({super.key});

  @override
  State<PaymentVouchersScreen> createState() => _PaymentVouchersScreenState();
}

class _PaymentVouchersScreenState extends State<PaymentVouchersScreen> {
  List<PaymentVoucher> _items = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await DbHelper.instance.getPaymentVouchers();
      if (mounted) setState(() => _items = list);
    } catch (_) {
      if (mounted) setState(() => _items = const []);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openForm() async {
    final saved = await showModalBottomSheet<PaymentVoucher>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _VoucherForm(),
    );
    if (saved != null) {
      await _load();
      if (mounted) await _share(saved);
    }
  }

  Future<void> _share(PaymentVoucher v) async {
    try {
      final org = context.read<SettingsProvider>().org;
      final bytes = await PaymentVoucherPdfService.build(v, org: org);
      await Printing.sharePdf(
        bytes: Uint8List.fromList(bytes),
        filename: PaymentVoucherPdfService.fileName(v),
        subject: 'سند صرف ${v.number}',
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
        appBar: AppBar(title: const Text('سندات الصرف')),
        floatingActionButton: FloatingActionButton.extended(
          key: const Key('voucher_new'),
          onPressed: _openForm,
          icon: const Icon(Icons.add),
          label: const Text('سند صرف جديد'),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _items.isEmpty
            ? const Center(
                child: Text('لا توجد سندات بعد. اضغط «سند صرف جديد».'),
              )
            : ListView.separated(
                key: const Key('voucher_list'),
                padding: const EdgeInsets.only(bottom: 90),
                itemCount: _items.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final v = _items[i];
                  return ListTile(
                    title: Text('${v.number}  ·  ${v.payeeName}'),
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
  final _payee = TextEditingController();
  final _amount = TextEditingController();
  final _purpose = TextEditingController();

  PaymentMethod _method = PaymentMethod.cash;
  DateTime _date = DateTime.now();
  String? _error;
  bool _saving = false;
  String _account = 'expenses';
  List<String> _suppliers = const [];

  @override
  void initState() {
    super.initState();
    DbHelper.instance
        .getSuppliers()
        .then((l) {
          if (mounted) setState(() => _suppliers = [for (final c in l) c.name]);
        })
        .catchError((_) {});
  }

  @override
  void dispose() {
    _payee.dispose();
    _amount.dispose();
    _purpose.dispose();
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
      final v = PaymentVoucher(
        number: await db.nextPaymentVoucherNumber(),
        dateIso: _date.toIso8601String().substring(0, 10),
        payeeName: _payee.text,
        amount: _amountValue ?? 0,
        currency: currency,
        method: _method,
        purpose: _purpose.text,
        account: _account,
      );
      final errors = v.validate();
      if (errors.isNotEmpty) {
        setState(() {
          _error = errors.first;
          _saving = false;
        });
        return;
      }
      final saved = await db.savePaymentVoucher(v);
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
                'سند صرف جديد',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              Autocomplete<String>(
                optionsBuilder: (t) => t.text.isEmpty
                    ? const Iterable<String>.empty()
                    : _suppliers.where((c) => c.contains(t.text)),
                onSelected: (s) => _payee.text = s,
                fieldViewBuilder: (c, ctrl, focus, _) {
                  ctrl.addListener(() => _payee.text = ctrl.text);
                  return TextField(
                    key: const Key('voucher_payee'),
                    controller: ctrl,
                    focusNode: focus,
                    decoration: const InputDecoration(
                      labelText: 'صرفنا إلى (اسم المستفيد)',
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
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    key: const Key('voucher_acc_expenses'),
                    label: const Text('مصروف'),
                    selected: _account == 'expenses',
                    onSelected: (_) => setState(() => _account = 'expenses'),
                  ),
                  ChoiceChip(
                    key: const Key('voucher_acc_payable'),
                    label: const Text('سداد لمورد'),
                    selected: _account == 'payable',
                    onSelected: (_) => setState(() => _account = 'payable'),
                  ),
                ],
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
