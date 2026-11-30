import 'package:flutter/material.dart';

import '../accounting/chart_of_accounts.dart';
import '../accounting/cost_center.dart';
import '../accounting/double_entry.dart';
import '../accounting/manual_entry.dart';
import '../database/db_helper.dart';
import '../utils/app_theme.dart';
import '../widgets/ui_kit.dart';

/// شاشة القيد المحاسبي اليدوي: بناء قيد مزدوج متوازن سطراً سطراً
/// (حساب + طرف + مبلغ + مركز تكلفة اختياري)، مع مجاميع حية للطرفين
/// ورفض صريح لأي قيد غير متوازن عبر المحرك الأم `buildBalancedEntry`.
///
/// التبعيات محقونة لتكون الشاشة قابلة للاختبار بلا قاعدة بيانات:
/// [loadAccounts] و[loadCenters] و[postEntry] تستبدل بمُطابقات وهمية
/// في الاختبارات، وتعتمد قيماً افتراضية من `DbHelper.instance`.
class JournalEntryScreen extends StatefulWidget {
  const JournalEntryScreen({
    super.key,
    this.initialCurrency = '',
    this.loadAccounts,
    this.loadCenters,
    this.postEntry,
  });

  /// العملة الافتراضية من إعدادات المنشأة — نص قابل للتعديل.
  final String initialCurrency;

  final Future<List<AccountNode>> Function()? loadAccounts;
  final Future<List<CostCenter>> Function()? loadCenters;
  final Future<void> Function(BalancedEntry entry)? postEntry;

  @override
  State<JournalEntryScreen> createState() => _JournalEntryScreenState();
}

/// حالة السطر داخل الشاشة: المسودة النقية + متحكمات النص المرافقة،
/// فتحرير النص لا يعيد بناء المتحكم ولا يفقد المؤشر.
class _LineState {
  _LineState() : draft = ManualEntryLine();

  final ManualEntryLine draft;
  final TextEditingController amountCtrl = TextEditingController();
  final TextEditingController noteCtrl = TextEditingController();

  void dispose() {
    amountCtrl.dispose();
    noteCtrl.dispose();
  }
}

class _JournalEntryScreenState extends State<JournalEntryScreen> {
  final _descCtrl = TextEditingController();
  DateTime _date = DateTime.now();
  late final TextEditingController _currencyCtrl;
  final _lines = <_LineState>[_LineState()];
  List<AccountNode> _accounts = [];
  List<CostCenter> _centers = [];
  List<String> _errors = [];
  bool _loading = true;
  bool _posting = false;

  @override
  void initState() {
    super.initState();
    _currencyCtrl = TextEditingController(text: widget.initialCurrency);
    _reload();
  }

