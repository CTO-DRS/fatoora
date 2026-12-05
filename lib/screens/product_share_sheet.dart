/// ورقة مشاركة بطاقة المنتج — تركّب صورة المنتج بهوية المتجر وتعرضها
/// مع أزرار: إرسال واتساب، مشاركة عامة، حفظ في ملف.
///
/// تعتمد على:
/// - ProductCardComposer لتركيب الصورة.
/// - ProductImageService لحل مسار صورة المنتج إلى File ثم bytes.
/// - SettingsProvider لجلب اسم المتجر وهاتفه وشعاره.
/// - share_plus للمشاركة عبر واتساب أو تطبيقات أخرى.
/// - FileService لحفظ الصورة في مجلد التطبيق.
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../commerce/product_card_composer.dart';
import '../intelligence/registry_engine.dart';
import '../services/brand_identity_service.dart';
import '../services/card_prefs_service.dart';
import '../services/file_service.dart';
import '../services/product_image_service.dart';
import '../services/settings_provider.dart';
import '../utils/formatters.dart';

/// يفتح ورقة مشاركة بطاقة المنتج لصنف كتالوج محدد.
///
/// [summary] الصنف المراد مشاركته. يجب أن يحوي اسم المنتج وسعره.
/// الورقة تركّب البطاقة تلقائياً عند الفتح، ثم تعرضها مع أزرار المشاركة.
Future<void> showProductShareSheet(
  BuildContext context,
  CatalogSummary summary,
) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (sheetCtx) => _ProductShareSheet(summary: summary),
  );
}

class _ProductShareSheet extends StatefulWidget {
  const _ProductShareSheet({required this.summary});

  final CatalogSummary summary;

  @override
  State<_ProductShareSheet> createState() => _ProductShareSheetState();
}

class _ProductShareSheetState extends State<_ProductShareSheet> {
  Uint8List? _cardBytes;
  String? _error;
  bool _composing = true;

  @override
  void initState() {
    super.initState();
    _compose();
  }

  Future<void> _compose() async {
    try {
      final settings = context.read<SettingsProvider>();
      // حل صورة المنتج إلى bytes (إن وُجدت).
      Uint8List? productImage;
      final imagePath = widget.summary.imagePath;
      if (imagePath.isNotEmpty) {
        final file = await ProductImageService.resolveFile(imagePath);
        if (file != null && await file.exists()) {
          productImage = await file.readAsBytes();
        }
      }

      // هوية المتجر من الإعدادات: لوحة الشعار إن وُجدت وإلا النعناعي/التيل.
      var accent = const Color(0xFF12B886);
      var dark = const Color(0xFF0F766E);
      if (settings.logoBytes != null) {
        try {
          final palette = await BrandIdentityService.analyzeLogo(
            settings.logoBytes!,
          );
          accent = Color(palette.primary);
          dark = Color(palette.secondary);
        } catch (_) {
          // فشل تحليل الشعار يبقي الألوان الافتراضية.
        }
      }
      final store = StoreCardIdentity(
        name: settings.org.name,
        phone: settings.org.phone,
        logoBytes: settings.logoBytes,
        accentColor: accent,
        darkColor: dark,
      );

      // قالب البطاقة وتعديلاتها المحفوظة لهذا الصنف.
      final itemKey =
          widget.summary.record?.key ??
          't:${widget.summary.name.toLowerCase()}';
      final options = await CardPrefsService.forItem(itemKey);

      final price =
          widget.summary.lastPrice ?? widget.summary.record?.defaultPrice;
      final product = ProductCardData(
        name: widget.summary.name,
        code: widget.summary.code,
        category: widget.summary.category,
        price: price,
        currency: settings.defaultCurrency,
        imageBytes: productImage,
      );

      final composed = await ProductCardComposer.compose(
        product: product,
        store: store,
        options: options,
      );
      if (mounted) {
        setState(() {
          _cardBytes = composed.bytes;
          _composing = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'تعذر تركيب البطاقة: $e';
          _composing = false;
        });
      }
    }
  }

  Future<void> _shareToWhatsApp() async {
    final bytes = _cardBytes;
    if (bytes == null) return;
    try {
      // حفظ الصورة في مجلد التطبيق مؤقتاً ثم مشاركتها كملف.
      final path = await FileService.saveBytes(
        bytes,
        'product_card_${DateTime.now().millisecondsSinceEpoch}.png',
        folder: 'Fatoora_Cards',
      );
      // share_plus: مشاركة ملف + نص. واتساب يلتقط الملف تلقائياً.
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(path)],
          text: 'بطاقة منتج: ${widget.summary.name}',
          title: 'مشاركة بطاقة المنتج',
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر فتح نافذة المشاركة.')),
        );
      }
    }
  }

  Future<void> _saveToFiles() async {
    final bytes = _cardBytes;
    if (bytes == null) return;
    try {
      final path = await FileService.saveBytes(
        bytes,
        'product_card_${DateTime.now().millisecondsSinceEpoch}.png',
        folder: 'Fatoora_Cards',
      );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('حُفظت البطاقة: $path')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('تعذر حفظ البطاقة.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final price =
        widget.summary.lastPrice ?? widget.summary.record?.defaultPrice;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.share_rounded, color: Color(0xFF0F766E)),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'مشاركة بطاقة المنتج',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const Divider(),
            const SizedBox(height: 8),
            if (_composing)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  _error!,
                  style: TextStyle(color: scheme.error),
                  textAlign: TextAlign.center,
                ),
              )
            else if (_cardBytes != null)
              // معاينة البطاقة المركّبة.
              Container(
                constraints: const BoxConstraints(maxHeight: 360),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: scheme.outlineVariant),
                ),
                clipBehavior: Clip.antiAlias,
                child: Image.memory(
                  _cardBytes!,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                ),
              ),
            const SizedBox(height: 14),
            // ملخص نصي للمنتج.
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0x140F766E),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.summary.name,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (widget.summary.code.isNotEmpty)
                          Text(
                            'رقم الصنف: ${widget.summary.code}',
                            style: TextStyle(
                              fontSize: 11,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (price != null)
                    Text(
                      fmtMoney(price),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0F766E),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            // أزرار الإجراءات.
            if (_cardBytes != null) ...[
              FilledButton.icon(
                onPressed: _shareToWhatsApp,
                icon: const Icon(Icons.chat_rounded),
                label: const Text('إرسال عبر واتساب'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF12B886),
                  minimumSize: const Size.fromHeight(48),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _shareToWhatsApp,
                      icon: const Icon(Icons.ios_share_rounded, size: 18),
                      label: const Text('مشاركة'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF0F766E),
                        side: const BorderSide(color: Color(0xFF0F766E)),
                        minimumSize: const Size.fromHeight(44),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _saveToFiles,
                      icon: const Icon(Icons.save_alt_rounded, size: 18),
                      label: const Text('حفظ'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF0F766E),
                        side: const BorderSide(color: Color(0xFF0F766E)),
                        minimumSize: const Size.fromHeight(44),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
