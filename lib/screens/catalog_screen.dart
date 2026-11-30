import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../intelligence/registry_engine.dart';
import '../models/catalog_item.dart';
import '../models/invoice.dart';
import '../services/invoices_provider.dart';
import '../services/settings_provider.dart';
import '../utils/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/common.dart';
import '../widgets/ui_kit.dart';
import 'import_center_screen.dart';
import 'open_editor.dart';
import '../security/access_control.dart';
import '../security/access_gate.dart';

/// شاشة كتالوج الأصناف: بحث + بطاقات أصناف بأسعارها وإحصاءات
/// بيعها + إضافة صنف يدوي + استخدام الصنف في فاتورة جديدة.
class CatalogScreen extends StatefulWidget {
  const CatalogScreen({super.key});

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// ورقة إضافة/تعديل صنف في الكتالوج.
  Future<void> _editItemSheet([CatalogSummary? existing]) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final codeCtrl = TextEditingController(text: existing?.code ?? '');
    final unitCtrl = TextEditingController(text: existing?.record?.unit ?? '');
    final priceCtrl = TextEditingController(
      text: existing?.lastPrice == null ? '' : plainNum(existing!.lastPrice!),
    );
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
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isNew ? 'صنف جديد في الكتالوج' : 'تعديل الصنف',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15.5,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameCtrl,
                  decoration: AppTheme.fieldOf(
                    sheetCtx,
                    'اسم الصنف / الوصف',
                    icon: Icons.category_rounded,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: codeCtrl,
                        decoration: AppTheme.fieldOf(
                          sheetCtx,
                          'كود الصنف',
                          hint: 'اختياري',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: unitCtrl,
                        decoration: AppTheme.fieldOf(
                          sheetCtx,
                          'الوحدة',
                          hint: 'كجم / علبة',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: priceCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: AppTheme.fieldOf(
                    sheetCtx,
                    'السعر الافتراضي',
                    hint: 'اختياري',
                    icon: Icons.sell_rounded,
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () async {
                      final name = nameCtrl.text.trim();
                      if (name.isEmpty) {
                        _toast('أدخل اسم الصنف');
                        return;
                      }
                      final provider = sheetCtx.read<InvoicesProvider>();
                      final key =
                          existing?.record?.key ?? 't:${name.toLowerCase()}';
                      final ok = await provider.saveCatalogItem(
                        CatalogItemRecord(
                          id: existing?.record?.id,
                          key: key,
                          name: name,
                          code: codeCtrl.text.trim(),
                          unit: unitCtrl.text.trim(),
                          defaultPrice: parseFlexible(priceCtrl.text),
                          note: existing?.record?.note ?? '',
                          minStock: existing?.record?.minStock ?? 0,
                          leadDays: existing?.record?.leadDays ?? 0,
                          packSize: existing?.record?.packSize ?? 0,
                          lastCost: existing?.record?.lastCost,
                          createdAtIso: existing?.record?.createdAtIso,
                          updatedAtIso: existing?.record?.updatedAtIso,
                        ),
                      );
                      if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                      _toast(ok ? 'تم حفظ الصنف' : 'تعذر الحفظ');
                    },
                    icon: const Icon(Icons.save_rounded),
                    label: const Text('حفظ'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _deleteItem(CatalogSummary s) async {
    final rec = s.record;
    if (rec?.id == null) {
      _toast('هذا الصنف مبني من مستنداتك — احذفه بتعديل مستنداته');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('حذف من الكتالوج'),
        content: Text(
          'سيُحذف "${s.name}" من الكتالوج فقط، وتبقى أسطره في '
          'المستندات المحفوظة كما هي. متابعة؟',
        ),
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
    if (ok != true) return;
    final done = await context.read<InvoicesProvider>().deleteCatalogItem(
      rec!.id!,
    );
    _toast(done ? 'تم الحذف من الكتالوج' : 'تعذر الحذف');
  }

  List<CatalogSummary> _filtered(List<CatalogSummary> all, String q) {
    final query = q.trim().toLowerCase();
    if (query.isEmpty) return all;
    return all
        .where(
          (s) =>
              s.name.toLowerCase().contains(query) ||
              s.code.toLowerCase().contains(query),
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<InvoicesProvider>();
    final scheme = Theme.of(context).colorScheme;
    final list = _filtered(provider.catalogSummaries, _search.text);
    final defaultCurrency = context.read<SettingsProvider>().defaultCurrency;
    return PermissionGate(
      permission: AppPermission.manageCatalog,
      title: 'الأصناف والمخزون',
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الأصناف'),
          backgroundColor: scheme.surface,
          foregroundColor: scheme.onSurface,
          actions: [
            IconButton(
              icon: const Icon(Icons.upload_file_rounded),
              tooltip: 'استيراد ملف ذكي',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const ImportCenterScreen()),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.add_shopping_cart_rounded),
              tooltip: 'صنف جديد',
              onPressed: () => _editItemSheet(),
            ),
          ],
        ),
        body: provider.loading && provider.totalCount == 0
            ? const Center(child: CircularProgressIndicator())
            : list.isEmpty
            ? EmptyState(
                title: _search.text.isEmpty
                    ? 'الكتالوج فارغ'
                    : 'لا نتائج مطابقة',
                message: _search.text.isEmpty
                    ? 'أصنافك تُبنى تلقائياً من مستنداتك، ويمكنك '
                          'إضافتها يدوياً أو استيرادها من ملف Excel '
                          'أو CSV أو PDF أو صورة عبر الاستيراد الذكي.'
                    : 'جرّب كلمة بحث أخرى.',
                icon: Icons.inventory_2_outlined,
                actionLabel: _search.text.isEmpty ? 'إضافة صنف' : null,
                onAction: _search.text.isEmpty ? () => _editItemSheet() : null,
              )
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(0, 6, 0, 96),
                itemCount: list.length + 1,
                itemBuilder: (context, i) {
                  if (i == 0) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      child: TextField(
                        controller: _search,
                        onChanged: (_) => setState(() {}),
                        decoration:
                            AppTheme.fieldOf(
                              context,
                              'ابحث باسم الصنف أو الكود',
                              icon: Icons.search_rounded,
                            ).copyWith(
                              suffixIcon: _search.text.isEmpty
                                  ? null
                                  : IconButton(
                                      icon: const Icon(
                                        Icons.close_rounded,
                                        size: 18,
                                      ),
                                      onPressed: () {
                                        _search.clear();
                                        setState(() {});
                                      },
                                    ),
                            ),
                      ),
                    );
                  }
                  final s = list[i - 1];
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 5,
                      horizontal: 12,
                    ),
                    child: CatalogCard(
                      summary: s,
                      currency: defaultCurrency,
                      onEdit: () => _editItemSheet(s),
                      onDelete: () => _deleteItem(s),
                      onUse: () => openEditor(
                        context,
                        type: DocType.invoice,
                        presetItemName: s.name,
                        presetItemPrice: s.lastPrice,
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

/// بطاقة صنف في الكتالوج.
class CatalogCard extends StatelessWidget {
  const CatalogCard({
    super.key,
    required this.summary,
    required this.currency,
    required this.onEdit,
    required this.onDelete,
    required this.onUse,
  });

  final CatalogSummary summary;
  final String currency;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onUse;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sold = summary.quantity > 0;
    return SoftCard(
      padding: const EdgeInsets.all(13),
      child: Row(
        children: [
          IconBadge(
            icon: Icons.category_rounded,
            color: const Color(0xFF8B5CF6),
            size: 44,
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  summary.name,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: scheme.onSurface,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Text(
                  [
                    if (summary.code.isNotEmpty) 'كود: ${summary.code}',
                    if (summary.record?.unit.isNotEmpty ?? false)
                      'وحدة: ${summary.record!.unit}',
                    sold
                        ? 'مبيعات: ${fmtQty(summary.quantity)}'
                        : 'لا مبيعات بعد',
                  ].join(' • '),
                  style: TextStyle(
                    fontSize: 10.5,
                    color: scheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    _stat(
                      context,
                      'آخر سعر',
                      summary.lastPrice == null
                          ? '—'
                          : fmtMoney(summary.lastPrice!),
                    ),
                    const SizedBox(width: 14),
                    _stat(context, 'الإيراد', fmtMoney(summary.revenue)),
                    const SizedBox(width: 14),
                    _stat(context, 'مستندات', '${summary.docsCount}'),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            children: [
              _iconAction(
                context,
                Icons.edit_rounded,
                onEdit,
                tooltip: 'تعديل',
              ),
              const SizedBox(height: 6),
              _iconAction(
                context,
                Icons.delete_outline_rounded,
                onDelete,
                tooltip: 'حذف',
                color: scheme.error,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stat(BuildContext context, String label, String value) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 9.5, color: scheme.onSurfaceVariant),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: scheme.primary,
          ),
        ),
      ],
    );
  }

  Widget _iconAction(
    BuildContext context,
    IconData icon,
    VoidCallback onTap, {
    required String tooltip,
    Color? color,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: (color ?? scheme.primary).withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 17, color: color ?? scheme.primary),
        ),
      ),
    );
  }
}