  @override
  void dispose() {
    _descCtrl.dispose();
    _currencyCtrl.dispose();
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  Future<void> _reload() async {
    try {
      final accounts =
          await (widget.loadAccounts ?? DbHelper.instance.getAccounts)();
      final centers =
          await (widget.loadCenters ?? DbHelper.instance.getCostCenters)();
      if (!mounted) return;
      setState(() {
        _accounts = accounts;
        _centers = centers;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  /// مجموع المدين الحي من نصوص الأسطر (قيمة الاستماع الفوري).
  double get _debitSum {
    var s = 0.0;
    for (final l in _lines) {
      if (l.draft.side == ManualSide.debit) {
        s += parseAmountText(l.amountCtrl.text) ?? 0;
      }
    }
    return s;
  }

  /// مجموع الدائن الحي من نصوص الأسطر.
  double get _creditSum {
    var s = 0.0;
    for (final l in _lines) {
      if (l.draft.side == ManualSide.credit) {
        s += parseAmountText(l.amountCtrl.text) ?? 0;
      }
    }
    return s;
  }

  bool get _balanced => (_debitSum - _creditSum).abs() <= kBalancedEpsilon;

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _date = picked);
  }

  ManualEntryDraft _draft() {
    for (final l in _lines) {
      l.draft.amountText = l.amountCtrl.text;
      l.draft.note = l.noteCtrl.text;
    }
    return ManualEntryDraft(
      dateIso: _dateIso(_date),
      currency: _currencyCtrl.text,
      description: _descCtrl.text,
      lines: [for (final l in _lines) l.draft.clone()],
    );
  }

  static String _dateIso(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  Future<void> _save() async {
    if (_posting) return;
    setState(() => _posting = true);
    try {
      final result = _draft().build(
        entryGroup: 'manual_${DateTime.now().millisecondsSinceEpoch}',
      );
      if (!result.ok || result.entry == null) {
        setState(() {
          _errors = result.errors;
          _posting = false;
        });
        return;
      }
      final entry = result.entry!;
      final post = widget.postEntry ?? DbHelper.instance.postBalancedEntry;
      await post(entry);
      if (!mounted) return;
      _toast(
        'حُفظ القيد المتوازن: مدين ${entry.debitTotal.toStringAsFixed(2)} — '
        'دائن ${entry.creditTotal.toStringAsFixed(2)}',
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errors = [e.toString().replaceFirst('Exception: ', '')];
        _posting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('قيد محاسبي يدوي'),
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                _totalsCard(context),
                const SizedBox(height: 12),
                _headerCard(context),
                const SizedBox(height: 14),
                for (var i = 0; i < _lines.length; i++) _lineCard(context, i),
                OutlinedButton.icon(
                  onPressed: () => setState(() => _lines.add(_LineState())),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('إضافة سطر'),
                ),
                if (_errors.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  _errorsCard(context),
                ],
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _posting ? null : _save,
                  icon: _posting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.check_rounded),
                  label: const Text('حفظ القيد'),
                ),
                const SizedBox(height: 8),
                Text(
                  'يُرفض أي قيد غير متوازن بناءً — مجموع المدين يساوي '
                  'مجموع الدائن دائماً داخل العملة الواحدة',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
    );
  }

  Widget _totalsCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final balanced = _balanced;
    final statusColor = balanced
        ? Colors.green.shade700
        : Colors.amber.shade800;
    return SoftCard(
      child: Row(
        children: [
          Expanded(child: _totalCell(context, 'المدين', _debitSum)),
          Expanded(child: _totalCell(context, 'الدائن', _creditSum)),
          Expanded(
            child: Column(
              children: [
                Text(
                  'الفرق',
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  (_debitSum - _creditSum).abs().toStringAsFixed(2),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: statusColor,
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      balanced
                          ? Icons.check_circle_rounded
                          : Icons.warning_amber_rounded,
                      size: 13,
                      color: statusColor,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      balanced ? 'متوازن' : 'غير متوازن',
                      style: TextStyle(fontSize: 10.5, color: statusColor),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _totalCell(BuildContext context, String label, double value) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
        ),
        Text(
          value.toStringAsFixed(2),
          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }

  Widget _headerCard(BuildContext context) {
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _currencyCtrl,
                  decoration: AppTheme.fieldOf(
                    context,
                    'العملة',
                    icon: Icons.payments_rounded,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.event_rounded, size: 18),
                label: Text(_dateIso(_date)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _descCtrl,
            decoration: AppTheme.fieldOf(
              context,
              'وصف القيد',
              hint: 'مثل: تسوية افتتاحية أو تصحيح رصيد',
              icon: Icons.notes_rounded,
            ),
          ),
        ],
      ),
    );
  }

  Widget _lineCard(BuildContext context, int index) {
    final state = _lines[index];
    final line = state.draft;
    final accountValues = {for (final a in _accounts) a.key: a};
    final centerValues = {for (final c in _centers) c.id: c};
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SoftCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'سطر ${index + 1}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                Expanded(
                  flex: 2,
                  child: SegmentedButton<ManualSide>(
                    segments: const [
                      ButtonSegment(
                        value: ManualSide.debit,
                        label: Text('مدين'),
                        icon: Icon(Icons.south_west_rounded, size: 16),
                      ),
                      ButtonSegment(
                        value: ManualSide.credit,
                        label: Text('دائن'),
                        icon: Icon(Icons.north_east_rounded, size: 16),
                      ),
                    ],
                    selected: {line.side},
                    onSelectionChanged: (s) =>
                        setState(() => line.side = s.first),
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'إزالة السطر',
                  onPressed: _lines.length <= 1
                      ? null
                      : () {
                          // الإزالة فوراً والتخلص من المتحكمات بعد نزول
                          // السطر من الشجرة في الإطار التالي — لا استخدام
                          // لمتحكم بعد التخلص.
                          final removed = _lines.removeAt(index);
                          setState(() {});
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            removed.dispose();
                          });
                        },
                  icon: const Icon(Icons.delete_outline_rounded, size: 20),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: DropdownButtonFormField<String>(
                    value: accountValues.containsKey(line.account)
                        ? line.account
                        : null,
                    decoration: AppTheme.fieldOf(
                      context,
                      'الحساب',
                      icon: Icons.account_tree_rounded,
                    ),
                    isExpanded: true,
                    items: [
                      for (final a in _accounts)
                        DropdownMenuItem(
                          value: a.key,
                          child: Text(
                            '${a.code} — ${a.nameAr}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) => setState(() => line.account = v ?? ''),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: state.amountCtrl,
                    decoration: AppTheme.fieldOf(context, 'المبلغ'),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    // إعادة الحساب الحي للمجاميع مع كل ضغطة.
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<int>(
                    value: centerValues.containsKey(line.costCenterId)
                        ? line.costCenterId
                        : null,
                    decoration: AppTheme.fieldOf(
                      context,
                      'مركز التكلفة (اختياري)',
                      icon: Icons.hub_rounded,
                    ),
                    isExpanded: true,
                    items: [
                      const DropdownMenuItem<int>(
                        value: null,
                        child: Text('بلا مركز'),
                      ),
                      for (final c in _centers)
                        if (c.id != null)
                          DropdownMenuItem(
                            value: c.id,
                            child: Text(
                              c.displayLabel,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                    ],
                    onChanged: (v) => setState(() => line.costCenterId = v),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: state.noteCtrl,
                    decoration: AppTheme.fieldOf(
                      context,
                      'وصف السطر (اختياري)',
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _errorsCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.error_outline_rounded, color: scheme.error, size: 18),
              const SizedBox(width: 6),
              Text(
                'تعذّر حفظ القيد',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.bold,
                  color: scheme.error,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final e in _errors)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text('• $e', style: const TextStyle(fontSize: 12)),
            ),
        ],
      ),
    );
  }
}
