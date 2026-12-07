/// مكوّن بطاقة المنتج القابلة للمشاركة — تركيب صورة المنتج بإطار
/// وهوية المتجر (شعار + اسم + هاتف + لون) مع الاسم والسعر، ثم تصديرها
/// كصورة PNG (Uint8List) جاهزة للمشاركة عبر واتساب أو غيره.
///
/// التصميم نقي (Canvas/UI) دون اعتماد على إنترنت. كل النصوص عربية
/// باتجاه RTL. الألوان الافتراضية: النعناعي #12B886 والتيل #0F766E
/// (لا ذهبي). إن وُجد شعار للمتجر يُستخدم هو ولونه المستخرج.
library;

import 'card_layers.dart';
import 'brand_band.dart';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'poster_card_composer.dart';
import 'product_card_templates.dart';

/// بيانات هوية المتجر اللازمة لتركيب البطاقة.
class StoreCardIdentity {
  const StoreCardIdentity({
    this.name = '',
    this.phone = '',
    this.logoBytes,
    this.accentColor = const Color(0xFF12B886),
    this.darkColor = const Color(0xFF0F766E),
  });

  /// اسم المتجر (يظهر في ترويسة البطاقة).
  final String name;

  /// هاتف المتجر (يظهر أسفل البطاقة).
  final String phone;

  /// شعار المتجر بصيغة PNG/JPG (nullable = بلا شعار).
  final Uint8List? logoBytes;

  /// اللون الأساسي للإطار والترويسة (افتراضي: النعناعي #12B886).
  final Color accentColor;

  /// اللون الداكن للنصوص الثانوية (افتراضي: التيل #0F766E).
  final Color darkColor;
}

/// بيانات المنتج المراد عرضه في البطاقة.
class ProductCardData {
  const ProductCardData({
    required this.name,
    this.code = '',
    this.category = '',
    this.price,
    this.currency = 'ر.س',
    this.imageBytes,
  });

  /// اسم المنتج (يظهر أسفل الصورة بخط بارز).
  final String name;

  /// رقم الصنف / الكود (اختياري، يظهر بجانب الاسم).
  final String code;

  /// التصنيف (اختياري، يظهر كشارة).
  final String category;

  /// سعر المنتج (null = "السعر عند الطلب").
  final double? price;

  /// رمز العملة (ر.س، $، ...).
  final String currency;

  /// صورة المنتج (null = أيقونة احتياطية).
  final Uint8List? imageBytes;
}

/// نتيجة تركيب البطاقة.
class ComposedProductCard {
  const ComposedProductCard({
    required this.bytes,
    required this.width,
    required this.height,
  });

  /// صورة PNG الناتجة.
  final Uint8List bytes;

  final int width;
  final int height;
}

/// محرّك تركيب البطاقة (دالة ثابتة بلا حالة) — نقي وقابل للاختبار
/// في بيئة الاختبار عبر HeadlessRenderer (يتطلب Flutter binding).
class ProductCardComposer {
  ProductCardComposer._();

  /// الأبعاد الافتراضية للبطاقة (نسبة 4:5 مناسبة لواتساب وإنستغرام).
  static const int defaultWidth = 1080;
  static const int defaultHeight = 1350;

  /// يركّب البطاقة ويعيدها كـ PNG.
  ///
  /// [logoBytes] و [productImageBytes] يُفكّكان عبر [ui.instantiateImageCodec].
  /// إن فشل فك شعار أو صورة، تُستخدم بدائل بصرية ولا تفشل الدالة.
  static Future<ComposedProductCard> compose({
    required ProductCardData product,
    required StoreCardIdentity store,
    ProductCardOptions options = const ProductCardOptions(),
    int width = defaultWidth,
    int height = defaultHeight,
  }) async => BrandBand.wrap(
    offerText: options.offerText,
    accent: store.accentColor,
    await _composeUnsigned(
      product: product,
      store: store,
      options: options,
      width: width,
      height: height,
    ),
  );

