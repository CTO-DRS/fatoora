/// قسم الديون: لوحة إجماليات (لي / عليّ / الصافي / المتأخر)، أعمار الديون،
/// قوائم الأطراف، وإضافة ديون يدوية. التفاصيل والسداد والتذكير في شاشة الطرف.
library;

import 'package:flutter/material.dart';
import '../services/local_notifications_service.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'dart:typed_data';

import '../database/db_helper.dart';
import '../debts/debt_engine.dart';
import '../models/debt.dart';
import '../services/file_service.dart';
import '../services/invoices_provider.dart';
import '../services/settings_provider.dart';
import '../services/voucher_csv.dart';
import '../utils/formatters.dart';
import 'debt_party_screen.dart';
import 'package:printing/printing.dart';
import '../services/debts_summary_pdf_service.dart';
import '../services/pdf_image_share.dart';

class DebtsData {
  DebtsData(this.parties, this.summary, this.manual);
  final List<PartyDebt> parties;
  final DebtSummary summary;
  final List<Debt> manual;
}

Future<DebtsData> loadDebts(BuildContext context, {DateTime? now}) async {
  final docs = context.read<InvoicesProvider>().allInvoices;
  final db = DbHelper.instance;
  final purchases = await db.getPurchases();
  final manual = await db.getDebts();
  final receipts = await db.getReceiptVouchers(limit: 100000);
  final pays = await db.getPaymentVouchers(limit: 100000);
  final items = [
    ...DebtEngine.fromInvoices(docs),
    ...DebtEngine.fromPurchases(purchases),
    ...DebtEngine.fromManual(manual),
  ];
  final parties = DebtEngine.parties(items, receipts: receipts, payments: pays);
  return DebtsData(parties, DebtEngine.summarize(parties, now: now), manual);
}

class DebtsScreen extends StatefulWidget {
  const DebtsScreen({super.key});
  @override
  State<DebtsScreen> createState() => _DebtsScreenState();
}

class _DebtsScreenState extends State<DebtsScreen> {
  DebtsData? _data;
  bool _loading = true;
  String _q = '';
  String? _currency;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final d = await loadDebts(context);
      if (!mounted) return;
      LocalNotificationsService.instance.syncDebtAlerts(
        DebtEngine.upcomingAlerts(d.parties),
      );
      setState(() {
        _data = d;
        _loading = false;
        final cs = d.summary.byCurrency.keys.toList();
        if (_currency == null || !cs.contains(_currency)) {
          _currency = cs.isEmpty ? null : cs.first;
        }
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _add() async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const AddDebtSheet(),
    );
    if (saved == true) await _load();
  }

