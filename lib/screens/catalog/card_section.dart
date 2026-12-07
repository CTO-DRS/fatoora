part of '../catalog_screen.dart';

/// قسم «بطاقة المنتج» داخل ورقة إضافة/تعديل الصنف: اختيار القالب،
/// تحسين الصورة، وتعديل ما يظهر في البطاقة قبل حفظ الصنف — فتولد
/// البطاقة جاهزة للمشاركة لحظة الحفظ، بهوية المتجر لا هوية ثابتة.
class _CardOptionsEditor extends StatelessWidget {
  const _CardOptionsEditor({
    required this.options,
    required this.onChanged,
    required this.onPreview,
    this.previewing = false,
    this.onAiPhoto,
    this.onAiText,
    this.aiBusy = false,
    this.aiPhotoActive = false,
    this.onAiReset,
  });

  /// الذكاء الاصطناعي المجاني (null = غير متاح الآن، مثل غياب صورة).
  final ValueChanged<AiPhotoMode>? onAiPhoto;
  final VoidCallback? onAiText;
  final bool aiBusy;
  final bool aiPhotoActive;
  final VoidCallback? onAiReset;

  final ProductCardOptions options;
  final ValueChanged<ProductCardOptions> onChanged;
  final VoidCallback onPreview;
  final bool previewing;