  static Future<ComposedProductCard> _composeUnsigned({
    required ProductCardData product,
    required StoreCardIdentity store,
    ProductCardOptions options = const ProductCardOptions(),
    int width = defaultWidth,
    int height = defaultHeight,
  }) async {
    final template = options.template;
    if (template.id == ProductCardTemplates.royalPosterId ||
        template.id == ProductCardTemplates.marblePosterId) {
      return PosterCardComposer.compose(
        product: product,
        store: store,
        options: options,
        width: width,
        height: height,
      );
    }
    if (template.id == ProductCardTemplates.darkLuxe.id) {
      return _composeDarkLuxe(
        product: product,
        store: store,
        options: options,
        width: width,
        height: height,
      );
    }
    if (template.id == ProductCardTemplates.priceBadge.id) {
      return _composePriceBadge(
        product: product,
        store: store,
        options: options,
        width: width,
        height: height,
      );
    }
    if (template.id == ProductCardTemplates.minimal.id) {
      return _composeMinimal(
        product: product,
        store: store,
        options: options,
        width: width,
        height: height,
      );
    }
    return _composeLight(
      product: product,
      store: store,
      options: options,
      width: width,
      height: height,
    );
  }

  /// التخطيط الافتراضي (فاتح بإطار بلون المتجر) — التصميم الأصلي للبطاقة.
  static Future<ComposedProductCard> _composeLight({
    required ProductCardData product,
    required StoreCardIdentity store,
    required ProductCardOptions options,
    required int width,
    required int height,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    final accent = store.accentColor;
    final dark = store.darkColor;

    // 1) الخلفية البيضاء.
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..color = Colors.white,
    );
    if (options.livingBg) {
      CardLayers.backdrop(
        canvas,
        width.toDouble(),
        height.toDouble(),
        accent: accent,
        deep: store.darkColor,
        dark: false,
      );
    }

    // 2) إطار خارجي بلون المتجر.
    const borderWidth = 18.0;
    final frameRect = Rect.fromLTWH(
      borderWidth / 2,
      borderWidth / 2,
      width - borderWidth,
      height - borderWidth,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(frameRect, const Radius.circular(48)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = borderWidth
        ..color = accent,
    );

    // 3) ترويسة المتجر (شريط علوي): شعار + اسم + هاتف.
    const headerTop = 36.0;
    const headerHeight = 130.0;
    final headerRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(40, headerTop, width - 80, headerHeight),
      const Radius.circular(28),
    );
    canvas.drawRRect(
      headerRect,
      Paint()..color = accent.withValues(alpha: 0.10),
    );

    // الشعار (إن وُجد) على اليمين (RTL).
    var logoDrawn = false;
    if (store.logoBytes != null) {
      final logoImg = await _decodeImage(store.logoBytes!, target: 84);
      if (logoImg != null) {
        final logoSize = 84.0;
        final logoX = width - 40 - 28 - logoSize; // RTL: يمين الشريط
        final logoY = headerTop + (headerHeight - logoSize) / 2;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(logoX - 4, logoY - 4, logoSize + 8, logoSize + 8),
            const Radius.circular(20),
          ),
          Paint()..color = Colors.white,
        );
        canvas.drawImageRect(
          logoImg,
          Rect.fromLTWH(
            0,
            0,
            logoImg.width.toDouble(),
            logoImg.height.toDouble(),
          ),
          Rect.fromLTWH(logoX, logoY, logoSize, logoSize),
          Paint(),
        );
        logoImg.dispose();
        logoDrawn = true;
      }
    }

    // اسم المتجر والهاتف على يسار الشعار (RTL: النص يبدأ من اليمين).
    final textStartX = logoDrawn
        ? (width - 40 - 28 - 84 - 20)
        : (width - 40 - 28);
    _drawText(
      canvas,
      store.name.isEmpty ? 'متجر' : store.name,
      const Offset(68, headerTop + 24),
      maxWidth: (textStartX - 68).toDouble().clamp(120, width - 180),
      style: TextStyle(
        color: dark,
        fontSize: 34,
        fontWeight: FontWeight.w800,
        fontFamily: 'NotoSansArabic',
      ),
      align: TextAlign.right,
    );
    if (store.phone.isNotEmpty && options.showPhone) {
      _drawText(
        canvas,
        store.phone,
        const Offset(68, headerTop + 74),
        maxWidth: (textStartX - 68).toDouble().clamp(120, width - 180),
        style: TextStyle(
          color: dark.withValues(alpha: 0.85),
          fontSize: 22,
          fontFamily: 'NotoSansArabic',
        ),
        align: TextAlign.right,
      );
    }

    // 4) صورة المنتج في المنتصف (مربع بإطار) بمقاس يترك مجالاً للنصوص والسعر.
    const imageTop = 190.0;
    final hasInfo =
        options.tagline.trim().isNotEmpty || options.quantity.trim().isNotEmpty;
    // مع وصف/عبوة نصغّر الصورة قليلاً ليتسع النص دون تزاحم مع السعر.
    final imageSize = (width - 360 - (hasInfo ? 110 : 0)).toDouble();
    final imageRect = Rect.fromLTWH(
      (width - imageSize) / 2,
      imageTop,
      imageSize,
      imageSize,
    );
    // خلفية رمادية فاتحة للصورة (احتياطية).
    canvas.drawRRect(
      RRect.fromRectAndRadius(imageRect, const Radius.circular(28)),
      Paint()..color = accent.withValues(alpha: 0.06),
    );
    // إطار صورة رفيع.
    canvas.drawRRect(
      RRect.fromRectAndRadius(imageRect, const Radius.circular(28)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = accent.withValues(alpha: 0.25),
    );

    if (product.imageBytes != null) {
      final prodImg = await _decodeImage(
        product.imageBytes!,
        target: imageSize.toInt(),
      );
      if (prodImg != null) {
        // رسم الصورة مع اقتصاص لتناسب المربع (cover fit).
        final src = _coverSrcRect(
          prodImg.width.toDouble(),
          prodImg.height.toDouble(),
          imageSize,
          imageSize,
        );
        // اقتصاص فعلي: نرسم على طبقة مستقلة بقص دائري.
        canvas.save();
        canvas.clipRRect(
          RRect.fromRectAndRadius(imageRect, const Radius.circular(26)),
        );
        canvas.drawImageRect(
          prodImg,
          src,
          imageRect,
          _imagePaint(enhance: options.enhanceImage),
        );
        canvas.restore();
        prodImg.dispose();
      } else {
        _drawImagePlaceholder(canvas, imageRect, accent, dark);
      }
    } else {
      _drawImagePlaceholder(canvas, imageRect, accent, dark);
    }

    // 5) الاسم ورقم الصنف والتصنيف أسفل الصورة.
    final nameTop = imageTop + imageSize + 28;
    // شارة التصنيف (إن وُجدت) على اليمين.
    if (product.category.isNotEmpty && options.showCategory) {
      final catPainter = TextPainter(
        text: TextSpan(
          text: product.category,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 22,
            fontWeight: FontWeight.w700,
            fontFamily: 'NotoSansArabic',
          ),
        ),
        textDirection: ui.TextDirection.rtl,
        textAlign: TextAlign.right,
      )..layout(maxWidth: width - 120);
      final catPad = const EdgeInsets.symmetric(horizontal: 16, vertical: 6);
      final catW = catPainter.width + catPad.horizontal;
      const catH = 40.0;
      final catRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(width - 60 - catW, nameTop, catW, catH),
        const Radius.circular(20),
      );
      canvas.drawRRect(catRect, Paint()..color = accent);
      catPainter.paint(
        canvas,
        Offset(
          width - 60 - catW + (catW - catPainter.width) / 2,
          nameTop + (catH - catPainter.height) / 2,
        ),
      );
    }

    // اسم المنتج (يأخذ عرض كامل، RTL، قد يلتف لسطرين).
    final nameH = _drawText(
      canvas,
      product.name,
      Offset(60.0, nameTop + 54),
      maxWidth: width - 120,
      style: TextStyle(
        color: const Color(0xFF1F2937),
        fontSize: 52,
        fontWeight: FontWeight.w900,
        fontFamily: 'NotoSansArabic',
        height: 1.15,
      ),
      align: TextAlign.right,
      maxLines: 2,
    );

    // وصف المنتج + شارات (الوحدة/العبوة/الكود) أسفل الاسم: كل ما جمعه المساعد.
    var infoBottom = nameTop + 54 + nameH;
    if (hasInfo) {
      var y = infoBottom + 6;
      if (options.tagline.trim().isNotEmpty) {
        y += _drawText(
          canvas,
          options.tagline.trim(),
          Offset(60.0, y),
          maxWidth: width - 120,
          style: TextStyle(
            color: const Color(0xFF4B5563),
            fontSize: 26,
            fontFamily: 'NotoSansArabic',
          ),
          align: TextAlign.right,
        );
        y += 8;
      }
      final chips = <String>[
        if (options.quantity.trim().isNotEmpty) options.quantity.trim(),
        if (product.code.isNotEmpty && options.showCode)
          'رقم الصنف: ${product.code}',
      ];
      var cx = width - 60.0;
      for (final c in chips) {
        final tp = TextPainter(
          text: TextSpan(
            text: c,
            style: TextStyle(
              color: dark,
              fontSize: 24,
              fontWeight: FontWeight.w700,
              fontFamily: 'NotoSansArabic',
            ),
          ),
          textDirection: ui.TextDirection.rtl,
          maxLines: 1,
          ellipsis: '…',
        )..layout(maxWidth: width - 160);
        final w = tp.width + 32;
        if (cx - w < 60) break;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(cx - w, y, w, 40),
            const Radius.circular(20),
          ),
          Paint()..color = accent.withValues(alpha: 0.16),
        );
        tp.paint(canvas, Offset(cx - w + 16, y + (40 - tp.height) / 2));
        cx -= w + 10;
      }
      infoBottom = y + 40;
    }

    // رقم الصنف (إن وُجد) أسفل الاسم.
    if (!hasInfo && product.code.isNotEmpty && options.showCode) {
      _drawText(
        canvas,
        'رقم الصنف: ${product.code}',
        Offset(60.0, nameTop + 150),
        maxWidth: width - 120,
        style: TextStyle(
          color: dark.withValues(alpha: 0.7),
          fontSize: 24,
          fontFamily: 'NotoSansArabic',
        ),
        align: TextAlign.right,
      );
    }

    // 6) كتلة السعر في الأسفل.
    if (options.showPrice) {
      const priceBottom = 70.0;
      final priceText = product.price != null
          ? _formatPrice(product.price!, product.currency)
          : 'السعر عند الطلب';
      final pricePainter = TextPainter(
        text: TextSpan(
          text: priceText,
          style: TextStyle(
            color: Colors.white,
            fontSize: product.price != null ? (hasInfo ? 54 : 64) : 40,
            fontWeight: FontWeight.w900,
            fontFamily: 'NotoSansArabic',
          ),
        ),
        textDirection: ui.TextDirection.rtl,
        textAlign: TextAlign.center,
      )..layout(maxWidth: width - 120);
      final pricePad = EdgeInsets.symmetric(
        horizontal: 40,
        vertical: hasInfo ? 12 : 18,
      );
      final priceW = pricePainter.width + pricePad.horizontal;
      final priceH = pricePainter.height + pricePad.vertical;
      final priceRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          (width - priceW) / 2,
          height - priceBottom - priceH,
          priceW,
          priceH,
        ),
        const Radius.circular(32),
      );
      canvas.drawRRect(priceRect, Paint()..color = accent);
      pricePainter.paint(
        canvas,
        Offset(
          (width - priceW) / 2 + (priceW - pricePainter.width) / 2,
          height - priceBottom - priceH + (priceH - pricePainter.height) / 2,
        ),
      );
    }

    // 7) التوقيع والختم يُلصقان كشريط سفلي (brand_band.dart).

    return _finish(recorder, width, height);
  }

  /// داكن فاخر: خلفية داكنة، ترويسة بلون المتجر، صورة بإطار مضيء،
  /// اسم أبيض وشارة سعر بلون المتجر. مزاج الأمثلة الفاخرة لكن بهوية المتجر.
  static Future<ComposedProductCard> _composeDarkLuxe({
    required ProductCardData product,
    required StoreCardIdentity store,
    required ProductCardOptions options,
    required int width,
    required int height,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final accent = store.accentColor;
    const bg = Color(0xFF0D1117);
    const cardBg = Color(0xFF161D27);

    canvas.drawRect(
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..color = bg,
    );
    if (options.livingBg) {
      CardLayers.backdrop(
        canvas,
        width.toDouble(),
        height.toDouble(),
        accent: accent,
        deep: store.darkColor,
        dark: true,
      );
    }
    // إطار خارجي بلون المتجر.
    const borderWidth = 14.0;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          borderWidth / 2,
          borderWidth / 2,
          width - borderWidth,
          height - borderWidth,
        ),
        const Radius.circular(44),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = borderWidth
        ..color = accent,
    );

    // الترويسة: شعار + اسم المتجر (وهاتفه) على شريط داكن أفتح قليلاً.
    const headerTop = 40.0;
    const headerHeight = 132.0;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(44, headerTop, width - 88, headerHeight),
        const Radius.circular(26),
      ),
      Paint()..color = cardBg,
    );
    var logoDrawn = false;
    if (store.logoBytes != null) {
      final logoImg = await _decodeImage(store.logoBytes!, target: 84);
      if (logoImg != null) {
        const logoSize = 84.0;
        final logoX = width - 44 - 26 - logoSize;
        final logoY = headerTop + (headerHeight - logoSize) / 2;
        canvas.drawImageRect(
          logoImg,
          Rect.fromLTWH(
            0,
            0,
            logoImg.width.toDouble(),
            logoImg.height.toDouble(),
          ),
          Rect.fromLTWH(logoX, logoY, logoSize, logoSize),
          Paint(),
        );
        logoImg.dispose();
        logoDrawn = true;
      }
    }
    final textStartX = logoDrawn
        ? (width - 44 - 26 - 84 - 20)
        : (width - 44 - 26);
    _drawText(
      canvas,
      store.name.isEmpty ? 'متجر' : store.name,
      const Offset(70, headerTop + 24),
      maxWidth: (textStartX - 70).toDouble().clamp(120, width - 180),
      style: TextStyle(
        color: accent,
        fontSize: 34,
        fontWeight: FontWeight.w800,
        fontFamily: 'NotoSansArabic',
      ),
      align: TextAlign.right,
    );
    if (store.phone.isNotEmpty && options.showPhone) {
      _drawText(
        canvas,
        store.phone,
        const Offset(70, headerTop + 74),
        maxWidth: (textStartX - 70).toDouble().clamp(120, width - 180),
        style: const TextStyle(
          color: Colors.white70,
          fontSize: 22,
          fontFamily: 'NotoSansArabic',
        ),
        align: TextAlign.right,
      );
    }

    // صورة المنتج بإطار مضيء بلون المتجر (مقاس يترك مجالاً للنصوص والسعر).
    const imageTop = 196.0;
    final imageSize = (width - 340).toDouble();
    final imageRect = Rect.fromLTWH(170, imageTop, imageSize, imageSize);
    canvas.drawRRect(
      RRect.fromRectAndRadius(imageRect, const Radius.circular(30)),
      Paint()..color = cardBg,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(imageRect, const Radius.circular(30)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = accent,
    );
    await _paintProduct(
      canvas,
      product.imageBytes,
      imageRect.deflate(6),
      accent,
      Colors.white70,
      enhance: options.enhanceImage,
    );

    // شارة التصنيف.
    final nameTop = imageTop + imageSize + 24;
    if (product.category.isNotEmpty && options.showCategory) {
      _drawCenteredBadge(
        canvas,
        product.category,
        top: nameTop,
        width: width,
        fill: accent.withValues(alpha: 0.22),
        textColor: accent,
        fontSize: 22,
      );
    }

    // اسم المنتج أبيض بارز.
    _drawText(
      canvas,
      product.name,
      Offset(70.0, nameTop + 54),
      maxWidth: width - 140,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 40,
        fontWeight: FontWeight.w800,
        fontFamily: 'NotoSansArabic',
        height: 1.2,
      ),
      align: TextAlign.center,
      maxLines: 2,
    );

    // رقم الصنف.
    if (product.code.isNotEmpty && options.showCode) {
      _drawText(
        canvas,
        'رقم الصنف: ${product.code}',
        Offset(70.0, nameTop + 156),
        maxWidth: width - 140,
        style: TextStyle(
          color: accent.withValues(alpha: 0.9),
          fontSize: 24,
          fontFamily: 'NotoSansArabic',
        ),
        align: TextAlign.center,
      );
    }

    // شارة السعر السفلية.
    if (options.showPrice) {
      _drawPriceBadge(
        canvas,
        product: product,
        width: width,
        height: height,
        fill: accent,
        textColor: Colors.white,
        bottom: 84,
        fontSize: 48,
      );
    }

    return _finish(recorder, width, height);
  }

  /// شارة السعر: صورة كبيرة في الأعلى وشارة سعر ضخمة في الأسفل
  /// (نجم البطاقة هو السعر) — يناسب العروض والتسويق السريع.
  static Future<ComposedProductCard> _composePriceBadge({
    required ProductCardData product,
    required StoreCardIdentity store,
    required ProductCardOptions options,
    required int width,
    required int height,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final accent = store.accentColor;
    final dark = store.darkColor;

    canvas.drawRect(
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..color = Colors.white,
    );
    if (options.livingBg) {
      CardLayers.backdrop(
        canvas,
        width.toDouble(),
        height.toDouble(),
        accent: accent,
        deep: store.darkColor,
        dark: false,
      );
    }

    // شريط علوي رفيع بلون المتجر مع الاسم.
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width.toDouble(), 96),
      Paint()..color = accent,
    );
    _drawText(
      canvas,
      store.name.isEmpty ? 'متجر' : store.name,
      Offset(40.0, 28),
      maxWidth: width - 80,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 34,
        fontWeight: FontWeight.w800,
        fontFamily: 'NotoSansArabic',
      ),
      align: TextAlign.center,
    );

    // صورة المنتج كبيرة مع ترك مجال للاسم وشارة السعر.
    const imageTop = 120.0;
    final imageSize = (width - 280).toDouble();
    final imageRect = Rect.fromLTWH(140, imageTop, imageSize, imageSize);
    canvas.drawRRect(
      RRect.fromRectAndRadius(imageRect, const Radius.circular(28)),
      Paint()..color = accent.withValues(alpha: 0.06),
    );
    await _paintProduct(
      canvas,
      product.imageBytes,
      imageRect,
      accent,
      dark,
      enhance: options.enhanceImage,
    );

    // اسم المنتج أسفل الصورة.
    final nameTop = imageTop + imageSize + 24;
    _drawText(
      canvas,
      product.name,
      Offset(60.0, nameTop),
      maxWidth: width - 120,
      style: const TextStyle(
        color: Color(0xFF1F2937),
        fontSize: 38,
        fontWeight: FontWeight.w800,
        fontFamily: 'NotoSansArabic',
        height: 1.2,
      ),
      align: TextAlign.center,
      maxLines: 2,
    );

    // سطر الكود والتصنيف معاً (حسب التفعيل).
    final metaParts = <String>[
      if (product.category.isNotEmpty && options.showCategory) product.category,
      if (product.code.isNotEmpty && options.showCode)
        'رقم الصنف: ${product.code}',
    ];
    if (metaParts.isNotEmpty) {
      _drawText(
        canvas,
        metaParts.join('  •  '),
        Offset(60.0, nameTop + 96),
        maxWidth: width - 120,
        style: TextStyle(
          color: dark.withValues(alpha: 0.7),
          fontSize: 24,
          fontFamily: 'NotoSansArabic',
        ),
        align: TextAlign.center,
      );
    }

    // شارة السعر الضخمة.
    if (options.showPrice) {
      _drawPriceBadge(
        canvas,
        product: product,
        width: width,
        height: height,
        fill: accent,
        textColor: Colors.white,
        bottom: 80,
        fontSize: 64,
      );
    }

    if (store.phone.isNotEmpty && options.showPhone) {
      _drawText(
        canvas,
        store.phone,
        Offset(0.0, height - 58),
        maxWidth: width.toDouble(),
        style: TextStyle(
          color: dark.withValues(alpha: 0.5),
          fontSize: 22,
          fontFamily: 'NotoSansArabic',
        ),
        align: TextAlign.center,
      );
    }

    return _finish(recorder, width, height);
  }

  /// بسيط: مساحة بيضاء، اسم المتجر صغيراً أعلى اليمين، صورة، اسم،
  /// وسعر نصي بلون المتجر بلا شارة. للذوق الهادئ.
  static Future<ComposedProductCard> _composeMinimal({
    required ProductCardData product,
    required StoreCardIdentity store,
    required ProductCardOptions options,
    required int width,
    required int height,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final accent = store.accentColor;
    final dark = store.darkColor;

    canvas.drawRect(
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..color = Colors.white,
    );
    if (options.livingBg) {
      CardLayers.backdrop(
        canvas,
        width.toDouble(),
        height.toDouble(),
        accent: accent,
        deep: store.darkColor,
        dark: false,
      );
    }

    // اسم المتجر أعلى اليمين مع خط رفيع تحته بلون المتجر.
    _drawText(
      canvas,
      store.name.isEmpty ? 'متجر' : store.name,
      Offset(width - 300.0, 44),
      maxWidth: 260,
      style: TextStyle(
        color: dark,
        fontSize: 28,
        fontWeight: FontWeight.w700,
        fontFamily: 'NotoSansArabic',
      ),
      align: TextAlign.right,
    );
    canvas.drawRect(
      Rect.fromLTWH(width - 140.0, 100, 100, 4),
      Paint()..color = accent,
    );

    // صورة المنتج بلا إطار.
    const imageTop = 140.0;
    final imageSize = (width - 140).toDouble();
    final imageRect = Rect.fromLTWH(70, imageTop, imageSize, imageSize);
    await _paintProduct(
      canvas,
      product.imageBytes,
      imageRect,
      accent,
      dark,
      enhance: options.enhanceImage,
    );

    // اسم المنتج.
    final nameTop = imageTop + imageSize + 36;
    _drawText(
      canvas,
      product.name,
      Offset(70.0, nameTop),
      maxWidth: width - 140,
      style: const TextStyle(
        color: Color(0xFF1F2937),
        fontSize: 40,
        fontWeight: FontWeight.w700,
        fontFamily: 'NotoSansArabic',
        height: 1.25,
      ),
      align: TextAlign.right,
      maxLines: 2,
    );

    // سطر التصنيف والكود.
    final metaParts = <String>[
      if (product.category.isNotEmpty && options.showCategory) product.category,
      if (product.code.isNotEmpty && options.showCode)
        'رقم الصنف: ${product.code}',
    ];
    if (metaParts.isNotEmpty) {
      _drawText(
        canvas,
        metaParts.join('  •  '),
        Offset(70.0, nameTop + 116),
        maxWidth: width - 140,
        style: TextStyle(
          color: dark.withValues(alpha: 0.6),
          fontSize: 24,
          fontFamily: 'NotoSansArabic',
        ),
        align: TextAlign.right,
      );
    }

    // السعر نصاً كبيراً بلون المتجر.
    if (options.showPrice) {
      final priceText = product.price != null
          ? _formatPrice(product.price!, product.currency)
          : 'السعر عند الطلب';
      _drawText(
        canvas,
        priceText,
        Offset(70.0, height - 190),
        maxWidth: width - 140,
        style: TextStyle(
          color: accent,
          fontSize: 52,
          fontWeight: FontWeight.w900,
          fontFamily: 'NotoSansArabic',
        ),
        align: TextAlign.right,
      );
    }

    // هاتف المتجر أسفل البطاقة.
    if (store.phone.isNotEmpty && options.showPhone) {
      _drawText(
        canvas,
        store.phone,
        Offset(0.0, height - 60),
        maxWidth: width.toDouble(),
        style: TextStyle(
          color: dark.withValues(alpha: 0.45),
          fontSize: 22,
          fontFamily: 'NotoSansArabic',
        ),
        align: TextAlign.center,
      );
    }

    return _finish(recorder, width, height);
  }

  // ---------- أدوات الرسم ----------

  /// ينهي التسجيل ويصدر PNG.
  static Future<ComposedProductCard> _finish(
    ui.PictureRecorder recorder,
    int width,
    int height,
  ) async {
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();

    if (byteData == null) {
      throw StateError('تعذر تصدير صورة البطاقة');
    }
    final bytes = byteData.buffer.asUint8List(
      byteData.offsetInBytes,
      byteData.lengthInBytes,
    );
    return ComposedProductCard(bytes: bytes, width: width, height: height);
  }

  /// طلاء صورة المنتج مع خيار التحسين.
  static Paint _imagePaint({required bool enhance}) {
    if (!enhance) return Paint();
    // تباين أعلى قليلاً مع رفع سطوع بسيط (تحسين لطيف بلا تغيير الألوان).
    return Paint()
      ..colorFilter = const ColorFilter.matrix(<double>[
        1.12,
        0,
        0,
        0,
        6,
        0,
        1.12,
        0,
        0,
        6,
        0,
        0,
        1.12,
        0,
        6,
        0,
        0,
        0,
        1,
        0,
      ]);
  }

  /// يرسم صورة المنتج داخل [rect] بقص دائري، أو العنصر الاحتياطي عند غيابها.
  static Future<void> _paintProduct(
    Canvas canvas,
    Uint8List? imageBytes,
    Rect rect,
    Color accent,
    Color dark, {
    required bool enhance,
  }) async {
    if (imageBytes == null) {
      _drawImagePlaceholder(canvas, rect, accent, dark);
      return;
    }
    final img = await _decodeImage(imageBytes, target: rect.width.toInt());
    if (img == null) {
      _drawImagePlaceholder(canvas, rect, accent, dark);
      return;
    }
    final src = _coverSrcRect(
      img.width.toDouble(),
      img.height.toDouble(),
      rect.width,
      rect.height,
    );
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(rect, const Radius.circular(26)));
    canvas.drawImageRect(img, src, rect, _imagePaint(enhance: enhance));
    canvas.restore();
    img.dispose();
  }

  /// شارة نصية متوسطة العرض (تصنيف ونحوه).
  static void _drawCenteredBadge(
    Canvas canvas,
    String text, {
    required double top,
    required int width,
    required Color fill,
    required Color textColor,
    double fontSize = 22,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: textColor,
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          fontFamily: 'NotoSansArabic',
        ),
      ),
      textDirection: ui.TextDirection.rtl,
    )..layout(maxWidth: width - 120);
    const padH = 18.0, padV = 7.0;
    final w = painter.width + padH * 2;
    final h = painter.height + padV * 2;
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH((width - w) / 2, top, w, h),
      Radius.circular(h / 2),
    );
    canvas.drawRRect(rect, Paint()..color = fill);
    painter.paint(
      canvas,
      Offset((width - painter.width) / 2, top + (h - painter.height) / 2),
    );
  }

  /// شارة السعر السفلية المشتركة بين القوالب.
  static void _drawPriceBadge(
    Canvas canvas, {
    required ProductCardData product,
    required int width,
    required int height,
    required Color fill,
    required Color textColor,
    required double bottom,
    double fontSize = 56,
  }) {
    final priceText = product.price != null
        ? _formatPrice(product.price!, product.currency)
        : 'السعر عند الطلب';
    final painter = TextPainter(
      text: TextSpan(
        text: priceText,
        style: TextStyle(
          color: textColor,
          fontSize: product.price != null ? fontSize : fontSize * 0.72,
          fontWeight: FontWeight.w900,
          fontFamily: 'NotoSansArabic',
        ),
      ),
      textDirection: ui.TextDirection.rtl,
      textAlign: TextAlign.center,
    )..layout(maxWidth: width - 120);
    const padH = 40.0, padV = 18.0;
    final w = painter.width + padH * 2;
    final h = painter.height + padV * 2;
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH((width - w) / 2, height - bottom - h, w, h),
      const Radius.circular(32),
    );
    canvas.drawRRect(rect, Paint()..color = fill);
    painter.paint(
      canvas,
      Offset(
        (width - painter.width) / 2,
        height - bottom - h + (h - painter.height) / 2,
      ),
    );
  }

  static double _drawText(
    Canvas canvas,
    String text,
    Offset offset, {
    required double maxWidth,
    required TextStyle style,
    TextAlign align = TextAlign.right,
    int maxLines = 1,
    bool ltr = false,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: ltr ? ui.TextDirection.ltr : ui.TextDirection.rtl,
      textAlign: align,
      maxLines: maxLines,
      ellipsis: maxLines == 1 ? '…' : null,
    )..layout(maxWidth: maxWidth);
    painter.paint(canvas, offset);
    return painter.height;
  }

  static void _drawImagePlaceholder(
    Canvas canvas,
    Rect rect,
    Color accent,
    Color dark,
  ) {
    // أيقونة عربة تسوق مبسطة (دائرة + رمز) في المنتصف.
    final center = rect.center;
    final r = rect.shortestSide * 0.18;
    canvas.drawCircle(
      center,
      r,
      Paint()..color = accent.withValues(alpha: 0.15),
    );
    // نص "بلا صورة".
    _drawText(
      canvas,
      'بلا صورة',
      Offset(center.dx - 60, center.dy + r + 12),
      maxWidth: 120,
      style: TextStyle(
        color: dark.withValues(alpha: 0.5),
        fontSize: 28,
        fontFamily: 'NotoSansArabic',
      ),
      align: TextAlign.center,
    );
  }

  /// يفك صورة ويعيدها كـ ui.Image، يعود null عند الفشل.
  static Future<ui.Image?> _decodeImage(
    Uint8List bytes, {
    required int target,
  }) async {
    try {
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: target,
        targetHeight: target,
        allowUpscaling: false,
      );
      final frame = await codec.getNextFrame();
      codec.dispose();
      return frame.image;
    } catch (_) {
      return null;
    }
  }

  /// يحسب مستطيل المصدر لتغطية (cover fit) وجهة مربعة.
  static Rect _coverSrcRect(
    double srcW,
    double srcH,
    double dstW,
    double dstH,
  ) {
    final srcRatio = srcW / srcH;
    final dstRatio = dstW / dstH;
    if (srcRatio > dstRatio) {
      // المصدر أعرض: نقص من العرض.
      final newW = srcH * dstRatio;
      final offsetX = (srcW - newW) / 2;
      return Rect.fromLTWH(offsetX, 0, newW, srcH);
    } else {
      final newH = srcW / dstRatio;
      final offsetY = (srcH - newH) / 2;
      return Rect.fromLTWH(0, offsetY, srcW, newH);
    }
  }

  /// تنسيق السعر مع العملة (مثال: "1,500.00 ر.س").
  static String _formatPrice(double price, String currency) {
    final formatted = price.toStringAsFixed(2);
    // إضافة فاصلة الآلاف يدوياً (بلا اعتماد على intl هنا).
    final parts = formatted.split('.');
    final intPart = parts[0].replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]},',
    );
    final decPart = parts.length > 1 ? parts[1] : '00';
    return '$intPart.$decPart $currency';
  }
}
