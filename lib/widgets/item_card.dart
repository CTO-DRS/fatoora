import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../intelligence/models.dart';
import '../intelligence/registry_engine.dart';
import '../commerce/quick_item_search.dart';
import '../models/invoice_item.dart';
import '../screens/barcode_scan_page.dart';
import '../screens/dozen_pricing_sheet.dart';
import '../services/editor_provider.dart';
import '../services/intelligence_provider.dart';
import '../services/invoices_provider.dart';
import '../services/product_image_service.dart';
import '../utils/app_theme.dart';
import '../utils/formatters.dart';
import 'common.dart';

/// الأحرف المسموح بها في حقول الأرقام (لاتينية وعربية وعلامات عشرية).
final RegExp _numChars = RegExp(r'[0-9\u0660-\u0669\u06F0-\u06F9.,]');

/// بطاقة سطر صنف واحد داخل جدول التحرير:
/// كود الصنف، النوع، الرقم المرجعي، العدد، سعر الفردي، الإجمالي المحسوب، الملاحظات،
/// مع أزرار التثبيت والتكرار والحذف.
class ItemCard extends StatefulWidget {
  const ItemCard({
    super.key,
    required this.item,
    required this.index,
    required this.editor,
  });

  final InvoiceItem item;
  final int index;
  final EditorProvider editor;

  @override
  State<ItemCard> createState() => _ItemCardState();
}

class _ItemCardState extends State<ItemCard> {
  late final TextEditingController _code = TextEditingController(
    text: widget.item.code,
  );
  late final TextEditingController _reference = TextEditingController(
    text: widget.item.reference,
  );
  late final TextEditingController _type = TextEditingController(
    text: widget.item.type,
  );
  late final TextEditingController _quantity = TextEditingController(
    text: widget.item.quantity == null ? '' : plainNum(widget.item.quantity!),
  );
  late final TextEditingController _price = TextEditingController(
    text: widget.item.unitPrice == null ? '' : plainNum(widget.item.unitPrice!),
  );
  late final TextEditingController _notes = TextEditingController(
    text: widget.item.notes,
  );

  /// اقتراحات ذكية للنوع مبنية على تاريخ الاستخدام.
  List<ItemSuggestion> _suggestions = const [];

  /// تنبيه انحراف السعر عن السعر المعتاد للصنف (null = طبيعي).
  String? _priceHint;

  @override
  void dispose() {
    _code.dispose();
    _reference.dispose();
    _type.dispose();
    _quantity.dispose();
    _price.dispose();
    _notes.dispose();
    super.dispose();
  }

  bool get _isTypePinned =>
      widget.editor.pinnedType != null &&
      widget.editor.pinnedType == widget.item.type;

  bool get _isPricePinned =>
      widget.editor.pinnedPrice != null &&
      widget.item.unitPrice != null &&
      widget.editor.pinnedPrice == widget.item.unitPrice;

  InputDecoration _dec(BuildContext context, String label) =>
      AppTheme.fieldOf(context, label);

  /// تحديث النوع مع جلب الاقتراحات الضبابية من ذاكرة الأصناف.
  void _onTypeChanged(String v) {
    widget.editor.updateItem(widget.item.id, type: v);
    final query = v.trim();
    if (query.length < 2) {
      if (_suggestions.isNotEmpty) {
        setState(() => _suggestions = const []);
      }
      return;
    }
    final intel = context.read<IntelligenceProvider>();
    setState(() {
      _suggestions = intel.suggestItems(query, limit: 3);
      // لا نقترح ما يطابق ما كتبه المستخدم حرفياً.
      _suggestions = _suggestions.where((s) => s.type.trim() != query).toList();
    });
  }

  /// تطبيق اقتراح ذكي: يملأ النوع دائماً والحقول الفارغة فقط.
  void _applySuggestion(ItemSuggestion s) {
    widget.editor.applyItemSuggestion(widget.item.id, s);
    final item = widget.item;
    _type.text = item.type;
    if (_code.text.trim().isEmpty && item.code.isNotEmpty) {
      _code.text = item.code;
    }
    if (_reference.text.trim().isEmpty && item.reference.isNotEmpty) {
      _reference.text = item.reference;
    }
    if (_price.text.trim().isEmpty && item.unitPrice != null) {
      _price.text = plainNum(item.unitPrice!);
    }
    setState(() => _suggestions = const []);
  }

