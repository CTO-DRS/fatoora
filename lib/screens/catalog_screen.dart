import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../intelligence/registry_engine.dart';
import '../inventory/stock_engine.dart';
import '../commerce/dozen_pricing_engine.dart';
import '../models/catalog_item.dart';
import '../models/invoice.dart';
import '../scanning/product_classifier_service.dart';
import '../services/inventory_provider.dart';
import '../services/invoices_provider.dart';
import '../services/product_image_service.dart';
import '../services/settings_provider.dart';
import '../utils/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/common.dart';
import '../widgets/ui_kit.dart';
import 'import_center_screen.dart';
import 'open_editor.dart';
import 'product_share_sheet.dart';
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

  /// التصنيف المُختار حالياً للتصفية (null = الكل).
  String? _activeCategory;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// ورقة إضافة/تعديل صنف في الكتالوج — تدعم الصورة والتصنيف.
  Future<void> _editItemSheet([CatalogSummary? existing]) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final codeCtrl = TextEditingController(text: existing?.code ?? '');
    final unitCtrl = TextEditingController(text: existing?.record?.unit ?? '');
    final priceCtrl = TextEditingController(
      text: existing?.lastPrice == null ? '' : plainNum(existing!.lastPrice!),
    );
    final categoryCtrl = TextEditingController(
      text: existing?.record?.category ?? '',
    );
    final modelCtrl = TextEditingController(
      text: existing?.record?.modelNumber ?? '',
    );
    final dozenPriceCtrl = TextEditingController(
      text: existing?.record?.dozenPrice == null
          ? ''
          : plainNum(existing!.record!.dozenPrice!),
    );
    // نسخة محلية من مسار الصورة حتى الحفظ — لا نكتب في القاعدة إلا عند التأكيد.
    String imagePath = existing?.record?.imagePath ?? '';
    final isNew = existing == null;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) => Padding(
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
                      isNew ? 'صنف جديد في الكتالوج' : 'تعديل الصنف',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15.5,
                      ),
                    ),
                    const SizedBox(height: 12),
                    // صورة المنتج: معاينة + اختيار من المعرض/الكاميرا.
                    Center(
                      child: _ProductImagePreview(
                        relativePath: imagePath,
                        onPickGallery: () async {
                          final p = await ProductImageService.pickFromGallery();
                          if (p != null) {
                            // حذف الصورة القديمة إن كانت مؤقتة لهذا التعديل.
                            if (imagePath.isNotEmpty &&
                                imagePath != (existing?.record?.imagePath ?? '')) {
                              await ProductImageService.deleteIfPossible(imagePath);
                            }
                            imagePath = p;
                            setSheetState(() {});
                          }
                        },
                        onPickCamera: () async {
                          final p = await ProductImageService.pickFromCamera();
                          if (p != null) {
                            if (imagePath.isNotEmpty &&
                                imagePath != (existing?.record?.imagePath ?? '')) {
                              await ProductImageService.deleteIfPossible(imagePath);
                            }
                            imagePath = p;
                            setSheetState(() {});
                          }
                        },
                        onRemove: () async {
                          if (imagePath.isNotEmpty &&
                              imagePath != (existing?.record?.imagePath ?? '')) {
                            await ProductImageService.deleteIfPossible(imagePath);
                          }
                          imagePath = '';
                          setSheetState(() {});
                        },
                        onSuggest: () async {
                          if (imagePath.isEmpty) return;
                          final file =
                              await ProductImageService.resolveFile(imagePath);
                          if (file == null) return;
                          final messenger = ScaffoldMessenger.of(sheetCtx);
                          try {
                            final result =
                                await ProductClassifierService.instance
                                    .classifyImage(file.path);
                            if (result.isEmpty) {
                              messenger.showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'لم أتعرف على منتج في الصورة — جرّب صورة أوضح',
                                  ),
                                ),
                              );
                              return;
                            }
                            // تعبئة الاسم والتصنيف إن كانا فارغين (لا نكتب على
                            // إدخال المستخدم الحالي احتراماً لاختياره).
                            if (nameCtrl.text.trim().isEmpty) {
                              nameCtrl.text = result.suggestedName;
                            }
                            if (categoryCtrl.text.trim().isEmpty) {
                              categoryCtrl.text = result.suggestedCategory;
                            }
                            final topLabel = result.labels.first;
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(
                                  topLabel.hasArabic
                                      ? 'اقترحت: ${topLabel.labelAr} '
                                          '(${(topLabel.confidence * 100).toStringAsFixed(0)}%)'
                                      : 'اقترحت: ${topLabel.labelEn} '
                                          '(${(topLabel.confidence * 100).toStringAsFixed(0)}%)',
                                ),
                                duration: const Duration(seconds: 3),
                              ),
                            );
                          } catch (_) {
                            messenger.showSnackBar(
                              const SnackBar(
                                content: Text('تعذر التصنيف على هذا الجهاز'),
                              ),
                            );
                          }
                        },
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
                              'كود الصنف / رقم الصنف',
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
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: categoryCtrl,
                            decoration: AppTheme.fieldOf(
                              sheetCtx,
                              'التصنيف',
                              hint: 'مجوهرات / ملابس...',
                              icon: Icons.label_outline_rounded,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: modelCtrl,
                            decoration: AppTheme.fieldOf(
                              sheetCtx,
                              'رقم الموديل',
                              hint: 'لتجميع الأصناف',
                              icon: Icons.qr_code_2_outlined,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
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
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // سعر الدرزن (12 حبة) + اقتراح ذكي ونسبة التوفير.
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: dozenPriceCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            onChanged: (_) => setSheetState(() {}),
                            decoration: AppTheme.fieldOf(
                              sheetCtx,
                              'سعر الدرزن (12 حبة)',
                              hint: 'اختياري',
                              icon: Icons.inventory_rounded,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Builder(
                            builder: (bCtx) {
                              final piecePrice = parseFlexible(priceCtrl.text);
                              final dozenPrice = parseFlexible(dozenPriceCtrl.text);
                              final suggested = piecePrice != null && piecePrice > 0
                                  ? DozenPricingEngine.suggestDozenPrice(piecePrice)
                                  : null;
                              final savings = (piecePrice != null &&
                                      piecePrice > 0 &&
                                      dozenPrice != null &&
                                      dozenPrice > 0)
                                  ? DozenPricingEngine.savingsPercent(
                                      piecePrice, dozenPrice)
                                  : null;
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (suggested != null)
                                    InkWell(
                                      onTap: () {
                                        dozenPriceCtrl.text = plainNum(suggested);
                                        setSheetState(() {});
                                      },
                                      child: Text(
                                        'اقتراح: ${plainNum(suggested)}',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: Color(0xFF0F766E),
                                          decoration: TextDecoration.underline,
                                        ),
                                      ),
                                    ),
                                  if (savings != null && savings > 0)
                                    Text(
                                      'توفير ${savings.toStringAsFixed(0)}%',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Colors.green.shade700,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  if (savings != null && savings < 0)
                                    Text(
                                      'أغلى ${(-savings).toStringAsFixed(0)}%',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Colors.red.shade700,
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ),
                      ],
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
                              dozenPrice: parseFlexible(dozenPriceCtrl.text),
                              imagePath: imagePath,
                              category: categoryCtrl.text.trim(),
                              modelNumber: modelCtrl.text.trim(),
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
    // حذف صورة المنتج المرتبطة (اجتهادي لا يوقف الحذف).
    if (done && rec.imagePath.isNotEmpty) {
      await ProductImageService.deleteIfPossible(rec.imagePath);
    }
    _toast(done ? 'تم الحذف من الكتالوج' : 'تعذر الحذف');
  }

  List<CatalogSummary> _filtered(List<CatalogSummary> all, String q) {
    final query = q.trim().toLowerCase();
    var out = all;
    if (_activeCategory != null && _activeCategory!.isNotEmpty) {
      final cat = _activeCategory!;
      out = out
          .where((s) => (s.record?.category ?? '').trim() == cat)
          .toList();
    }
    if (query.isEmpty) return out;
    return out
        .where(
          (s) =>
              s.name.toLowerCase().contains(query) ||
              s.code.toLowerCase().contains(query) ||
              (s.record?.category ?? '').toLowerCase().contains(query) ||
              (s.record?.barcode ?? '').toLowerCase().contains(query),
        )
        .toList();
  }

  /// قائمة التصنيفات الموجودة في الكتالوج (مرتبة أبجدياً).
  List<String> _categories(List<CatalogSummary> all) {
    final set = <String>{};
    for (final s in all) {
      final c = (s.record?.category ?? '').trim();
      if (c.isNotEmpty) set.add(c);
    }
    final list = set.toList()..sort();
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<InvoicesProvider>();
    final scheme = Theme.of(context).colorScheme;
    final list = _filtered(provider.catalogSummaries, _search.text);
    final defaultCurrency = context.read<SettingsProvider>().defaultCurrency;
    final cats = _categories(provider.catalogSummaries);
    // خريطة رصيد المخزون الحالي لكل صنف (key → onHand/isLow) — تُحسب من
    // حركات المخزون والفواتير عبر StockEngine. الأصناف بلا حركة مخزون
    // لا تظهر هنا فقاعدها "غير متتبع".
    final inventory = context.watch<InventoryProvider>();
    final stockMap = <String, StockStatus>{};
    if (inventory.loaded) {
      for (final s in inventory.statuses(provider.invoices, provider.catalogRecords)) {
        stockMap[s.key] = s;
      }
    }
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
            : list.isEmpty && _search.text.isEmpty && _activeCategory == null
            ? EmptyState(
                title: 'الكتالوج فارغ',
                message: 'أصنافك تُبنى تلقائياً من مستنداتك، ويمكنك '
                      'إضافتها يدوياً أو استيرادها من ملف Excel '
                      'أو CSV أو PDF أو صورة عبر الاستيراد الذكي.',
                icon: Icons.inventory_2_outlined,
                actionLabel: 'إضافة صنف',
                onAction: () => _editItemSheet(),
              )
            : CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      child: TextField(
                        controller: _search,
                        onChanged: (_) => setState(() {}),
                        decoration: AppTheme.fieldOf(
                          context,
                          'ابحث بالاسم أو الكود أو التصنيف أو الباركود',
                          icon: Icons.search_rounded,
                        ).copyWith(
                          suffixIcon: _search.text.isEmpty
                              ? null
                              : IconButton(
                                  icon: const Icon(Icons.close_rounded, size: 18),
                                  onPressed: () {
                                    _search.clear();
                                    setState(() {});
                                  },
                                ),
                        ),
                      ),
                    ),
                  ),
                  if (cats.isNotEmpty)
                    SliverToBoxAdapter(
                      child: _CategoryChipsBar(
                        categories: cats,
                        active: _activeCategory,
                        onSelect: (c) =>
                            setState(() => _activeCategory = c),
                      ),
                    ),
                  if (list.isEmpty)
                    const SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: Padding(
                          padding: EdgeInsets.all(32),
                          child: Text(
                            'لا نتائج مطابقة — جرّب كلمة بحث أو تصنيفاً آخر.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
                      sliver: SliverList.builder(
                        itemCount: list.length,
                        itemBuilder: (context, i) {
                          final s = list[i];
                          final stock = s.record != null
                              ? stockMap[s.record!.key]
                              : null;
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: CatalogCard(
                              summary: s,
                              currency: defaultCurrency,
                              stock: stock,
                              onEdit: () => _editItemSheet(s),
                              onDelete: () => _deleteItem(s),
                              onUse: () => openEditor(
                                context,
                                type: DocType.invoice,
                                presetItemName: s.name,
                                presetItemPrice: s.lastPrice,
                              ),
                              onShare: () => showProductShareSheet(context, s),
                            ),
                          );
                        },
                      ),
                    ),
                ],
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
    this.stock,
    this.onShare,
  });

  final CatalogSummary summary;
  final String currency;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onUse;

  /// مشاركة بطاقة المنتج (اختياري — إن لم يُمرَّر لا يظهر الزر).
  final VoidCallback? onShare;

  /// حالة المخزون المرتبطة بالصنف (null = غير متتبع في المخزون).
  final StockStatus? stock;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sold = summary.quantity > 0;
    final category = summary.category;
    return SoftCard(
      padding: const EdgeInsets.all(13),
      child: Row(
        children: [
          _CatalogThumb(summary: summary, size: 56),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        summary.name,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: scheme.onSurface,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (category.isNotEmpty)
                      Container(
                        margin: const EdgeInsets.only(right: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0x1A12B886),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: const Color(0x3312B886),
                          ),
                        ),
                        child: Text(
                          category,
                          style: const TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF0F766E),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  [
                    if (summary.code.isNotEmpty) 'رقم الصنف: ${summary.code}',
                    if (summary.record?.unit.isNotEmpty ?? false)
                      'وحدة: ${summary.record!.unit}',
                    if (summary.record?.barcode.isNotEmpty ?? false)
                      'باركود: ${summary.record!.barcode}',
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
                      'السعر',
                      summary.lastPrice == null
                          ? '—'
                          : fmtMoney(summary.lastPrice!),
                    ),
                    const SizedBox(width: 14),
                    _stat(context, 'الإيراد', fmtMoney(summary.revenue)),
                    const SizedBox(width: 14),
                    _stat(context, 'مستندات', '${summary.docsCount}'),
                    if (stock != null) ...[
                      const SizedBox(width: 14),
                      _stockStat(context, stock!),
                    ],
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
                Icons.add_circle_rounded,
                onUse,
                tooltip: 'استخدام في فاتورة',
              ),
              if (onShare != null) ...[
                const SizedBox(height: 6),
                _iconAction(
                  context,
                  Icons.share_rounded,
                  onShare!,
                  tooltip: 'مشاركة بطاقة المنتج',
                ),
              ],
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

  /// عرض رصيد المخزون: أحمر عند النقص، نعناعي عند التوفر.
  Widget _stockStat(BuildContext context, StockStatus s) {
    final low = s.isLow;
    final color = low ? Colors.red.shade700 : const Color(0xFF0F766E);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'المخزون',
          style: TextStyle(
            fontSize: 9.5,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (low)
              Icon(Icons.warning_amber_rounded, size: 11, color: color)
            else
              Icon(Icons.check_circle_outline, size: 11, color: color),
            const SizedBox(width: 2),
            Text(
              fmtQty(s.onHand),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ],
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

/// صورة مصغّرة لصنف الكتالوج: تُظهر الصورة المحفوظة إن وُجدت،
/// وإلا أيقونة احتياطية بألوان النعناعي/التيل.
class _CatalogThumb extends StatefulWidget {
  const _CatalogThumb({required this.summary, required this.size});

  final CatalogSummary summary;
  final double size;

  @override
  State<_CatalogThumb> createState() => _CatalogThumbState();
}

class _CatalogThumbState extends State<_CatalogThumb> {
  File? _file;

  @override
  void initState() {
    super.initState();
    _resolveFile();
  }

  @override
  void didUpdateWidget(_CatalogThumb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.summary.imagePath != widget.summary.imagePath) {
      _resolveFile();
    }
  }

  Future<void> _resolveFile() async {
    final path = widget.summary.imagePath;
    if (path.isEmpty) {
      if (mounted) setState(() => _file = null);
      return;
    }
    final f = await ProductImageService.resolveFile(path);
    if (mounted) {
      setState(() => _file = f);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    if (_file != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.file(
          _file!,
          width: s,
          height: s,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (context, error, stack) => _fallback(s),
        ),
      );
    }
    return _fallback(s);
  }

  Widget _fallback(double s) {
    return Container(
      width: s,
      height: s,
      decoration: BoxDecoration(
        color: const Color(0x1A12B886),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0x3312B886)),
      ),
      child: const Icon(
        Icons.inventory_2_rounded,
        color: Color(0xFF0F766E),
        size: 24,
      ),
    );
  }
}