  static const _teal = Color(0xFF0F766E);
  static const _mint = Color(0xFF12B886);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Icon(Icons.style_rounded, size: 18, color: _teal),
            SizedBox(width: 6),
            Text(
              'بطاقة المنتج',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'تتولد تلقائياً عند الحفظ وتُشارك صورة جاهزة بهوية متجرك.',
          style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
        ),
        const SizedBox(height: 10),
        // منتقي القالب.
        SizedBox(
          height: 74,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: ProductCardTemplates.all.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (ctx, i) {
              final t = ProductCardTemplates.all[i];
              final selected = t.id == options.templateId;
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => onChanged(options.copyWith(templateId: t.id)),
                child: Container(
                  width: 128,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? _mint.withValues(alpha: 0.12)
                        : Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: selected ? _mint : Colors.grey.shade300,
                      width: selected ? 2 : 1,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          if (selected)
                            const Padding(
                              padding: EdgeInsets.only(left: 4),
                              child: Icon(
                                Icons.check_circle,
                                size: 14,
                                color: _mint,
                              ),
                            ),
                          Expanded(
                            child: Text(
                              t.nameAr,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.bold,
                                color: selected
                                    ? _teal
                                    : Theme.of(context).colorScheme.onSurface,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        t.taglineAr,
                        style: TextStyle(
                          fontSize: 10,
                          color: Colors.grey.shade600,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        // تعديل القالب: ما يظهر فيه + تحسين الصورة.
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            _toggleChip(
              'السعر',
              options.showPrice,
              (v) => onChanged(options.copyWith(showPrice: v)),
            ),
            _toggleChip(
              'رقم الصنف',
              options.showCode,
              (v) => onChanged(options.copyWith(showCode: v)),
            ),
            _toggleChip(
              'التصنيف',
              options.showCategory,
              (v) => onChanged(options.copyWith(showCategory: v)),
            ),
            _toggleChip(
              'هاتف المتجر',
              options.showPhone,
              (v) => onChanged(options.copyWith(showPhone: v)),
            ),
            _toggleChip(
              'تحسين الصورة',
              options.enhanceImage,
              (v) => onChanged(options.copyWith(enhanceImage: v)),
              icon: Icons.auto_fix_high_rounded,
            ),
            _toggleChip(
              'خلفية حيّة',
              options.livingBg,
              (v) => onChanged(options.copyWith(livingBg: v)),
              icon: Icons.blur_on_rounded,
            ),
            for (final o in const ['جديد', 'خصم 20%', 'خصم 50%'])
              _toggleChip(
                o,
                options.offerText == o,
                (v) => onChanged(options.copyWith(offerText: v ? o : '')),
                icon: Icons.local_offer_rounded,
              ),
          ],
        ),
        if (ProductCardTemplates.isPoster(options.templateId)) ...[
          const SizedBox(height: 10),
          _PosterFieldsEditor(options: options, onChanged: onChanged),
        ],
        const SizedBox(height: 8),
        _aiRow(),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: previewing ? null : onPreview,
            icon: previewing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.visibility_rounded, size: 18),
            label: Text(previewing ? 'جارٍ التركيب…' : 'معاينة البطاقة'),
            style: OutlinedButton.styleFrom(foregroundColor: _teal),
          ),
        ),
      ],
    );
  }

  Widget _aiRow() {
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        ActionChip(
          key: const Key('ai_scene_chip'),
          avatar: const Icon(Icons.auto_awesome, size: 16, color: _teal),
          label: const Text(
            '✨ مشهد فاخر بالذكاء',
            style: TextStyle(fontSize: 12),
          ),
          onPressed: aiBusy || onAiPhoto == null
              ? null
              : () => onAiPhoto!(AiPhotoMode.scene),
        ),
        ActionChip(
          key: const Key('ai_studio_chip'),
          avatar: const Icon(
            Icons.photo_filter_rounded,
            size: 16,
            color: _teal,
          ),
          label: const Text(
            'تنظيف الصورة بالذكاء',
            style: TextStyle(fontSize: 12),
          ),
          onPressed: aiBusy || onAiPhoto == null
              ? null
              : () => onAiPhoto!(AiPhotoMode.studio),
        ),
        ActionChip(
          key: const Key('ai_text_chip'),
          avatar: const Icon(Icons.edit_note_rounded, size: 18, color: _teal),
          label: const Text('اقتراح النصوص', style: TextStyle(fontSize: 12)),
          onPressed: aiBusy || onAiText == null ? null : onAiText,
        ),
        if (aiPhotoActive)
          ActionChip(
            key: const Key('ai_reset_chip'),
            avatar: const Icon(Icons.undo_rounded, size: 16),
            label: const Text('الرجوع للأصلية', style: TextStyle(fontSize: 12)),
            onPressed: aiBusy ? null : onAiReset,
          ),
        if (aiBusy)
          const Padding(
            padding: EdgeInsets.all(6),
            child: SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
      ],
    );
  }

  Widget _toggleChip(
    String label,
    bool value,
    ValueChanged<bool> onTap, {
    IconData? icon,
  }) {
    return FilterChip(
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: value ? _teal : Colors.grey.shade600),
            const SizedBox(width: 3),
          ],
          Text(label, style: const TextStyle(fontSize: 12)),
        ],
      ),
      selected: value,
      onSelected: onTap,
      selectedColor: _mint.withValues(alpha: 0.15),
      checkmarkColor: _teal,
      visualDensity: VisualDensity.compact,
    );
  }
}

/// حوار معاينة البطاقة المركّبة مع مشاركة وحفظ.
class CardPreviewDialog extends StatefulWidget {
  const CardPreviewDialog({
    super.key,
    required this.bytes,
    required this.productName,
    this.saver,
  });

  final Uint8List bytes;
  final String productName;

  /// حاقن للاختبار؛ الافتراضي الحفظ الفعلي في المعرض.
  final Future<CardSaveResult> Function(Uint8List bytes)? saver;

  @override
  State<CardPreviewDialog> createState() => CardPreviewDialogStateX();
}

class CardPreviewDialogStateX extends State<CardPreviewDialog> {
  bool _saving = false;
  String? _status;
  bool _statusOk = true;

