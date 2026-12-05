part of '../catalog_screen.dart';

/// بطاقات الكتالوج: بطاقة الصنف بإحصاءاتها وأزرارها، والصورة
/// المصغّرة للصنف، وشريط رقاقات التصنيفات للتصفية — منقولة
/// حرفياً من الملف الأصلي.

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