  Future<void> _export() async {
    final d = _data;
    if (d == null || d.parties.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final csv = DebtEngine.toCsv(d.parties) + VoucherCsv.signature();
      final path = await FileService.saveBytes(
        Uint8List.fromList(VoucherCsv.bytes(csv)),
        'fatoora_debts_${DateTime.now().millisecondsSinceEpoch}.csv',
        folder: 'Fatoora_Exports',
      );
      await Share.shareXFiles([XFile(path, mimeType: 'text/csv')]);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('تعذر التصدير')));
    }
  }

  Future<void> _shareImage() async {
    final d = _data;
    if (d == null || d.parties.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final org = context.read<SettingsProvider>().org;
      final b = await DebtsSummaryPdfService.build(
        d.parties,
        d.summary,
        org: org,
      );
      await PdfImageShare.share(b, baseName: 'تقرير الديون');
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('تعذر توليد الصورة')),
      );
    }
  }

  Future<void> _sharePdf() async {
    final d = _data;
    if (d == null || d.parties.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final org = context.read<SettingsProvider>().org;
      final b = await DebtsSummaryPdfService.build(
        d.parties,
        d.summary,
        org: org,
      );
      await Printing.sharePdf(
        bytes: Uint8List.fromList(b),
        filename: 'تقرير الديون.pdf',
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('تعذر توليد التقرير')),
      );
    }
  }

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

  List<Widget> _dashboard(DebtsData d) {
    final cs = d.summary.byCurrency;
    if (cs.isEmpty) return const [];
    final t = cs[_currency ?? cs.keys.first] ?? cs.values.first;
    final now = DateTime.now();
    final recvAging = DebtEngine.aging(
      d.parties,
      DebtSide.receivable,
      t.currency,
      now: now,
    );
    return [
      if (cs.length > 1)
        Wrap(
          spacing: 8,
          children: [
            for (final e in cs.entries)
              ChoiceChip(
                label: Text(
                  e.value.currency.isEmpty ? 'بلا عملة' : e.value.currency,
                ),
                selected: e.key == _currency,
                onSelected: (_) => setState(() => _currency = e.key),
              ),
          ],
        ),
      Row(
        children: [
          _stat(
            'لي عند الغير',
            t.receivable,
            Colors.green.shade700,
            key: const Key('debts_recv'),
          ),
          _stat(
            'عليّ للغير',
            t.payable,
            Colors.red.shade700,
            key: const Key('debts_pay'),
          ),
        ],
      ),
      Row(
        children: [
          _stat(
            'الصافي',
            t.net,
            t.net >= 0 ? Colors.green.shade800 : Colors.red.shade800,
            key: const Key('debts_net'),
          ),
          _stat(
            'متأخر (لي)',
            t.receivableOverdue,
            Colors.orange.shade800,
            key: const Key('debts_recv_overdue'),
          ),
          _stat('متأخر (عليّ)', t.payableOverdue, Colors.orange.shade800),
        ],
      ),
      if (t.dueSoonReceivable > 0 || t.dueSoonPayable > 0)
        Card(
          color: Colors.amber.shade50,
          child: ListTile(
            dense: true,
            leading: const Icon(Icons.event_rounded),
            title: Text(
              'مستحق خلال 7 أيام: لي ${fmtMoney(t.dueSoonReceivable)} • عليّ ${fmtMoney(t.dueSoonPayable)}',
            ),
          ),
        ),
      if (recvAging.values.any((v) => v > 0))
        Card(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'أعمار الديون (لي)',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                for (final b in DebtBucket.values)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(b.label, style: const TextStyle(fontSize: 12)),
                        Text(fmtMoney(recvAging[b] ?? 0)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
    ];
  }

  Widget _partyTile(PartyDebt p) {
    final now = DateTime.now();
    final overdue = p.overdueAmount(now);
    final mine = p.side == DebtSide.receivable;
    return Card(
      child: ListTile(
        key: Key('party_${p.side.name}_${p.party}'),
        leading: CircleAvatar(
          backgroundColor: (mine ? Colors.green : Colors.red).withValues(
            alpha: .15,
          ),
          child: Icon(
            mine ? Icons.south_west_rounded : Icons.north_east_rounded,
            color: mine ? Colors.green.shade700 : Colors.red.shade700,
          ),
        ),
        title: Text(p.party),
        subtitle: Text(
          overdue > 0
              ? 'متأخر ${fmtMoney(overdue)} منذ ${p.maxOverdueDays(now)} يوماً'
              : '${p.items.length} بنود',
          style: TextStyle(color: overdue > 0 ? Colors.orange.shade900 : null),
        ),
        trailing: Text(
          '${fmtMoney(p.balance)} ${p.currency}'.trim(),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        onTap: () async {
          await Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => DebtPartyScreen(party: p)));
          await _load();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    List<PartyDebt> side(DebtSide s) => [
      for (final p in d?.parties ?? const <PartyDebt>[])
        if (p.side == s &&
            (_q.isEmpty || p.party.toLowerCase().contains(_q.toLowerCase())))
          p,
    ];
    return Directionality(
      textDirection: TextDirection.rtl,
      child: DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('الديون'),
            actions: [
              IconButton(
                key: const Key('debts_pdf'),
                tooltip: 'تقرير PDF',
                icon: const Icon(Icons.picture_as_pdf_rounded),
                onPressed: _sharePdf,
              ),
              IconButton(
                key: const Key('debts_image'),
                tooltip: 'مشاركة كصورة',
                icon: const Icon(Icons.image_rounded),
                onPressed: _shareImage,
              ),
              IconButton(
                key: const Key('debts_export'),
                tooltip: 'تصدير CSV',
                icon: const Icon(Icons.ios_share_rounded),
                onPressed: _export,
              ),
            ],
            bottom: const TabBar(
              tabs: [
                Tab(text: 'لي (مستحقات)'),
                Tab(text: 'عليّ (التزامات)'),
              ],
            ),
          ),
          floatingActionButton: FloatingActionButton.extended(
            key: const Key('debts_add'),
            onPressed: _add,
            icon: const Icon(Icons.add_rounded),
            label: const Text('دين يدوي'),
          ),
          body: _loading
              ? const Center(child: CircularProgressIndicator())
              : d == null
              ? const Center(child: Text('تعذر تحميل الديون'))
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: Column(children: _dashboard(d)),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: TextField(
                        key: const Key('debts_search'),
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.search_rounded),
                          hintText: 'بحث باسم الطرف',
                        ),
                        onChanged: (v) => setState(() => _q = v.trim()),
                      ),
                    ),
                    Expanded(
                      child: TabBarView(
                        children: [
                          for (final s in DebtSide.values)
                            side(s).isEmpty
                                ? Center(
                                    child: Text(
                                      s == DebtSide.receivable
                                          ? 'لا توجد مستحقات لك'
                                          : 'لا توجد التزامات عليك',
                                    ),
                                  )
                                : ListView(
                                    padding: const EdgeInsets.fromLTRB(
                                      12,
                                      6,
                                      12,
                                      90,
                                    ),
                                    children: [
                                      for (final p in side(s)) _partyTile(p),
                                    ],
                                  ),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// إضافة دين يدوي.
class AddDebtSheet extends StatefulWidget {
  const AddDebtSheet({super.key});
  @override
  State<AddDebtSheet> createState() => _AddDebtSheetState();
}

class _AddDebtSheetState extends State<AddDebtSheet> {
  DebtDirection _dir = DebtDirection.owedToMe;
  final _party = TextEditingController();
  final _phone = TextEditingController();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  DateTime _date = DateTime.now();
  DateTime? _due;
  String? _error;
  bool _saving = false;

  String _iso(DateTime d) => d.toIso8601String().substring(0, 10);

  Future<void> _save() async {
    final currency = context.read<SettingsProvider>().defaultCurrency;
    final amount = double.tryParse(
      _amount.text.replaceAll(',', '.').replaceAll('٫', '.').trim(),
    );
    final d = Debt(
      direction: _dir,
      party: _party.text,
      phone: _phone.text,
      amount: amount ?? 0,
      currency: currency,
      dateIso: _iso(_date),
      dueIso: _due == null ? '' : _iso(_due!),
      note: _note.text,
    );
    final errors = d.validate();
    if (errors.isNotEmpty) {
      setState(() => _error = errors.first);
      return;
    }
    setState(() => _saving = true);
    try {
      await DbHelper.instance.saveDebt(d);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'تعذر الحفظ: $e';
          _saving = false;
        });
      }
    }
  }

  Future<void> _pick(bool due) async {
    final r = await showDatePicker(
      context: context,
      initialDate: (due ? _due : _date) ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 3650)),
    );
    if (r != null) setState(() => due ? _due = r : _date = r);
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'دين يدوي (قرض أو سلفة أو دين خارج الفواتير)',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              const SizedBox(height: 8),
              SegmentedButton<DebtDirection>(
                key: const Key('debt_direction'),
                segments: const [
                  ButtonSegment(
                    value: DebtDirection.owedToMe,
                    label: Text('لي عنده'),
                  ),
                  ButtonSegment(
                    value: DebtDirection.iOwe,
                    label: Text('عليّ له'),
                  ),
                ],
                selected: {_dir},
                onSelectionChanged: (s) => setState(() => _dir = s.first),
              ),
              TextField(
                key: const Key('debt_party'),
                controller: _party,
                decoration: const InputDecoration(labelText: 'اسم الطرف'),
              ),
              TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'الجوال (اختياري)',
                ),
              ),
              TextField(
                key: const Key('debt_amount'),
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: 'المبلغ'),
              ),
              TextField(
                controller: _note,
                decoration: const InputDecoration(
                  labelText: 'ملاحظة (اختياري)',
                ),
              ),
              Row(
                children: [
                  TextButton.icon(
                    onPressed: () => _pick(false),
                    icon: const Icon(Icons.event_rounded),
                    label: Text('التاريخ ${_iso(_date)}'),
                  ),
                  TextButton.icon(
                    key: const Key('debt_due'),
                    onPressed: () => _pick(true),
                    icon: const Icon(Icons.alarm_rounded),
                    label: Text(_due == null ? 'موعد السداد' : _iso(_due!)),
                  ),
                ],
              ),
              if (_error != null)
                Text(_error!, style: const TextStyle(color: Colors.red)),
              FilledButton(
                key: const Key('debt_save'),
                onPressed: _saving ? null : _save,
                child: const Text('حفظ'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
