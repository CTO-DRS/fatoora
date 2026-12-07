/// تفاصيل طرف دين: بنوده المفتوحة، تسجيل دفعة (سند قبض/صرف أو دفعة دين يدوي)،
/// تذكير بالسداد، وكشف حساب PDF أو صورة.
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../database/db_helper.dart';
import '../debts/debt_engine.dart';
import '../models/debt.dart';
import '../models/payment.dart';
import '../models/payment_voucher.dart';
import '../models/receipt_voucher.dart';
import '../services/debt_statement_pdf_service.dart';
import '../services/invoices_provider.dart';
import '../services/pdf_image_share.dart';
import '../services/settings_provider.dart';
import '../utils/formatters.dart';
import 'debts_screen.dart';

class DebtPartyScreen extends StatefulWidget {
  const DebtPartyScreen({super.key, required this.party});
  final PartyDebt party;
  @override
  State<DebtPartyScreen> createState() => _DebtPartyScreenState();
}

class _DebtPartyScreenState extends State<DebtPartyScreen> {
  late PartyDebt _p = widget.party;
  List<({String ref, String date, double amount, String kind})> _history =
      const [];

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  /// سجل الدفعات: سندات باسم الطرف + دفعات الديون اليدوية.
  Future<void> _loadHistory() async {
    try {
      final db = DbHelper.instance;
      final key = DebtEngine.partyKey(_p.party);
      final out = <({String ref, String date, double amount, String kind})>[];
      if (_p.side == DebtSide.receivable) {
        for (final v in await db.getReceiptVouchers(limit: 100000)) {
          if (DebtEngine.partyKey(v.payerName) == key) {
            out.add((
              ref: v.number,
              date: v.dateIso,
              amount: v.amount,
              kind: 'سند قبض',
            ));
          }
        }
      } else {
        for (final v in await db.getPaymentVouchers(limit: 100000)) {
          if (v.account == 'payable' &&
              DebtEngine.partyKey(v.payeeName) == key) {
            out.add((
              ref: v.number,
              date: v.dateIso,
              amount: v.amount,
              kind: 'سند صرف',
            ));
          }
        }
      }
      for (final d in await db.getDebts()) {
        if (DebtEngine.partyKey(d.party) != key) continue;
        for (final x in d.payments) {
          out.add((
            ref: '#${d.id}',
            date: x.dateIso,
            amount: x.amount,
            kind: 'دفعة دين',
          ));
        }
      }
      out.sort((a, b) => b.date.compareTo(a.date));
      if (mounted) setState(() => _history = out);
    } catch (_) {}
  }

  Future<void> _reload() async {
    final d = await loadDebts(context);
    PartyDebt? fresh;
    for (final x in d.parties) {
      if (x.side == _p.side &&
          DebtEngine.partyKey(x.party) == DebtEngine.partyKey(_p.party) &&
          x.currency.trim() == _p.currency.trim()) {
        fresh = x;
      }
    }
    if (!mounted) return;
    if (fresh == null) {
      Navigator.pop(context); // سُدّد الرصيد بالكامل.
    } else {
      setState(() => _p = fresh!);
      await _loadHistory();
    }
  }

  void _msg(String t) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _pay(DebtItem i) async {
    final res = await showDialog<(double, PaymentMethod)>(
      context: context,
      builder: (_) => _PayDialog(max: i.remaining, currency: i.currency),
    );
    if (res == null || !mounted) return;
    final (amount, method) = res;
    final db = DbHelper.instance;
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final provider = context.read<InvoicesProvider>();
    try {
      switch (i.source) {
        case DebtSource.manual:
          await db.addDebtPayment(
            DebtPayment(debtId: i.sourceId!, amount: amount, dateIso: today),
          );
        case DebtSource.invoice:
          await db.saveReceiptVoucher(
            ReceiptVoucher(
              number: await db.nextReceiptNumber(),
              dateIso: today,
              payerName: i.party,
              amount: amount,
              currency: i.currency.isEmpty ? 'ر.س' : i.currency,
              method: method,
              purpose: 'سداد ${i.ref}',
              invoiceRef: i.ref,
            ),
            applyToInvoice: true,
          );
          await provider.refreshInvoice(i.sourceId);
        case DebtSource.purchase:
          await db.savePaymentVoucher(
            PaymentVoucher(
              number: await db.nextPaymentVoucherNumber(),
              dateIso: today,
              payeeName: i.party,
              amount: amount,
              currency: i.currency.isEmpty ? 'ر.س' : i.currency,
              method: method,
              purpose: 'سداد ${i.ref}',
              account: 'payable',
            ),
          );
      }
      if (!mounted) return;
      _msg('سُجّلت الدفعة');
      await _reload();
    } catch (e) {
      _msg('تعذر تسجيل الدفعة: $e');
    }
  }

  Future<void> _remind() async {
    final org = context.read<SettingsProvider>().org;
    await Share.share(
      DebtEngine.reminderText(_p, senderName: org.name),
      subject: 'تذكير بالسداد',
    );
  }

  Future<List<int>?> _pdf() async {
    try {
      final org = context.read<SettingsProvider>().org;
      return await DebtStatementPdfService.build(_p, org: org);
    } catch (_) {
      _msg('تعذر توليد الكشف');
      return null;
    }
  }

  Future<void> _sharePdf() async {
    final b = await _pdf();
    if (b == null) return;
    await Printing.sharePdf(
      bytes: Uint8List.fromList(b),
      filename: DebtStatementPdfService.fileName(_p),
    );
  }

