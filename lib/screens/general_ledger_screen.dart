/// دفتر الأستاذ: اختر حساباً وعملة وفترة لترى رصيداً افتتاحياً وحركات برصيد
/// جارٍ وإقفالاً، مع تصدير CSV موقّع.
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../accounting/chart_of_accounts.dart';
import '../accounting/general_ledger.dart';
import '../database/db_helper.dart';
import '../models/journal.dart';
import '../services/file_service.dart';
import '../services/voucher_csv.dart';
import '../utils/formatters.dart';

class GeneralLedgerScreen extends StatefulWidget {
  const GeneralLedgerScreen({super.key});
  @override
  State<GeneralLedgerScreen> createState() => _GeneralLedgerScreenState();
}

class _GeneralLedgerScreenState extends State<GeneralLedgerScreen> {
  List<AccountNode> _accounts = const [];
  List<JournalEntry> _all = const [];
  AccountNode? _acc;
  String _cur = '';
  DateTimeRange? _range;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final db = DbHelper.instance;
      final accs = await db.getAccounts();
      final all = await db.getJournal(limit: 1000000);
      final used = all.map((e) => e.account).toSet();
      final withData = accs.where((a) => used.contains(a.key)).toList();
      final list = withData.isEmpty ? accs : withData;
      if (!mounted) return;
      setState(() {
        _accounts = list;
        _all = all;
        _acc = list.isEmpty ? null : list.first;
        _syncCurrency();
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _syncCurrency() {
    final a = _acc;
    if (a == null) return;
    final cs = AccountLedger.currenciesOf(_all, a.key);
    _cur = cs.isEmpty ? '' : cs.first;
  }

  String _iso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  AccountLedger? get _ledger {
    final a = _acc;
    if (a == null) return null;
    return AccountLedger.build(
      _all,
      account: a.key,
      normalSide: a.normalSide,
      currency: _cur,
      fromIso: _range == null ? null : _iso(_range!.start),
      toIso: _range == null ? null : _iso(_range!.end),
    );
  }

  Future<void> _pickRange() async {
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      initialDateRange: _range,
    );
    if (r != null) setState(() => _range = r);
  }

  Future<void> _export(AccountLedger l) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final bytes = Uint8List.fromList(
        VoucherCsv.bytes(l.toCsv(_acc?.nameAr ?? '')),
      );
      final path = await FileService.saveBytes(
        bytes,
        'fatoora_ledger_${_acc?.key}_${DateTime.now().millisecondsSinceEpoch}.csv',
        folder: 'Fatoora_Exports',
      );
      await Share.shareXFiles([XFile(path, mimeType: 'text/csv')]);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('تعذر التصدير')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = _ledger;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('دفتر الأستاذ'),
          actions: [
            if (l != null)
              IconButton(
                key: const Key('ledger_export'),
                tooltip: 'تصدير CSV',
                icon: const Icon(Icons.ios_share_rounded),
                onPressed: () => _export(l),
              ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _accounts.isEmpty
            ? const Center(child: Text('لا توجد حسابات بعد'))
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  DropdownButtonFormField<String>(
                    key: const Key('ledger_account'),
                    initialValue: _acc?.key,
                    decoration: const InputDecoration(labelText: 'الحساب'),
                    items: [
                      for (final a in _accounts)
                        DropdownMenuItem(
                          value: a.key,
                          child: Text('${a.code} ${a.nameAr}'),
                        ),
                    ],
                    onChanged: (v) => setState(() {
                      _acc = _accounts.firstWhere((a) => a.key == v);
                      _syncCurrency();
                    }),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final c in AccountLedger.currenciesOf(
                        _all,
                        _acc?.key ?? '',
                      ))
                        ChoiceChip(
                          label: Text(c.isEmpty ? 'بلا عملة' : c),
                          selected: c == _cur,
                          onSelected: (_) => setState(() => _cur = c),
                        ),
                      ActionChip(
                        key: const Key('ledger_range'),
                        avatar: const Icon(Icons.date_range_rounded, size: 18),
                        label: Text(
                          _range == null
                              ? 'كل الفترات'
                              : '${_iso(_range!.start)} → ${_iso(_range!.end)}',
                        ),
                        onPressed: _pickRange,
                      ),
                      if (_range != null)
                        ActionChip(
                          label: const Text('مسح الفترة'),
                          onPressed: () => setState(() => _range = null),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (l != null) ..._body(l),
                ],
              ),
      ),
    );
  }

  List<Widget> _body(AccountLedger l) => [
    Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            _kv(
              'رصيد افتتاحي',
              '${fmtMoney(l.opening.abs())} ${l.sideOf(l.opening)}',
            ),
            _kv('إجمالي المدين', fmtMoney(l.totalDebit)),
            _kv('إجمالي الدائن', fmtMoney(l.totalCredit)),
            const Divider(),
            _kv(
              'رصيد الإقفال',
              '${fmtMoney(l.closing.abs())} ${l.sideOf(l.closing)}',
              key: const Key('ledger_closing'),
              bold: true,
            ),
          ],
        ),
      ),
    ),
    const SizedBox(height: 8),
    if (l.rows.isEmpty)
      const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: Text('لا حركات في هذه الفترة')),
      ),
    for (final r in l.rows)
      Card(
        child: ListTile(
          dense: true,
          title: Text(
            r.description.isEmpty ? r.sourceType : r.description,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            '${r.dateIso}  ·  ${r.debit > 0 ? 'مدين ${fmtMoney(r.debit)}' : 'دائن ${fmtMoney(r.credit)}'}',
          ),
          trailing: Text(
            fmtMoney(r.balance),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      ),
  ];

  Widget _kv(String k, String v, {Key? key, bool bold = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(k),
        Text(
          v,
          key: key,
          style: TextStyle(fontWeight: bold ? FontWeight.bold : null),
        ),
      ],
    ),
  );
}
