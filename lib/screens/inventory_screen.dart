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
import 'stock_card_screen.dart';

/// المخزون والمشتريات والموردون (تعمل دون إنترنت).
class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  /// ألوان هوية التحليلات: نعناعي #12B886 وتيل #0F766E (لا ذهبي).
  static const Color _mint = Color(0xFF12B886);
  static const Color _teal = Color(0xFF0F766E);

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
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('المخزون والمشتريات'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'المخزون'),
              Tab(text: 'المشتريات'),
              Tab(text: 'الموردون'),
              Tab(text: 'تحليلات'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _stockTab(context),
            _purchasesTab(context),
            _suppliersTab(context),
            _analyticsTab(context),
          ],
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
              leading: const Icon(Icons.history_rounded),
              title: const Text('بطاقة الصنف (سجل الحركة)'),
              onTap: () => Navigator.pop(c, 'card'),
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
      final v = await _askNumber(
        context,
        'العدّ الفعلي لـ ${s.name}',
        fmtQty(s.onHand),
      );
      if (v == null || !context.mounted) return;
      final ok = await context.read<InventoryProvider>().adjustTo(
        item: s,
        actualCount: v,
      );
      _toast(ok ? 'تمت التسوية' : 'تعذرت التسوية');
    } else if (choice == 'card') {
      final lines = StockEngine.card(
        itemKey: s.key,
        movements: context.read<InventoryProvider>().movements,
        docs: context.read<InvoicesProvider>().allInvoices,
      );
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => StockCardScreen(name: s.name, lines: lines),
        ),
      );
    } else if (choice == 'settings') {
      await _settingsDialog(context, s);
    }
  }

  Future<double?> _askNumber(
    BuildContext context,
    String title,
    String initial,
  ) {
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
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('إلغاء'),
          ),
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
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('حفظ'),
          ),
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
    final min = TextEditingController(
      text: s.minStock == 0 ? '' : fmtQty(s.minStock),
    );
    final lead = TextEditingController(text: '${s.leadDays}');
    final pack = TextEditingController(
      text: s.packSize == 0 ? '' : fmtQty(s.packSize),
    );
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
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
            ),
            TextField(
              controller: lead,
              decoration: const InputDecoration(
                labelText: 'مدة التوريد (أيام)',
              ),
              keyboardType: TextInputType.number,
            ),
            TextField(
              controller: pack,
              decoration: const InputDecoration(
                labelText: 'وحدات في الكرتونة/العبوة',
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('حفظ'),
          ),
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

  // ---------- تحليلات المخزون (الدفعة 6) ----------

  Widget _analyticsTab(BuildContext context) {
    final inv = context.watch<InventoryProvider>();
    final invoices = context.watch<InvoicesProvider>();
    final docs = invoices.allInvoices;
    final records = invoices.catalogRecords;
    final best = inv.bestSellers(docs, records, limit: 10);
    final low = inv.lowStockAlerts(docs, records);
    final models = inv.reorderByModel(docs, records);
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    Future<void> shareText(
      String text, {
      String emptyMsg = 'لا قائمة للمشاركة',
    }) async {
      if (text.isEmpty) {
        _toast(emptyMsg);
        return;
      }
      try {
        await SharePlus.instance.share(ShareParams(text: text));
      } catch (_) {
        _toast('تعذرت المشاركة');
      }
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      children: [
        _analyticsHeader(
          context,
          title: 'الأكثر مبيعاً',
          subtitle: 'آخر 30 يوماً • ${best.length} صنف',
          accent: _mint,
          onShare: () => shareText(
            StockEngine.bestSellersListText(best),
            emptyMsg: 'لا مبيعات حديثة للمشاركة',
          ),
        ),
        if (best.isEmpty)
          _emptyHint(context, 'لا مبيعات في آخر 30 يوماً بعد.')
        else
          for (var i = 0; i < best.length; i++)
            _bestSellerTile(context, best[i], i + 1, isDark),
        const SizedBox(height: 20),

        _analyticsHeader(
          context,
          title: 'تنبيهات النقص',
          subtitle: low.isEmpty
              ? 'لا أصناف منخفضة'
              : '$low صنف يحتاج إعادة طلب',
          accent: _teal,
          onShare: () => shareText(
            StockEngine.reorderListText(
              low,
              title: 'تنبيهات النقص — إعادة الطلب',
            ),
            emptyMsg: 'لا تنبيهات نقص للمشاركة',
          ),
        ),
        if (low.isEmpty)
          _emptyHint(context, 'كل الأصناف فوق حد الطلب ومغطاة لمدة التوريد.')
        else
          for (final s in low) _lowStockTile(context, s, scheme),
        const SizedBox(height: 20),

        _analyticsHeader(
          context,
          title: 'إعادة الطلب حسب الموديل',
          subtitle: models.isEmpty
              ? 'لا موديلات بعد'
              : '${models.where((m) => m.reorderQty > 0).length} موديل يحتاج طلباً',
          accent: _mint,
          onShare: () => shareText(
            StockEngine.modelReorderListText(models),
            emptyMsg: 'لا قائمة موديلات للمشاركة',
          ),
        ),
        if (models.isEmpty)
          _emptyHint(
            context,
            'عيّن رقم الموديل لأصناف الكتالوج لتجميعها والتوقع على مستوى الموديل.',
          )
        else
          for (final m in models) _modelReorderTile(context, m, isDark),
        const SizedBox(height: 8),
        Text(
          'الأرقام تقديرات مبنية على معدل بيع آخر 30 يوماً ومدة التوريد، '
          'وليست حقائق مؤكدة.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _analyticsHeader(
    BuildContext context, {
    required String title,
    required String subtitle,
    required Color accent,
    required VoidCallback onShare,
  }) {
    return Row(
      children: [
        Container(
          width: 4,
          height: 34,
          margin: const EdgeInsets.only(left: 8),
          decoration: BoxDecoration(
            color: accent,
            borderRadius: BorderRadius.circular(999),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
              Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
        IconButton(
          tooltip: 'مشاركة',
          onPressed: onShare,
          icon: Icon(Icons.share_outlined, color: accent, size: 20),
        ),
      ],
    );
  }

  Widget _emptyHint(BuildContext context, String msg) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
    child: Text(
      msg,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );

  Widget _bestSellerTile(
    BuildContext context,
    BestSeller s,
    int rank,
    bool isDark,
  ) {
    final chipBg = isDark
        ? _mint.withValues(alpha: 0.18)
        : _mint.withValues(alpha: 0.12);
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          radius: 16,
          backgroundColor: chipBg,
          child: Text(
            '$rank',
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              color: _teal,
              fontSize: 13,
            ),
          ),
        ),
        title: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            if (s.code.isNotEmpty) _chip('كود: ${s.code}', chipBg, _teal),
            if (s.modelNumber.isNotEmpty)
              _chip('موديل: ${s.modelNumber}', chipBg, _teal),
            _chip('مباع: ${fmtQty(s.quantity)}', chipBg, _teal),
            if (s.revenue > 0)
              _chip('إيراد: ${fmtMoney(s.revenue)}', chipBg, _teal),
          ],
        ),
        trailing: Text(
          '${s.docsCount} فاتورة',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        isThreeLine: true,
      ),
    );
  }

  Widget _lowStockTile(
    BuildContext context,
    StockStatus s,
    ColorScheme scheme,
  ) {
    final critical = s.onHand <= 0;
    final accent = critical ? scheme.error : _teal;
    final cover = s.daysCover == null
        ? 'لا مبيعات حديثة'
        : 'يكفي ~${s.daysCover!.floor()} يوماً';
    return Card(
      child: ListTile(
        leading: Icon(
          critical ? Icons.error_outline_rounded : Icons.warning_amber_rounded,
          color: accent,
        ),
        title: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          'الرصيد: ${fmtQty(s.onHand)} • $cover'
          '${s.reorderQty > 0 ? '\nمقترح الطلب: ${fmtQty(s.reorderQty)}' : ''}',
        ),
        isThreeLine: s.reorderQty > 0,
      ),
    );
  }

  Widget _modelReorderTile(
    BuildContext context,
    ModelReorderSuggestion m,
    bool isDark,
  ) {
    final chipBg = isDark
        ? _teal.withValues(alpha: 0.18)
        : _teal.withValues(alpha: 0.12);
    final cover = m.daysCover == null
        ? 'لا مبيعات حديثة'
        : 'يكفي ~${m.daysCover!.floor()} يوماً';
    return Card(
      child: ListTile(
        leading: Icon(
          m.isLow
              ? Icons.inventory_rounded
              : Icons.check_circle_outline_rounded,
          color: m.isLow ? _teal : _mint,
        ),
        title: Text(
          m.displayName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            _chip('موديل: ${m.modelNumber}', chipBg, _teal),
            _chip('الرصيد: ${fmtQty(m.onHand)}', chipBg, _teal),
            if (m.skuCount > 1) _chip('${m.skuCount} أصناف', chipBg, _teal),
            _chip(cover, chipBg, _teal),
          ],
        ),
        trailing: m.reorderQty > 0
            ? Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'اقتراح الطلب',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                  Text(
                    fmtQty(m.reorderQty),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: _teal,
                    ),
                  ),
                ],
              )
            : const Text('—'),
        isThreeLine: true,
      ),
    );
  }

  Widget _chip(String label, Color bg, Color fg) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      label,
      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg),
    ),
  );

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
                MaterialPageRoute(
                  builder: (_) => PurchaseEditScreen(existing: p),
                ),
              ),
              title: Text(
                p.supplierName.isEmpty ? 'مورد غير مسمى' : p.supplierName,
              ),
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
        content: const Text(
          'سيُحذف السجل وتُعكس حركات المخزون الناتجة عنه. متابعة؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('حذف'),
          ),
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
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(fmtMoney(totals[normalizeArabic(s.name)] ?? 0)),
                  IconButton(
                    icon: const Icon(Icons.edit_outlined, size: 20),
                    tooltip: 'تعديل',
                    onPressed: () => _editSupplierSheet(context, s),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline_rounded, size: 20),
                    tooltip: 'حذف',
                    onPressed: () => _confirmDeleteSupplier(context, s),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _editSupplierSheet(
    BuildContext context,
    SupplierRecord? existing,
  ) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final addressCtrl = TextEditingController(text: existing?.address ?? '');
    final noteCtrl = TextEditingController(text: existing?.note ?? '');
    final isNew = existing == null;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetCtx) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(sheetCtx).viewInsets.bottom,
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isNew ? 'مورد جديد' : 'تعديل المورد',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15.5,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'اسم المورد',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: phoneCtrl,
                    decoration: const InputDecoration(
                      labelText: 'الهاتف',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    keyboardType: TextInputType.phone,
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: addressCtrl,
                    decoration: const InputDecoration(
                      labelText: 'العنوان',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: noteCtrl,
                    decoration: const InputDecoration(
                      labelText: 'ملاحظة',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    maxLines: 2,
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () async {
                        final name = nameCtrl.text.trim();
                        if (name.isEmpty) return;
                        final provider = context.read<InventoryProvider>();
                        final rec = SupplierRecord(
                          id: existing?.id,
                          name: name,
                          phone: phoneCtrl.text.trim(),
                          address: addressCtrl.text.trim(),
                          note: noteCtrl.text.trim(),
                        );
                        final ok = await provider.saveSupplier(rec);
                        if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                        if (!ok && sheetCtx.mounted) {
                          ScaffoldMessenger.of(sheetCtx).showSnackBar(
                            const SnackBar(content: Text('تعذر حفظ المورد')),
                          );
                        }
                      },
                      icon: const Icon(Icons.save_rounded),
                      label: const Text('حفظ'),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF12B886),
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDeleteSupplier(
    BuildContext context,
    SupplierRecord s,
  ) async {
    if (s.id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف المورد'),
        content: Text('حذف «${s.name}»؟ لا يُحذف إن كان مستخدماً في مشتريات.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final provider = context.read<InventoryProvider>();
    final ok = await provider.deleteSupplier(s.id!);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'تم حذف المورد «${s.name}»'
              : 'لا يمكن حذف المورد — مستخدم في مشتريات قائمة',
        ),
      ),
    );
  }
}
