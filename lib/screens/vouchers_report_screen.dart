/// تقرير السندات: فترة (هذا الشهر/الماضي/السنة/الكل/مخصص)، إجماليات وصافي،
/// وتجميع بالشهر والطريقة وأعلى الدافعين والمستفيدين، مع تصدير CSV.
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../database/db_helper.dart';
import '../models/payment.dart';
import '../services/file_service.dart';
import '../services/settings_provider.dart';
import '../services/voucher_csv.dart';
import '../services/voucher_report.dart';
import '../utils/formatters.dart';

enum _Period { thisMonth, lastMonth, thisYear, all, custom }

class VouchersReportScreen extends StatefulWidget {
  const VouchersReportScreen({super.key});

  @override
  State<VouchersReportScreen> createState() => _VouchersReportScreenState();
}

class _VouchersReportScreenState extends State<VouchersReportScreen> {
  _Period _period = _Period.thisMonth;
  DateTimeRange? _custom;
  VoucherReport? _report;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  (DateTime?, DateTime?) get _range {
    final n = DateTime.now();
    switch (_period) {
      case _Period.thisMonth:
        return (DateTime(n.year, n.month, 1), DateTime(n.year, n.month + 1, 0));
      case _Period.lastMonth:
        return (DateTime(n.year, n.month - 1, 1), DateTime(n.year, n.month, 0));
      case _Period.thisYear:
        return (DateTime(n.year, 1, 1), DateTime(n.year, 12, 31));
      case _Period.all:
        return (null, null);
      case _Period.custom:
        return (_custom?.start, _custom?.end);
    }
  }

  Future<void> _load() async {
    final currency = context.read<SettingsProvider>().defaultCurrency;
    final (from, to) = _range;
    try {
      final db = DbHelper.instance;
      final r = await db.getReceiptVouchers(limit: 100000);
      final p = await db.getPaymentVouchers(limit: 100000);
      final rep = VoucherReport.build(
        receipts: r,
        payments: p,
        currency: currency,
        from: from,
        to: to,
      );
      if (mounted) setState(() => _report = rep);
    } catch (_) {
      if (mounted) setState(() => _report = null);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickCustom() async {
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      initialDateRange: _custom,
    );
    if (r == null) return;
    setState(() {
      _custom = r;
      _period = _Period.custom;
    });
    await _load();
  }

  Future<void> _export() async {
    final rep = _report;
    if (rep == null) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final bytes = Uint8List.fromList(VoucherCsv.bytes(rep.toCsv()));
      final path = await FileService.saveBytes(
        bytes,
        'fatoora_vouchers_report_${DateTime.now().millisecondsSinceEpoch}.csv',
        folder: 'Fatoora_Exports',
      );
      await Share.shareXFiles([XFile(path, mimeType: 'text/csv')]);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('تعذر التصدير')));
    }
  }

  static const _labels = {
    _Period.thisMonth: 'هذا الشهر',
    _Period.lastMonth: 'الشهر الماضي',
    _Period.thisYear: 'هذه السنة',
    _Period.all: 'الكل',
  };

  Widget _stat(String label, double v, Color c, {Key? key}) => Expanded(
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          children: [
            Text(label, style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 4),
            Text(
              fmtMoney(v),
              key: key,
              style: TextStyle(fontWeight: FontWeight.bold, color: c),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _section(String title, List<Widget> rows) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        const Divider(),
        ...rows,
      ],
    ),
  );

  Widget _kv(String k, String v) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(child: Text(k)),
        Text(v),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final rep = _report;
    final currency = context.read<SettingsProvider>().defaultCurrency;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('تقرير السندات'),
          actions: [
            IconButton(
              key: const Key('vreport_export'),
              tooltip: 'تصدير CSV',
              icon: const Icon(Icons.download_rounded),
              onPressed: rep == null ? null : _export,
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final e in _labels.entries)
                        ChoiceChip(
                          key: Key('vreport_${e.key.name}'),
                          label: Text(e.value),
                          selected: _period == e.key,
                          onSelected: (_) async {
                            setState(() => _period = e.key);
                            await _load();
                          },
                        ),
                      ChoiceChip(
                        key: const Key('vreport_custom'),
                        label: Text(
                          _custom == null
                              ? 'مخصص'
                              : '${fmtDate(_custom!.start.toIso8601String())} - ${fmtDate(_custom!.end.toIso8601String())}',
                        ),
                        selected: _period == _Period.custom,
                        onSelected: (_) => _pickCustom(),
                      ),
                    ],
                  ),
                  if (rep == null)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: Text('تعذر تحميل التقرير')),
                    )
                  else ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _stat(
                          'قبض (${rep.receiptCount})',
                          rep.receiptsTotal,
                          const Color(0xFF059669),
                          key: const Key('vreport_receipts'),
                        ),
                        _stat(
                          'صرف (${rep.paymentCount})',
                          rep.paymentsTotal,
                          const Color(0xFFEA580C),
                          key: const Key('vreport_payments'),
                        ),
                        _stat(
                          'الصافي',
                          rep.net,
                          rep.net >= 0 ? const Color(0xFF0F766E) : Colors.red,
                          key: const Key('vreport_net'),
                        ),
                      ],
                    ),
                    Text(
                      'العملة: $currency'
                      '${rep.otherCurrency > 0 ? '  ·  ${rep.otherCurrency} سند بعملة أخرى مستبعد' : ''}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    if (rep.months.isNotEmpty)
                      _section('حسب الشهر (قبض / صرف / صافي)', [
                        for (final m in rep.months)
                          _kv(
                            m.month,
                            '${fmtMoney(m.receipts)} / ${fmtMoney(m.payments)} / ${fmtMoney(m.net)}',
                          ),
                      ]),
                    if (rep.receiptsByMethod.isNotEmpty ||
                        rep.paymentsByMethod.isNotEmpty)
                      _section('حسب طريقة الدفع (قبض / صرف)', [
                        for (final m in PaymentMethod.values)
                          if ((rep.receiptsByMethod[m] ?? 0) > 0 ||
                              (rep.paymentsByMethod[m] ?? 0) > 0)
                            _kv(
                              m.label,
                              '${fmtMoney(rep.receiptsByMethod[m] ?? 0)} / ${fmtMoney(rep.paymentsByMethod[m] ?? 0)}',
                            ),
                      ]),
                    if (rep.byPayer.isNotEmpty)
                      _section('أعلى الدافعين', [
                        for (final e in VoucherReport.top(rep.byPayer))
                          _kv(e.key, fmtMoney(e.value)),
                      ]),
                    if (rep.byPayee.isNotEmpty)
                      _section('أعلى المستفيدين', [
                        for (final e in VoucherReport.top(rep.byPayee))
                          _kv(e.key, fmtMoney(e.value)),
                      ]),
                    if (rep.receiptCount + rep.paymentCount == 0)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: Text('لا سندات في هذه الفترة')),
                      ),
                  ],
                ],
              ),
      ),
    );
  }
}