/// شريط رقاقات التصنيفات للتصفية السريعة.
class _CategoryChipsBar extends StatelessWidget {
  const _CategoryChipsBar({
    required this.categories,
    required this.active,
    required this.onSelect,
  });

  final List<String> categories;
  final String? active;
  final ValueChanged<String?> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          _chip(context, 'الكل', null),
          for (final c in categories) _chip(context, c, c),
        ],
      ),
    );
  }

  Widget _chip(BuildContext context, String label, String? value) {
    final selected = active == value;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: FilterChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onSelect(selected ? null : value),
        selectedColor: const Color(0xFF12B886),
        labelStyle: TextStyle(
          color: selected ? Colors.white : const Color(0xFF0F766E),
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
        backgroundColor: const Color(0x140F766E),
        side: const BorderSide(color: Color(0x3312B886)),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        showCheckmark: false,
        padding: const EdgeInsets.symmetric(horizontal: 6),
      ),
    );
  }
}

/// معاينة صورة المنتج في ورقة التعديل: تستعرض الصورة المحفوظة
/// أو أيقونة الاحتياط، مع أزرار اختيار من المعرض/الكاميرا وحذف.
class _ProductImagePreview extends StatefulWidget {
  const _ProductImagePreview({
    required this.relativePath,
    required this.onPickGallery,
    required this.onPickCamera,
    required this.onRemove,
    this.onSuggest,
  });