  Future<void> _shareImage() async {
    final b = await _pdf();
    if (b == null) return;
    try {
      await PdfImageShare.share(
        b,
        baseName: 'كشف حساب ${_p.party}',
        subject: 'كشف حساب ${_p.party}',
      );
    } catch (_) {
      _msg('تعذر توليد الصورة');
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final mine = _p.side == DebtSide.receivable;
    final items = [..._p.items]
      ..sort(
        (a, b) => (a.due ?? DateTime(9999)).compareTo(b.due ?? DateTime(9999)),
      );
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text(_p.party)),
        body: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    Text(mine ? 'المستحق لنا' : 'المستحق علينا'),
                    const SizedBox(height: 4),
                    Text(
                      '${fmtMoney(_p.balance)} ${_p.currency}'.trim(),
                      key: const Key('party_balance'),
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (_p.overdueAmount(now) > 0)
                      Text(
                        'متأخر: ${fmtMoney(_p.overdueAmount(now))} (${_p.maxOverdueDays(now)} يوماً)',
                        style: TextStyle(color: Colors.orange.shade900),
                      ),
                  ],
                ),
              ),
            ),
            Wrap(
              spacing: 8,
              children: [
                if (mine)
                  ActionChip(
                    key: const Key('party_remind'),
                    avatar: const Icon(Icons.chat_rounded, size: 18),
                    label: const Text('تذكير بالسداد'),
                    onPressed: _remind,
                  ),
                ActionChip(
                  key: const Key('party_pdf'),
                  avatar: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                  label: const Text('كشف حساب PDF'),
                  onPressed: _sharePdf,
                ),
                ActionChip(
                  key: const Key('party_image'),
                  avatar: const Icon(Icons.image_rounded, size: 18),
                  label: const Text('كشف كصورة'),
                  onPressed: _shareImage,
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final i in items)
              Card(
                child: ListTile(
                  title: Text(
                    i.ref.isEmpty
                        ? i.source.label
                        : '${i.source.label} ${i.ref}',
                  ),
                  subtitle: Text(
                    [
                      i.dateIso.length >= 10
                          ? i.dateIso.substring(0, 10)
                          : i.dateIso,
                      if (i.due != null)
                        i.isOverdue(now)
                            ? 'متأخر ${i.overdueDays(now)} يوماً'
                            : 'يستحق بعد ${i.daysUntilDue(now)} يوماً',
                      if (i.note.isNotEmpty) i.note,
                    ].join(' • '),
                    style: TextStyle(
                      color: i.isOverdue(now) ? Colors.red.shade700 : null,
                    ),
                  ),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        fmtMoney(i.remaining),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      if (i.paid > 0)
                        Text(
                          'من ${fmtMoney(i.total)}',
                          style: const TextStyle(fontSize: 10),
                        ),
                    ],
                  ),
                  onTap: () => _pay(i),
                ),
              ),
            if (_p.credits.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.only(top: 8, bottom: 4),
                child: Text(
                  'دفعات على الحساب',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              for (final c in _p.credits)
                ListTile(
                  dense: true,
                  title: Text(c.ref),
                  subtitle: Text(c.dateIso),
                  trailing: Text('-${fmtMoney(c.amount)}'),
                ),
            ],
            if (_history.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.only(top: 8, bottom: 4),
                child: Text(
                  'سجل الدفعات',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              for (final h in _history.take(30))
                ListTile(
                  key: const Key('history_row'),
                  dense: true,
                  title: Text('${h.kind} ${h.ref}'),
                  subtitle: Text(
                    h.date.length >= 10 ? h.date.substring(0, 10) : h.date,
                  ),
                  trailing: Text(fmtMoney(h.amount)),
                ),
            ],
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                'اضغط على أي بند لتسجيل دفعة: فاتورة تُسجَّل بسند قبض، مشتريات بسند صرف، والدين اليدوي بدفعة.',
                style: TextStyle(fontSize: 11),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PayDialog extends StatefulWidget {
  const _PayDialog({required this.max, required this.currency});
  final double max;
  final String currency;
  @override
  State<_PayDialog> createState() => _PayDialogState();
}

class _PayDialogState extends State<_PayDialog> {
  late final _c = TextEditingController(text: widget.max.toStringAsFixed(2));
  PaymentMethod _m = PaymentMethod.cash;
  String? _err;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: const Text('تسجيل دفعة'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('pay_amount'),
              controller: _c,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'المبلغ (المتبقي ${fmtMoney(widget.max)})',
                errorText: _err,
              ),
            ),
            DropdownButton<PaymentMethod>(
              value: _m,
              isExpanded: true,
              items: [
                for (final m in PaymentMethod.values)
                  DropdownMenuItem(value: m, child: Text(m.label)),
              ],
              onChanged: (v) => setState(() => _m = v ?? _m),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            key: const Key('pay_confirm'),
            onPressed: () {
              final v = double.tryParse(_c.text.replaceAll(',', '.').trim());
              if (v == null || v <= 0) {
                setState(() => _err = 'مبلغ غير صالح');
              } else if (v > widget.max + 0.005) {
                setState(() => _err = 'أكبر من المتبقي');
              } else {
                Navigator.pop(context, (v, _m));
              }
            },
            child: const Text('تسجيل'),
          ),
        ],
      ),
    );
  }
}