  /// اختيار صنف من الكتالوج — يجلب الاسم والكود والسعر والوحدة تلقائياً.
  /// السعر يُنسحب من الكتالوج إلى السطر الحالي. الكود يُملأ فقط إن كان
  /// فارغاً حتى لا يُكتب فوق كود مُعدّل يدوياً. الوحدة تُملأ في ملاحظات
  /// السطر إن وُجدت (الوحدة تُعرض ضمن النوع).
  Future<void> _pickFromCatalog() async {
    final provider = context.read<InvoicesProvider>();
    final summaries = provider.catalogSummaries;
    if (summaries.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('الكتالوج فارغ — أضف أصنافاً من شاشة الأصناف أولاً.'),
        ),
      );
      return;
    }
    final query = TextEditingController();
    final selected = await showModalBottomSheet<CatalogSummary>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          final q = query.text.trim().toLowerCase();
          final list = q.isEmpty
              ? summaries
              : summaries
                    .where(
                      (s) =>
                          s.name.toLowerCase().contains(q) ||
                          s.code.toLowerCase().contains(q) ||
                          (s.record?.category ?? '').toLowerCase().contains(
                            q,
                          ) ||
                          (s.record?.barcode ?? '').toLowerCase().contains(q),
                    )
                    .toList();
          return SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.inventory_2_rounded,
                        color: Color(0xFF0F766E),
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'اختيار صنف من الكتالوج',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(sheetCtx),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: TextField(
                    controller: query,
                    autofocus: true,
                    onChanged: (_) => setSheetState(() {}),
                    decoration: AppTheme.fieldOf(
                      sheetCtx,
                      'ابحث بالاسم أو الكود أو الباركود',
                      icon: Icons.search_rounded,
                    ),
                  ),
                ),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (ctx, i) {
                      final s = list[i];
                      final price = s.lastPrice ?? s.record?.defaultPrice;
                      return ListTile(
                        leading: _CatalogPickThumb(summary: s, size: 44),
                        title: Text(
                          s.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          [
                            if (s.code.isNotEmpty) 'رقم: ${s.code}',
                            if (s.category.isNotEmpty) s.category,
                            if (price != null) fmtMoney(price),
                          ].join(' • '),
                          style: const TextStyle(fontSize: 11),
                        ),
                        onTap: () => Navigator.pop(sheetCtx, s),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ),
          );
        },
      ),
    );
    query.dispose();
    if (selected == null) return;
    // تطبيق الصنف المختار على السطر الحالي.
    final price = selected.lastPrice ?? selected.record?.defaultPrice;
    widget.editor.updateItem(
      widget.item.id,
      type: selected.name,
      code: selected.code,
      unitPrice: price,
      unitPriceEmpty: price == null,
    );
    final item = widget.item;
    _type.text = item.type;
    _code.text = item.code;
    if (price != null) {
      _price.text = plainNum(price);
    }
    setState(() {});
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            price != null
                ? 'تم جلب «${selected.name}» وسعره ${fmtMoney(price)}'
                : 'تم جلب «${selected.name}» (بلا سعر افتراضي)',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  /// يفتح ورقة تسعير الدرزن — يبحث عن سعر الدرزن في الكتالوج إن وُجد.
  Future<void> _openDozenPricing() async {
    final provider = context.read<InvoicesProvider>();
    final itemName = widget.item.type.trim();
    double? catalogDozenPrice;
    // نبحث عن سعر الدرزن في الكتالوج إن كان السطر مرتبطاً بصنف محفوظ.
    if (itemName.isNotEmpty) {
      for (final s in provider.catalogSummaries) {
        if (s.name == itemName && s.hasDozenPrice) {
          catalogDozenPrice = s.dozenPrice;
          break;
        }
      }
    }
    await showDozenPricingSheet(
      context,
      widget.item.id,
      piecePrice: widget.item.unitPrice,
      dozenPrice: catalogDozenPrice,
    );
  }

  /// يفتح ماسح الباركود، ثم يبحث في الكتالوج ويملأ السطر تلقائياً.
  Future<void> _scanBarcode() async {
    final scanned = await Navigator.of(
      context,
    ).push<String>(MaterialPageRoute(builder: (_) => const BarcodeScanPage()));
    if (scanned == null || scanned.trim().isEmpty) return;
    if (!mounted) return;
    final provider = context.read<InvoicesProvider>();
    final catalog = provider.catalogRecords;
    final match = QuickItemSearch.findByCodeOrBarcode(catalog, scanned);
    if (match == null) {
      // لم نجد تطابق — نملأ الكود فقط ليبحث المستخدم.
      widget.editor.updateItem(widget.item.id, code: scanned.trim());
      _code.text = scanned.trim();
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'لم يُعثر على صنف بالباركود $scanned — أُدخل الكود فقط',
          ),
        ),
      );
      return;
    }
    // تطابق — نملأ الاسم والكود والسعر.
    final price = match.defaultPrice;
    widget.editor.updateItem(
      widget.item.id,
      type: match.name,
      code: match.code.isNotEmpty ? match.code : scanned.trim(),
      unitPrice: price,
      unitPriceEmpty: price == null,
    );
    final item = widget.item;
    _type.text = item.type;
    _code.text = item.code;
    if (price != null) {
      _price.text = plainNum(price);
    }
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          price != null
              ? 'وُجد «${match.name}» وسعره ${fmtMoney(price)}'
              : 'وُجد «${match.name}» (بلا سعر)',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  /// تحديث السعر مع فحص ذكي للانحراف عن السعر المعتاد.
  void _onPriceChanged(String v) {
    final price = parseFlexible(v);
    widget.editor.updateItem(
      widget.item.id,
      unitPrice: price,
      unitPriceEmpty: v.trim().isEmpty,
    );
    String? hint;
    if (price != null && price > 0 && widget.item.type.trim().isNotEmpty) {
      hint = context.read<IntelligenceProvider>().priceHintFor(
        widget.item.type,
        price,
      );
    }
    if (_priceHint != hint) {
      setState(() => _priceHint = hint);
    }
  }

  /// نافذة تكرار السطر بعدد محدد (مثال: 15 سطراً لنفس النوع والسعر بضغطة زر).
  Future<void> _showDuplicateDialog() async {
    final controller = TextEditingController(text: '10');
    final count = await showDialog<int>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('تكرار السطر'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'سيتم إنشاء أسطر جديدة بنفس الكود والنوع والسعر، ويبقى حقل العدد فارغاً لإدخاله لكل سطر.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              children: [5, 10, 15, 20]
                  .map(
                    (n) => ActionChip(
                      label: Text('$n'),
                      onPressed: () => controller.text = '$n',
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: AppTheme.fieldOf(dCtx, 'عدد الأسطر (1 - 100)'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx, null),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dCtx, int.tryParse(controller.text.trim())),
            child: const Text('تكرار'),
          ),
        ],
      ),
    );
    if (count != null && count >= 1) {
      widget.editor.duplicateItem(widget.item.id, count.clamp(1, 100));
    }
  }

  /// قائمة سريعة لتثبيت النوع أو السعر من هذا السطر.
  void _showPinSheet() {
    final editor = widget.editor;
    final item = widget.item;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'تثبيت قيم من السطر ${widget.index}',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
            ),
            if (item.type.isNotEmpty)
              ListTile(
                leading: Icon(
                  editor.hasPinnedType && editor.pinnedType == item.type
                      ? Icons.push_pin
                      : Icons.push_pin_outlined,
                  color: Theme.of(sheetCtx).colorScheme.primary,
                ),
                title: Text('تثبيت النوع: ${item.type}'),
                subtitle: const Text(
                  'سيُعبأ النوع تلقائياً في الأسطر الجديدة',
                  style: TextStyle(fontSize: 11.5),
                ),
                onTap: () {
                  editor.togglePinType(item.type);
                  Navigator.pop(sheetCtx);
                },
              ),
            if (item.unitPrice != null)
              ListTile(
                leading: Icon(
                  editor.hasPinnedPrice && editor.pinnedPrice == item.unitPrice
                      ? Icons.push_pin
                      : Icons.push_pin_outlined,
                  color: Theme.of(sheetCtx).colorScheme.primary,
                ),
                title: Text('تثبيت سعر الفردي: ${fmtMoney(item.unitPrice!)}'),
                subtitle: const Text(
                  'سيُعبأ السعر تلقائياً في الأسطر الجديدة',
                  style: TextStyle(fontSize: 11.5),
                ),
                onTap: () {
                  editor.togglePinPrice(item.unitPrice!);
                  Navigator.pop(sheetCtx);
                },
              ),
            if (item.type.isEmpty && item.unitPrice == null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'أدخل النوع أو السعر في هذا السطر أولاً ثم ثبّته.',
                  style: TextStyle(
                    color: Theme.of(sheetCtx).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final item = widget.item;
    return Card(
      elevation: 0,
      color: scheme.surface,
      margin: const EdgeInsets.symmetric(vertical: 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          children: [
            Row(
              children: [
                IndexBadge(index: widget.index),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _code,
                    onChanged: (v) =>
                        widget.editor.updateItem(item.id, code: v),
                    decoration: _dec(context, 'كود الصنف'),
                    textInputAction: TextInputAction.next,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _type,
                    onChanged: _onTypeChanged,
                    decoration: _dec(context, 'النوع / الوصف'),
                    textInputAction: TextInputAction.next,
                  ),
                ),
              ],
            ),
            // الاقتراحات الذكية للنوع (مبنية على تاريخ استخدامك).
            if (_suggestions.isNotEmpty) ...[
              const SizedBox(height: 6),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final s in _suggestions)
                      ActionChip(
                        avatar: Icon(
                          Icons.auto_awesome,
                          size: 13,
                          color: scheme.primary,
                        ),
                        label: Text(
                          '${s.type}${s.price != null && s.price! > 0 ? ' • ${fmtMoney(s.price!)}' : ''}',
                          style: const TextStyle(fontSize: 11),
                        ),
                        tooltip: s.hint,
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _applySuggestion(s),
                      ),
                    ActionChip(
                      avatar: const Icon(Icons.close, size: 13),
                      label: const Text(
                        'إخفاء',
                        style: TextStyle(fontSize: 11),
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() => _suggestions = const []),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _reference,
                    onChanged: (v) =>
                        widget.editor.updateItem(item.id, reference: v),
                    decoration: _dec(context, 'الرقم المرجعي'),
                    textInputAction: TextInputAction.next,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _quantity,
                    onChanged: (v) => widget.editor.updateItem(
                      item.id,
                      quantity: parseFlexible(v),
                      quantityEmpty: v.trim().isEmpty,
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(_numChars),
                    ],
                    decoration: _dec(context, 'العدد'),
                    textInputAction: TextInputAction.next,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _price,
                    onChanged: _onPriceChanged,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(_numChars),
                    ],
                    decoration: _dec(context, 'سعر الفردي'),
                    textInputAction: TextInputAction.next,
                  ),
                ),
              ],
            ),
            // تنبيه ذكي عند انحراف السعر عن السعر المعتاد للصنف.
            if (_priceHint != null) ...[
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFD97706).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: const Color(0xFFD97706).withValues(alpha: 0.4),
                    width: 0.8,
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.bolt, size: 15, color: Color(0xFFD97706)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _priceHint!,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFFB45309),
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: () => setState(() => _priceHint = null),
                      child: const Icon(
                        Icons.close,
                        size: 14,
                        color: Color(0xFFD97706),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            TextField(
              controller: _notes,
              onChanged: (v) => widget.editor.updateItem(item.id, notes: v),
              decoration: _dec(context, 'ملاحظات السطر'),
              textInputAction: TextInputAction.done,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                TotalPill(label: 'الإجمالي', value: fmtMoney(item.lineTotal)),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.inventory_2_outlined, size: 20),
                  tooltip: 'اختيار من الكتالوج (يجلب السعر تلقائياً)',
                  color: const Color(0xFF0F766E),
                  onPressed: _pickFromCatalog,
                ),
                IconButton(
                  icon: const Icon(Icons.inventory_rounded, size: 20),
                  tooltip: 'تسعير الدرزن (12 حبة)',
                  color: const Color(0xFF12B886),
                  onPressed: _openDozenPricing,
                ),
                IconButton(
                  icon: const Icon(Icons.qr_code_scanner_rounded, size: 20),
                  tooltip: 'مسح باركود وملء السطر',
                  color: const Color(0xFF0F766E),
                  onPressed: _scanBarcode,
                ),
                IconButton(
                  icon: Icon(
                    _isTypePinned || _isPricePinned
                        ? Icons.push_pin
                        : Icons.push_pin_outlined,
                    size: 20,
                    color: _isTypePinned || _isPricePinned
                        ? scheme.primary
                        : scheme.onSurfaceVariant,
                  ),
                  tooltip: 'تثبيت النوع أو السعر',
                  onPressed: _showPinSheet,
                ),
                IconButton(
                  icon: const Icon(Icons.content_copy, size: 20),
                  tooltip: 'تكرار السطر عدة مرات',
                  onPressed: _showDuplicateDialog,
                ),
                IconButton(
                  icon: Icon(
                    Icons.delete_outline,
                    size: 20,
                    color: scheme.error,
                  ),
                  tooltip: 'حذف السطر',
                  onPressed: () => widget.editor.removeItem(item.id),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// صورة مصغّرة لصنف في قائمة اختيار الكتالوج بمحرر الفاتورة.
class _CatalogPickThumb extends StatefulWidget {
  const _CatalogPickThumb({required this.summary, required this.size});

  final CatalogSummary summary;
  final double size;

  @override
  State<_CatalogPickThumb> createState() => _CatalogPickThumbState();
}

class _CatalogPickThumbState extends State<_CatalogPickThumb> {
  File? _file;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(_CatalogPickThumb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.summary.imagePath != widget.summary.imagePath) {
      _resolve();
    }
  }

  Future<void> _resolve() async {
    final path = widget.summary.imagePath;
    if (path.isEmpty) {
      if (mounted) setState(() => _file = null);
      return;
    }
    final f = await ProductImageService.resolveFile(path);
    if (mounted) setState(() => _file = f);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    if (_file != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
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
        borderRadius: BorderRadius.circular(8),
      ),
      child: const Icon(
        Icons.inventory_2_rounded,
        color: Color(0xFF0F766E),
        size: 20,
      ),
    );
  }
}