  final String relativePath;
  final Future<void> Function() onPickGallery;
  final Future<void> Function() onPickCamera;
  final Future<void> Function() onRemove;

  /// اقتراح اسم وتصنيف من الصورة بالذكاء الاصطناعي (اختياري). يُفعّل الزر
  /// عند وجود صورة.
  final Future<void> Function()? onSuggest;

  @override
  State<_ProductImagePreview> createState() => _ProductImagePreviewState();
}

class _ProductImagePreviewState extends State<_ProductImagePreview> {
  File? _file;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(_ProductImagePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.relativePath != widget.relativePath) {
      _loading = true;
      _resolve();
    }
  }

  Future<void> _resolve() async {
    final path = widget.relativePath;
    if (path.isEmpty) {
      if (mounted) {
        setState(() {
          _file = null;
          _loading = false;
        });
      }
      return;
    }
    final f = await ProductImageService.resolveFile(path);
    if (mounted) {
      setState(() {
        _file = f;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: 132,
          height: 132,
          decoration: BoxDecoration(
            color: const Color(0x140F766E),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0x3312B886), width: 1.5),
          ),
          child: _loading
              ? const Center(
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : _file != null
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Image.file(
                    _file!,
                    width: 132,
                    height: 132,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    errorBuilder: (context, error, stack) =>
                        _placeholder(),
                  ),
                )
              : _placeholder(),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _actionChip(
              icon: Icons.photo_outlined,
              label: 'معرض',
              onTap: widget.onPickGallery,
            ),
            const SizedBox(width: 8),
            _actionChip(
              icon: Icons.camera_alt_outlined,
              label: 'كاميرا',
              onTap: widget.onPickCamera,
            ),
            if (widget.relativePath.isNotEmpty) ...[
              const SizedBox(width: 8),
              _actionChip(
                icon: Icons.delete_outline_rounded,
                label: 'إزالة',
                onTap: widget.onRemove,
                danger: true,
              ),
            ],
          ],
        ),
        if (widget.relativePath.isNotEmpty &&
            widget.onSuggest != null) ...[
          const SizedBox(height: 8),
          _actionChip(
            icon: Icons.auto_awesome_rounded,
            label: 'اقتراح بالذكاء',
            onTap: widget.onSuggest!,
          ),
        ],
      ],
    );
  }

  Widget _placeholder() {
    return const Center(
      child: Icon(
        Icons.add_a_photo_outlined,
        size: 40,
        color: Color(0xFF0F766E),
      ),
    );
  }

  Widget _actionChip({
    required IconData icon,
    required String label,
    required Future<void> Function() onTap,
    bool danger = false,
  }) {
    final color = danger ? Colors.red.shade700 : const Color(0xFF0F766E);
    return ActionChip(
      avatar: Icon(icon, size: 16, color: color),
      label: Text(label, style: TextStyle(color: color, fontSize: 12)),
      backgroundColor: color.withValues(alpha: 0.08),
      side: BorderSide(color: color.withValues(alpha: 0.3)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      onPressed: () async {
        await onTap();
      },
    );
  }
}
