import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../inventory/inventory_models.dart';
import '../inventory/stock_engine.dart';
import '../intelligence/text_utils.dart';
import '../services/inventory_provider.dart';
import '../services/invoices_provider.dart';
import '../utils/formatters.dart';
import 'purchase_edit_screen.dart';

/// المخزون والمشتريات والموردون (تعمل دون إنترنت).
class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<InventoryProvider>().load();
    });
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('المخزون والمشتريات'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'المخزون'),
              Tab(text: 'المشتريات'),
              Tab(text: 'الموردون'),
            ],
          ),
        ),
        body: TabBarView(
          children: [_stockTab(context), _purchasesTab(context), _suppliersTab(context)],
        ),
      ),
    );
  }

  // ---------- المخزون ----------

  Widget _stockTab(BuildContext context) {
    final inv = context.watch<InventoryProvider>();
    final invoices = context.watch<InvoicesProvider>();
    final list = inv.statuses(invoices.allInvoices, invoices.catalogRecords);
    final low = list.where((s) => s.isLow).length;
    final reorderText = StockEngine.reorderListText(list);
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _openingStock(context),
                icon: const Icon(Icons.add_box_outlined),
                label: const Text('رصيد افتتاحي'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: reorderText.isEmpty
                    ? null
                    : () async {
                        try {
                          await SharePlus.instance.share(
                            ShareParams(text: reorderText),
                          );
                        } catch (_) {
                          _toast('تعذر المشاركة');
                        }
                      },
                icon: const Icon(Icons.share_outlined),
                label: const Text('قائمة التموين'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (list.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'لا أصناف متتبَّعة بعد. سجّل مشتريات أو رصيداً افتتاحياً لبدء تتبع المخزون؛ '
              'الأصناف التي لا حركة مخزون لها لا تُحسب.',
              textAlign: TextAlign.center,
            ),
          )
        else ...[
          Text(
            low == 0 ? 'لا أصناف منخفضة' : '$low صنف منخفض أو نافد',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: low == 0 ? null : Theme.of(context).colorScheme.error,
            ),
          ),
          const SizedBox(height: 6),
          for (final s in list) _stockTile(context, s),
          const SizedBox(height: 6),
          Text(
            'الأيام المتبقية وكمية إعادة الطلب تقديرات مبنية على معدل بيع آخر 30 يوماً، '
            'وليست حقائق مؤكدة.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ],
    );
  }

  Widget _stockTile(BuildContext context, StockStatus s) {
    final scheme = Theme.of(context).colorScheme;
    final cover = s.daysCover == null
        ? 'لا مبيعات حديثة'
        : 'يكفي ~${s.daysCover!.floor()} يوماً';
    return Card(
      child: ListTile(
        onTap: () => _stockActions(context, s),
        leading: Icon(
          s.isLow ? Icons.warning_amber_rounded : Icons.inventory_2_outlined,
          color: s.isLow ? scheme.error : scheme.primary,
        ),
        title: Text(s.name),
        subtitle: Text(
          'الرصيد: ${fmtQty(s.onHand)} • $cover'
          '${s.reorderQty > 0 ? '\nمقترح الطلب: ${fmtQty(s.reorderQty)}' : ''}',
        ),
        isThreeLine: s.reorderQty > 0,
        trailing: const Icon(Icons.more_vert_rounded),
      ),
    );
  }

  Future<void> _stockActions(BuildContext context, StockStatus s) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.fact_check_outlined),
              title: const Text('تسوية جرد (العدّ الفعلي)'),
              onTap: () => Navigator.pop(c, 'adjust'),
            ),
            ListTile(
              leading: const Icon(Icons.tune_rounded),
              title: const Text('حد الطلب ومدة التوريد والعبوة'),
              onTap: () => Navigator.pop(c, 'settings'),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    if (choice == 'adjust') {
      final v = await _askNumber(context, 'العدّ الفعلي لـ ${s.name}', fmtQty(s.onHand));
      if (v == null || !context.mounted) return;
      final ok = await context.read<InventoryProvider>().adjustTo(item: s, actualCount: v);
      _toast(ok ? 'تمت التسوية' : 'تعذرت التسوية');
    } else if (choice == 'settings') {
      await _settingsDialog(context, s);
    }
  }

  Future<double?> _askNumber(BuildContext context, String title, String initial) {
    final ctrl = TextEditingController(text: initial);
    return showDialog<double>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          autofocus: true,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () {
              final v = parseFlexible(ctrl.text);
              if (v == null || v < 0) return;
              Navigator.pop(c, v);
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
  }

  Future<void> _openingStock(BuildContext context) async {
    final name = TextEditingController();
    final qty = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('رصيد افتتاحي'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'اسم الصنف'),
            ),
            TextField(
              controller: qty,
              decoration: const InputDecoration(labelText: 'الكمية'),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حفظ')),
        ],
      ),
    );
    final n = name.text;
    final q = parseFlexible(qty.text);
    if (ok != true || q == null || !context.mounted) return;
    final saved = await context.read<InventoryProvider>().addOpeningStock(n, q);
    _toast(saved ? 'تم تسجيل الرصيد الافتتاحي' : 'تحقق من الاسم والكمية');
  }

  Future<void> _settingsDialog(BuildContext context, StockStatus s) async {
    final min = TextEditingController(text: s.minStock == 0 ? '' : fmtQty(s.minStock));
    final lead = TextEditingController(text: '${s.leadDays}');
    final pack = TextEditingController(text: s.packSize == 0 ? '' : fmtQty(s.packSize));
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(s.name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: min,
              decoration: const InputDecoration(labelText: 'حد إعادة الطلب'),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
            ),
            TextField(
              controller: lead,
              decoration: const InputDecoration(labelText: 'مدة التوريد (أيام)'),
              keyboardType: TextInputType.number,
            ),
            TextField(
              controller: pack,
              decoration: const InputDecoration(labelText: 'وحدات في الكرتونة/العبوة'),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حفظ')),
        ],
      ),
    );
    final minV = parseFlexible(min.text) ?? 0;
    final leadV = (parseFlexible(lead.text) ?? 0).round();
    final packV = parseFlexible(pack.text) ?? 0;
    if (ok != true || !context.mounted) return;
    final saved = await context.read<InventoryProvider>().saveStockSettings(
      s.key,
      minStock: minV < 0 ? 0 : minV,
      leadDays: leadV < 0 ? 0 : leadV,
      packSize: packV < 0 ? 0 : packV,
    );
    if (!context.mounted) return;
    await context.read<InvoicesProvider>().reloadRegistries();
    _toast(saved ? 'تم الحفظ' : 'تعذر الحفظ');
  }

  // ---------- المشتريات ----------

  Widget _purchasesTab(BuildContext context) {
    final inv = context.watch<InventoryProvider>();
    final payables = inv.payablesByCurrency();
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        FilledButton.icon(
          onPressed: () async {
            await Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const PurchaseEditScreen()),
            );
          },
          icon: const Icon(Icons.add_shopping_cart_rounded),
          label: const Text('شراء جديد'),
        ),
        if (payables.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            'مستحق للموردين: ${payables.entries.map((e) => '${fmtMoney(e.value)} ${e.key}'.trim()).join(' • ')}',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ],
        const SizedBox(height: 8),
        if (inv.purchases.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text('لا مشتريات مسجلة بعد.', textAlign: TextAlign.center),
          ),
        for (final p in inv.purchases)
          Card(
            child: ListTile(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => PurchaseEditScreen(existing: p)),
              ),
              title: Text(p.supplierName.isEmpty ? 'مورد غير مسمى' : p.supplierName),
              subtitle: Text(
                '${fmtDate(p.dateIso)} • ${p.validLines.length} صنف'
                '${p.remaining > 0 ? ' • متبقٍ ${fmtMoney(p.remaining)}' : ''}',
              ),
              trailing: Text('${fmtMoney(p.total)} ${p.currency}'.trim()),
              onLongPress: () => _confirmDelete(context, p),
            ),
          ),
      ],
    );
  }

  Future<void> _confirmDelete(BuildContext context, PurchaseDoc p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('حذف المشتريات'),
        content: const Text('سيُحذف السجل وتُعكس حركات المخزون الناتجة عنه. متابعة؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok != true || p.id == null || !context.mounted) return;
    final done = await context.read<InventoryProvider>().deletePurchase(p.id!);
    _toast(done ? 'تم الحذف' : 'تعذر الحذف');
  }

  // ---------- الموردون ----------

  Widget _suppliersTab(BuildContext context) {
    final inv = context.watch<InventoryProvider>();
    final totals = <String, double>{};
    for (final p in inv.purchases) {
      final k = normalizeArabic(p.supplierName);
      totals[k] = (totals[k] ?? 0) + p.total;
    }
    if (inv.suppliers.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'يُنشأ سجل المورد تلقائياً عند تسجيل أول مشتريات منه.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        for (final s in inv.suppliers)
          Card(
            child: ListTile(
              leading: const Icon(Icons.local_shipping_outlined),
              title: Text(s.name),
              subtitle: Text(s.phone.isEmpty ? '—' : s.phone),
              trailing: Text(fmtMoney(totals[normalizeArabic(s.name)] ?? 0)),
            ),
          ),
      ],
    );
  }
}
