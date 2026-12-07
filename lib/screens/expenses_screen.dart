import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../accounting/cost_center.dart' show CostCenter;
import '../database/db_helper.dart';
import '../intelligence/expense_classifier.dart';
import '../intelligence/text_utils.dart';
import '../models/expense.dart';
import '../services/settings_provider.dart';
import '../services/store_write_guard.dart';
import '../utils/formatters.dart';
import '../security/access_control.dart';
import '../security/access_gate.dart';

/// شاشة المصروفات: تسجيل وعرض وتصنيف المصروفات مع تصنيف تلقائي
/// يتعلم من تصحيحات المستخدم، وإجماليات مفصولة حسب العملة.
class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  List<ExpenseRecord> _expenses = [];
  List<CostCenter> _centers = [];
  bool _loading = true;
  String _filterCategory = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// خريطة المُعرّف ← المركز لعرض اسمه على البطاقات دون بحث آخر.
  Map<int, CostCenter> get _centersById => {
    for (final c in _centers)
      if (c.id != null) c.id!: c,
  };

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final list = await DbHelper.instance.getExpenses();
      final centers = await DbHelper.instance.getCostCenters();
      if (!mounted) return;
      setState(() {
        _expenses = list;
        _centers = centers;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// إضافة أو تعديل مصروف (ورقة سفلية).
  Future<void> _editSheet([ExpenseRecord? existing]) async {
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final amountCtrl = TextEditingController(
      text: existing == null ? '' : fmtMoney(existing.amount),
    );
    final noteCtrl = TextEditingController(text: existing?.note ?? '');
    String category = existing?.category ?? 'أخرى';
    ExpenseMethod method = existing?.method ?? ExpenseMethod.cash;
    DateTime date = existing?.date ?? DateTime.now();
    bool aiApplied = false;
    int? costCenterId = existing?.costCenterId;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheet) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(sheetCtx).viewInsets.bottom,
            left: 18,
            right: 18,
            top: 10,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  existing == null ? 'مصروف جديد' : 'تعديل مصروف',
                  style: Theme.of(sheetCtx).textTheme.titleMedium,
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'وصف المصروف',
                    border: OutlineInputBorder(),
                    hintText: 'مثال: فاتورة كهرباء شهر يناير',
                  ),
                  onChanged: (v) {
                    // التصنيف التلقائي الحي أثناء الكتابة
                    // (المصروف الجديد فقط — التعديل يبقي تصنيفه).
                    if (existing == null) {
                      final c = ExpenseClassifier.classify(v);
                      if (ExpenseClassifier.isConfident(c)) {
                        setSheet(() {
                          category = c.category;
                          aiApplied = true;
                        });
                      }
                    }
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'المبلغ',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: category,
                  decoration: const InputDecoration(
                    labelText: 'التصنيف',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final c in kExpenseCategories)
                      DropdownMenuItem(value: c, child: Text(c)),
                  ],
                  onChanged: (v) {
                    if (v != null)
                      setSheet(() {
                        category = v;
                        aiApplied = false;
                      });
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<ExpenseMethod>(
                  value: method,
                  decoration: const InputDecoration(
                    labelText: 'طريقة الدفع',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final m in ExpenseMethod.values)
                      DropdownMenuItem(value: m, child: Text(m.label)),
                  ],
                  onChanged: (v) {
                    if (v != null) setSheet(() => method = v);
                  },
                ),
                const SizedBox(height: 10),
                // مركز التكلفة: اختياري — «بلا مركز» يترك القيمة فارغة.
                DropdownButtonFormField<int?>(
                  value: _centersById.containsKey(costCenterId)
                      ? costCenterId
                      : null,
                  decoration: const InputDecoration(
                    labelText: 'مركز التكلفة (اختياري)',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('بلا مركز'),
                    ),
                    for (final c in _centers)
                      DropdownMenuItem<int?>(
                        value: c.id,
                        child: Text(c.displayLabel),
                      ),
                  ],
                  onChanged: (v) => setSheet(() => costCenterId = v),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'التاريخ: ${DateFormat('yyyy/MM/dd').format(date)}',
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: sheetCtx,
                          initialDate: date,
                          firstDate: DateTime(2020),
                          lastDate: DateTime.now().add(
                            const Duration(days: 365),
                          ),
                        );
                        if (picked != null) setSheet(() => date = picked);
                      },
                      icon: const Icon(Icons.calendar_month_rounded, size: 18),
                      label: const Text('تغيير'),
                    ),
                  ],
                ),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'ملاحظات',
                    border: OutlineInputBorder(),
                    hintText: 'اختياري',
                  ),
                  maxLines: 2,
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () async {
                    final amount = double.tryParse(
                      amountCtrl.text.replaceAll(',', ''),
                    );
                    if (titleCtrl.text.trim().isEmpty ||
                        amount == null ||
                        amount <= 0) {
                      return;
                    }
                    // تعلم التصنيف من اختيار المستخدم.
                    final titleNorm = normalizeArabic(
                      titleCtrl.text.trim().toLowerCase(),
                    );
                    await DbHelper.instance.learnExpenseCategory(
                      titleNorm,
                      category,
                    );
                    final record = ExpenseRecord(
                      id: existing?.id,
                      title: titleCtrl.text.trim(),
                      category: category,
                      amount: amount,
                      dateIso: DateFormat('yyyy-MM-dd').format(date),
                      method: method,
                      currency: context
                          .read<SettingsProvider>()
                          .defaultCurrency,
                      note: noteCtrl.text.trim(),
                      isAiClassified: aiApplied,
                      costCenterId: costCenterId,
                      createdAtIso: existing?.createdAtIso,
                    );
                    // حفظ المصروف (جديداً أو تعديلاً) ملفوفاً بقفل كتابة
                    // المتجر لمنع تبديل المتجر أثناء الحفظ.
                    await guardSaveExpense(record);
                    if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                  },
                  icon: const Icon(Icons.save_rounded),
                  label: const Text('حفظ المصروف'),
                ),
                const SizedBox(height: 18),
              ],
            ),
          ),
        ),
      ),
    );
    _load();
  }

  Future<void> _delete(ExpenseRecord e) async {
    if (e.id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('حذف المصروف'),
        content: const Text('سيُحذف هذا المصروف نهائياً. هل تريد المتابعة؟'),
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
    if (ok != true || !mounted) return;
    await DbHelper.instance.deleteExpense(e.id!);
    _toast('تم حذف المصروف');
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // الفلترة والإجماليات.
    final filtered = _filterCategory.isEmpty
        ? _expenses
        : _expenses.where((e) => e.category == _filterCategory).toList();
    final byCurrency = <String, double>{};
    for (final e in filtered) {
      final cur = e.currency.trim().isEmpty ? '' : e.currency.trim();
      byCurrency[cur] = (byCurrency[cur] ?? 0) + e.amount;
    }
    final categories = _expenses.map((e) => e.category).toSet().toList()
      ..sort();

    return PermissionGate(
      permission: AppPermission.recordExpenses,
      title: 'المصروفات',
      child: Scaffold(
        appBar: AppBar(title: const Text('المصروفات')),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _editSheet(),
          icon: const Icon(Icons.add),
          label: const Text('مصروف جديد'),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
                  children: [
                    // إجماليات حسب العملة.
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'إجمالي المصروفات (${filtered.length} سجل)',
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            const SizedBox(height: 8),
                            if (byCurrency.isEmpty)
                              Text(
                                'لا مصروفات بعد — أضف أول مصروف بالزر العائم',
                                style: Theme.of(context).textTheme.bodySmall,
                              )
                            else
                              Wrap(
                                spacing: 10,
                                children: [
                                  for (final e in byCurrency.entries)
                                    Chip(
                                      avatar: const Icon(
                                        Icons.payments_outlined,
                                        size: 16,
                                      ),
                                      label: Text(
                                        '${fmtMoney(e.value)}${e.key.isEmpty ? '' : ' ${e.key}'}',
                                      ),
                                    ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    // فلتر التصنيف.
                    if (categories.isNotEmpty)
                      SizedBox(
                        height: 38,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            ChoiceChip(
                              label: const Text('الكل'),
                              selected: _filterCategory.isEmpty,
                              onSelected: (_) =>
                                  setState(() => _filterCategory = ''),
                            ),
                            const SizedBox(width: 8),
                            for (final c in categories) ...[
                              ChoiceChip(
                                label: Text(c),
                                selected: _filterCategory == c,
                                onSelected: (_) =>
                                    setState(() => _filterCategory = c),
                              ),
                              const SizedBox(width: 8),
                            ],
                          ],
                        ),
                      ),
                    const SizedBox(height: 6),
                    // القائمة.
                    for (final e in filtered)
                      Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: scheme.primaryContainer.withValues(
                              alpha: 0.6,
                            ),
                            child: Icon(
                              Icons.receipt_long_outlined,
                              size: 20,
                              color: scheme.primary,
                            ),
                          ),
                          title: Text(
                            e.title,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5,
                            ),
                          ),
                          subtitle: Text(
                            '${e.category} • ${fmtDate(e.dateIso)} • ${e.method.label}'
                            '${e.isAiClassified ? ' • تصنيف تلقائي' : ''}'
                            '${e.costCenterId != null && _centersById.containsKey(e.costCenterId) ? ' • ${_centersById[e.costCenterId]!.nameAr}' : ''}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${fmtMoney(e.amount)}${e.currency.isEmpty ? '' : ' ${e.currency}'}',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: scheme.error,
                                  fontSize: 13,
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.edit_outlined, size: 18),
                                onPressed: () => _editSheet(e),
                              ),
                              IconButton(
                                icon: Icon(
                                  Icons.delete_outline,
                                  size: 18,
                                  color: scheme.error,
                                ),
                                onPressed: () => _delete(e),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}
