part of '../catalog_screen.dart';

/// أوراق وحوارات الكتالوج: ورقة إضافة/تعديل صنف بمعاينة صورة
/// المنتج، وحوار تأكيد الحذف — منقولة حرفياً من الملف الأصلي.

extension _CatalogDialogs on _CatalogScreenState {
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
    // تفضيلات بطاقة المنتج: المحفوظة للصنف القائم أو الافتراضية للجديد.
    final itemKey =
        existing?.record?.key ??
        (existing == null ? '' : 't:${existing.name.toLowerCase()}');
    var cardOptions = itemKey.isEmpty
        ? ProductCardOptions(templateId: await CardPrefsService.lastTemplate())
        : await CardPrefsService.forItem(itemKey);
    var previewingCard = false;
    // نسخة الذكاء الاصطناعي للصورة (للبطاقة فقط، لا تستبدل صورة الصنف المحفوظة).
    Uint8List? aiPhoto;
    var aiBusy = false;
    final ai = AiStudioService();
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
                                imagePath !=
                                    (existing?.record?.imagePath ?? '')) {
                              await ProductImageService.deleteIfPossible(
                                imagePath,
                              );
                            }
                            imagePath = p;
                            aiPhoto = null;
                            setSheetState(() {});
                            if (isNew) {
                              await _autoCardAfterPhoto(
                                sheetCtx: sheetCtx,
                                name: nameCtrl.text,
                                code: codeCtrl.text,
                                category: categoryCtrl.text,
                                priceText: priceCtrl.text,
                                imagePath: imagePath,
                                options: cardOptions,
                              );
                            }
                          }
                        },
                        onPickCamera: () async {
                          final p = await ProductImageService.pickFromCamera();
                          if (p != null) {
                            if (imagePath.isNotEmpty &&
                                imagePath !=
                                    (existing?.record?.imagePath ?? '')) {
                              await ProductImageService.deleteIfPossible(
                                imagePath,
                              );
                            }
                            imagePath = p;
                            aiPhoto = null;
                            setSheetState(() {});
                            if (isNew) {
                              await _autoCardAfterPhoto(
                                sheetCtx: sheetCtx,
                                name: nameCtrl.text,
                                code: codeCtrl.text,
                                category: categoryCtrl.text,
                                priceText: priceCtrl.text,
                                imagePath: imagePath,
                                options: cardOptions,
                              );
                            }
                          }
                        },
                        onRemove: () async {
                          if (imagePath.isNotEmpty &&
                              imagePath !=
                                  (existing?.record?.imagePath ?? '')) {
                            await ProductImageService.deleteIfPossible(
                              imagePath,
                            );
                          }
                          imagePath = '';
                          setSheetState(() {});
                        },
                        onSuggest: () async {
                          if (imagePath.isEmpty) return;
                          final file = await ProductImageService.resolveFile(
                            imagePath,
                          );
                          if (file == null) return;
                          final messenger = ScaffoldMessenger.of(sheetCtx);
                          // أولاً: نموذج الرؤية السحابي المجاني؛ عند الفشل يعمل
                          // المصنِّف المحلي كما كان.
                          try {
                            final g = await ai.describePhoto(
                              await file.readAsBytes(),
                            );
                            if (!sheetCtx.mounted) return;
                            if (g.ok) {
                              final v = g.value!;
                              void apply() => setSheetState(() {
                                nameCtrl.text = v.name;
                                if (v.category.isNotEmpty) {
                                  categoryCtrl.text = v.category;
                                }
                                if (v.description.isNotEmpty &&
                                    cardOptions.tagline.trim().isEmpty) {
                                  cardOptions = cardOptions.copyWith(
                                    tagline: v.description,
                                  );
                                }
                              });
                              if (nameCtrl.text.trim().isEmpty) {
                                apply();
                                messenger.showSnackBar(
                                  SnackBar(
                                    content: Text('اقترح الذكاء: ${v.name}'),
                                  ),
                                );
                              } else {
                                messenger.showSnackBar(
                                  SnackBar(
                                    content: Text('اقتراح الذكاء: ${v.name}'),
                                    action: SnackBarAction(
                                      label: 'استبدل',
                                      onPressed: apply,
                                    ),
                                  ),
                                );
                              }
                              return;
                            }
                            messenger.showSnackBar(
                              SnackBar(content: Text(g.messageAr)),
                            );
                          } catch (_) {}
                          try {
                            final result = await ProductClassifierService
                                .instance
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
                              final dozenPrice = parseFlexible(
                                dozenPriceCtrl.text,
                              );
                              final suggested =
                                  piecePrice != null && piecePrice > 0
                                  ? DozenPricingEngine.suggestDozenPrice(
                                      piecePrice,
                                    )
                                  : null;
                              final savings =
                                  (piecePrice != null &&
                                      piecePrice > 0 &&
                                      dozenPrice != null &&
                                      dozenPrice > 0)
                                  ? DozenPricingEngine.savingsPercent(
                                      piecePrice,
                                      dozenPrice,
                                    )
                                  : null;
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (suggested != null)
                                    InkWell(
                                      onTap: () {
                                        dozenPriceCtrl.text = plainNum(
                                          suggested,
                                        );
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
                    // قسم بطاقة المنتج: قالب + تعديل + معاينة قبل الحفظ.
                    _CardOptionsEditor(
                      options: cardOptions,
                      previewing: previewingCard,
                      aiBusy: aiBusy,
                      aiPhotoActive: aiPhoto != null,
                      onAiReset: () => setSheetState(() => aiPhoto = null),
                      onAiPhoto: imagePath.isEmpty
                          ? null
                          : (mode) async {
                              setSheetState(() => aiBusy = true);
                              final messenger = ScaffoldMessenger.of(sheetCtx);
                              final original = await _resolveImageBytes(
                                imagePath,
                              );
                              if (original == null) {
                                if (sheetCtx.mounted) {
                                  setSheetState(() => aiBusy = false);
                                }
                                return;
                              }
                              final res = await ai.enhancePhoto(original, mode);
                              if (!sheetCtx.mounted) return;
                              setSheetState(() => aiBusy = false);
                              if (!res.ok) {
                                messenger.showSnackBar(
                                  SnackBar(content: Text(res.messageAr)),
                                );
                                return;
                              }
                              final use = await showDialog<bool>(
                                context: sheetCtx,
                                builder: (_) => AiPhotoCompareDialog(
                                  original: original,
                                  enhanced: res.value!,
                                ),
                              );
                              if (use == true && sheetCtx.mounted) {
                                setSheetState(() => aiPhoto = res.value);
                              }
                            },
                      onAiText: () async {
                        if (nameCtrl.text.trim().isEmpty) {
                          ScaffoldMessenger.of(sheetCtx).showSnackBar(
                            const SnackBar(
                              content: Text('اكتب اسم الصنف أولاً'),
                            ),
                          );
                          return;
                        }
                        setSheetState(() => aiBusy = true);
                        final messenger = ScaffoldMessenger.of(sheetCtx);
                        final res = await ai.suggestText(
                          name: nameCtrl.text,
                          category: categoryCtrl.text,
                        );
                        if (!sheetCtx.mounted) return;
                        setSheetState(() {
                          aiBusy = false;
                          if (res.ok) {
                            final s = res.value!;
                            cardOptions = cardOptions.copyWith(
                              tagline: s.tagline.isEmpty ? null : s.tagline,
                              highlights: s.highlights.isEmpty
                                  ? null
                                  : s.highlights,
                              features: s.features.isEmpty ? null : s.features,
                              templateId:
                                  ProductCardTemplates.isPoster(
                                    cardOptions.templateId,
                                  )
                                  ? null
                                  : ProductCardTemplates.royalPosterId,
                            );
                          }
                        });
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(
                              res.ok
                                  ? 'تمت تعبئة الاقتراحات — عدّلها كما تشاء'
                                  : res.messageAr,
                            ),
                          ),
                        );
                      },
                      onChanged: (o) => setSheetState(() => cardOptions = o),
                      onPreview: () async {
                        setSheetState(() => previewingCard = true);
                        final messenger = ScaffoldMessenger.of(sheetCtx);
                        try {
                          final card = await _composeFromFields(
                            name: nameCtrl.text,
                            code: codeCtrl.text,
                            category: categoryCtrl.text,
                            priceText: priceCtrl.text,
                            imagePath: imagePath,
                            options: cardOptions,
                            photoOverride: aiPhoto,
                          );
                          if (sheetCtx.mounted) {
                            await showDialog<void>(
                              context: sheetCtx,
                              builder: (_) => CardPreviewDialog(
                                bytes: card.bytes,
                                productName: nameCtrl.text.trim(),
                              ),
                            );
                          }
                        } catch (e) {
                          messenger.showSnackBar(
                            SnackBar(content: Text('تعذر تركيب البطاقة: $e')),
                          );
                        }
                        if (sheetCtx.mounted) {
                          setSheetState(() => previewingCard = false);
                        }
                      },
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
                              existing?.record?.key ??
                              't:${name.toLowerCase()}';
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
                          if (ok) {
                            await CardPrefsService.saveForItem(
                              key,
                              cardOptions,
                            );
                          }
                          if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                          _toast(ok ? 'تم حفظ الصنف' : 'تعذر الحفظ');
                          // البطاقة تتولد تلقائياً بعد الحفظ وتُفتح للمشاركة.
                          if (ok && mounted) {
                            try {
                              final card = await _composeFromFields(
                                name: name,
                                code: codeCtrl.text,
                                category: categoryCtrl.text,
                                priceText: priceCtrl.text,
                                imagePath: imagePath,
                                options: cardOptions,
                                photoOverride: aiPhoto,
                              );
                              if (mounted) {
                                await showDialog<void>(
                                  context: context,
                                  builder: (_) => CardPreviewDialog(
                                    bytes: card.bytes,
                                    productName: name,
                                  ),
                                );
                              }
                            } catch (_) {
                              // فشل توليد البطاقة لا يلغي حفظ الصنف.
                            }
                          }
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
                    errorBuilder: (context, error, stack) => _placeholder(),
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
        if (widget.relativePath.isNotEmpty && widget.onSuggest != null) ...[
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