  Future<void> _share() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final path = await FileService.saveBytes(
        widget.bytes,
        'product_card_${DateTime.now().millisecondsSinceEpoch}.png',
        folder: 'Fatoora_Cards',
      );
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(path)],
          text: 'بطاقة منتج: ${widget.productName}',
          title: 'مشاركة بطاقة المنتج',
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('تعذر فتح نافذة المشاركة.')),
      );
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _status = null;
    });
    final r = await (widget.saver ?? (b) => CardSaveService.save(b))(
      widget.bytes,
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      _statusOk = r.ok;
      _status = r.inGallery
          ? 'تم الحفظ في معرض الصور (ألبوم Fatoora) ✓'
          : r.path != null
          ? 'حُفظت داخل التطبيق فقط (تعذر المعرض): ${r.path}'
          : 'تعذر حفظ البطاقة.';
    });
  }

  @override
  Widget build(BuildContext context) {
    const teal = Color(0xFF0F766E);
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'بطاقة «${widget.productName}»',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.55,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.memory(
                  widget.bytes,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('تعذر عرض البطاقة، جرّب قالباً آخر.'),
                  ),
                ),
              ),
            ),
            if (_status != null) ...[
              const SizedBox(height: 10),
              Text(
                _status!,
                key: const Key('card_save_status'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: _statusOk ? teal : Colors.red.shade700,
                ),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _share,
                    icon: const Icon(Icons.share_rounded, size: 18),
                    label: const Text('مشاركة'),
                    style: FilledButton.styleFrom(backgroundColor: teal),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('card_save_button'),
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save_alt_rounded, size: 18),
                    label: const Text('حفظ'),
                    style: OutlinedButton.styleFrom(foregroundColor: teal),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// عمليات بطاقة المنتج المشتركة داخل شاشة الكتالوج.
extension _CatalogCardOps on _CatalogScreenState {
  /// هوية المتجر للبطاقة: لوحة ألوان الشعار إن وُجد، وإلا النعناعي/التيل.
  Future<StoreCardIdentity> _storeIdentity() async {
    final settings = context.read<SettingsProvider>();
    var accent = const Color(0xFF12B886);
    var dark = const Color(0xFF0F766E);
    final logo = settings.logoBytes;
    if (logo != null) {
      try {
        final p = await BrandIdentityService.analyzeLogo(logo);
        accent = Color(p.primary);
        dark = Color(p.secondary);
      } catch (_) {
        // فشل تحليل الشعار يبقي الألوان الافتراضية — لا يفشل التركيب.
      }
    }
    return StoreCardIdentity(
      name: settings.org.name,
      phone: settings.org.phone,
      logoBytes: logo,
      accentColor: accent,
      darkColor: dark,
    );
  }

  /// يحل مسار صورة المنتج إلى bytes (null عند الغياب أو الفشل).
  Future<Uint8List?> _resolveImageBytes(String relativePath) async {
    if (relativePath.isEmpty) return null;
    try {
      final f = await ProductImageService.resolveFile(relativePath);
      if (f == null || !await f.exists()) return null;
      return await f.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  /// يركّب بطاقة من قيم حقول الورقة الحالية.
  Future<ComposedProductCard> _composeFromFields({
    required String name,
    required String code,
    required String category,
    required String priceText,
    required String imagePath,
    required ProductCardOptions options,
    Uint8List? photoOverride,
  }) async {
    final store = await _storeIdentity();
    final imgBytes = photoOverride ?? await _resolveImageBytes(imagePath);
    return ProductCardComposer.compose(
      product: ProductCardData(
        name: name.trim().isEmpty ? 'اسم الصنف' : name.trim(),
        code: code.trim(),
        category: category.trim(),
        price: parseFlexible(priceText),
        currency: context.read<SettingsProvider>().defaultCurrency,
        imageBytes: imgBytes,
      ),
      store: store,
      options: options,
    );
  }
}

/// حقول البوستر: العدد، الشعار، نص الشارة، ومميزات المنتج (سطر لكل ميزة).
class _PosterFieldsEditor extends StatefulWidget {
  const _PosterFieldsEditor({required this.options, required this.onChanged});

  final ProductCardOptions options;
  final ValueChanged<ProductCardOptions> onChanged;

  @override
  State<_PosterFieldsEditor> createState() => _PosterFieldsEditorState();
}

class _PosterFieldsEditorState extends State<_PosterFieldsEditor> {
  late final TextEditingController _qty;
  late final TextEditingController _tag;
  late final TextEditingController _badge;
  late final TextEditingController _hl;
  late final TextEditingController _ft;

  @override
  void initState() {
    super.initState();
    final o = widget.options;
    _qty = TextEditingController(text: o.quantity);
    _tag = TextEditingController(text: o.tagline);
    _badge = TextEditingController(text: o.badgeText);
    _hl = TextEditingController(text: o.highlights.join('\n'));
    _ft = TextEditingController(text: o.features.join('\n'));
  }

  @override
  void dispose() {
    _qty.dispose();
    _tag.dispose();
    _badge.dispose();
    _hl.dispose();
    _ft.dispose();
    super.dispose();
  }

  List<String> _lines(String s, int max) => s
      .split('\n')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .take(max)
      .toList();

  void _emit() => widget.onChanged(
    widget.options.copyWith(
      quantity: _qty.text.trim(),
      tagline: _tag.text.trim(),
      badgeText: _badge.text.trim(),
      highlights: _lines(_hl.text, 3),
      features: _lines(_ft.text, 4),
    ),
  );

  Widget _field(
    TextEditingController c,
    String label, {
    int lines = 1,
    String? hint,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: c,
        minLines: lines,
        maxLines: lines,
        onChanged: (_) => _emit(),
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          isDense: true,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _field(_qty, 'العدد (مثال: 12 حبة)'),
        _field(_tag, 'الشعار تحت اسم المتجر'),
        _field(_badge, 'نص الشارة'),
        _field(_hl, 'مميزات في الدوائر (سطر لكل ميزة، حتى 3)', lines: 3),
        _field(_ft, 'صف المميزات السفلي (سطر لكل ميزة، حتى 4)', lines: 4),
      ],
    );
  }
}

/// توليد تلقائي لبطاقة الصنف فور إضافة صورته (كاميرا/معرض).
extension _CatalogAutoCard on _CatalogScreenState {
  Future<void> _autoCardAfterPhoto({
    required BuildContext sheetCtx,
    required String name,
    required String code,
    required String category,
    required String priceText,
    required String imagePath,
    required ProductCardOptions options,
  }) async {
    if (imagePath.isEmpty) return;
    try {
      final card = await _composeFromFields(
        name: name,
        code: code,
        category: category,
        priceText: priceText,
        imagePath: imagePath,
        options: options,
      );
      if (!sheetCtx.mounted) return;
      await showDialog<void>(
        context: sheetCtx,
        builder: (_) => CardPreviewDialog(
          bytes: card.bytes,
          productName: name.trim().isEmpty ? 'الصنف' : name.trim(),
        ),
      );
    } catch (_) {
      // فشل التوليد التلقائي لا يمنع المتابعة؛ المعاينة اليدوية تبقى متاحة.
    }
  }
}

/// مقارنة الأصلية مع نسخة الذكاء الاصطناعي: يرجع true لاستخدام نسخة الذكاء.
class AiPhotoCompareDialog extends StatelessWidget {
  const AiPhotoCompareDialog({
    super.key,
    required this.original,
    required this.enhanced,
  });

  final Uint8List original;
  final Uint8List enhanced;

  @override
  Widget build(BuildContext context) {
    Widget pane(String label, Uint8List b) => Expanded(
      child: Column(
        children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.memory(b, fit: BoxFit.cover, height: 170),
          ),
        ],
      ),
    );
    return AlertDialog(
      title: const Text('نتيجة الذكاء الاصطناعي'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              pane('بالذكاء', enhanced),
              const SizedBox(width: 10),
              pane('الأصلية', original),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
            'الذكاء يعيد رسم المنتج: راجع الألوان والكتابة على الملصق قبل الاعتماد.',
            style: TextStyle(fontSize: 12),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const Key('ai_keep_original'),
          onPressed: () => Navigator.pop(context, false),
          child: const Text('أبقِ الأصلية'),
        ),
        FilledButton(
          key: const Key('ai_use_enhanced'),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('استخدم نسخة الذكاء'),
        ),
      ],
    );
  }
}
