/// مكوّن بطاقة المنتج القابلة للمشاركة — تركيب صورة المنتج بإطار
/// وهوية المتجر (شعار + اسم + هاتف + لون) مع الاسم والسعر، ثم تصديرها
/// كصورة PNG (Uint8List) جاهزة للمشاركة عبر واتساب أو غيره.
///
/// التصميم نقي (Canvas/UI) دون اعتماد على إنترنت. كل النصوص عربية
/// باتجاه RTL. الألوان الافتراضية: النعناعي #12B886 والتيل #0F766E
/// (لا ذهبي). إن وُجد شعار للمتجر يُستخدم هو ولونه المستخرج.
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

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
  const ComposedProductCard({required this.bytes, required this.width, required this.height});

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
    int width = defaultWidth,
    int height = defaultHeight,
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
          Rect.fromLTWH(0, 0, logoImg.width.toDouble(), logoImg.height.toDouble()),
          Rect.fromLTWH(logoX, logoY, logoSize, logoSize),
          Paint(),
        );
        logoImg.dispose();
        logoDrawn = true;
      }
    }

    // اسم المتجر والهاتف على يسار الشعار (RTL: النص يبدأ من اليمين).
    final textStartX = logoDrawn ? (width - 40 - 28 - 84 - 20) : (width - 40 - 28);
    _drawText(
      canvas,
      store.name.isEmpty ? 'متجر' : store.name,
      Offset(textStartX.toDouble(), headerTop + 24),
      maxWidth: (textStartX - 68).toDouble().clamp(120, width - 180),
      style: TextStyle(
        color: dark,
        fontSize: 34,
        fontWeight: FontWeight.w800,
        fontFamily: 'NotoSansArabic',
      ),
      align: TextAlign.right,
    );
    if (store.phone.isNotEmpty) {
      _drawText(
        canvas,
        store.phone,
        Offset(textStartX.toDouble(), headerTop + 74),
        maxWidth: (textStartX - 68).toDouble().clamp(120, width - 180),
        style: TextStyle(
          color: dark.withValues(alpha: 0.85),
          fontSize: 22,
          fontFamily: 'NotoSansArabic',
        ),
        align: TextAlign.right,
      );
    }

    // 4) صورة المنتج في المنتصف (مربع بإطار).
    const imageTop = 200.0;
    final imageSize = (width - 120).toDouble(); // هامش 60 من كل جانب
    final imageRect = Rect.fromLTWH(60, imageTop, imageSize, imageSize);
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
      final prodImg = await _decodeImage(product.imageBytes!, target: imageSize.toInt());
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
          Paint(),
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
    final nameTop = imageTop + imageSize + 32;
    // شارة التصنيف (إن وُجدت) على اليمين.
    if (product.category.isNotEmpty) {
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
        Rect.fromLTWH(
          width - 60 - catW,
          nameTop,
          catW,
          catH,
        ),
        const Radius.circular(20),
      );
      canvas.drawRRect(catRect, Paint()..color = accent);
      catPainter.paint(
        canvas,
        Offset(width - 60 - catW + (catW - catPainter.width) / 2, nameTop + (catH - catPainter.height) / 2),
      );
    }

    // اسم المنتج (يأخذ عرض كامل، RTL، قد يلتف لسطرين).
    _drawText(
      canvas,
      product.name,
      Offset(60.0, nameTop + 56),
      maxWidth: width - 120,
      style: TextStyle(
        color: const Color(0xFF1F2937),
        fontSize: 40,
        fontWeight: FontWeight.w800,
        fontFamily: 'NotoSansArabic',
        height: 1.2,
      ),
      align: TextAlign.right,
      maxLines: 2,
    );

    // رقم الصنف (إن وُجد) أسفل الاسم.
    if (product.code.isNotEmpty) {
      _drawText(
        canvas,
        'رقم الصنف: ${product.code}',
        Offset(60.0, nameTop + 56 + 110),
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
    const priceBottom = 110.0;
    final priceText = product.price != null
        ? _formatPrice(product.price!, product.currency)
        : 'السعر عند الطلب';
    final pricePainter = TextPainter(
      text: TextSpan(
        text: priceText,
        style: TextStyle(
          color: Colors.white,
          fontSize: product.price != null ? 56 : 40,
          fontWeight: FontWeight.w900,
          fontFamily: 'NotoSansArabic',
        ),
      ),
      textDirection: ui.TextDirection.rtl,
      textAlign: TextAlign.center,
    )..layout(maxWidth: width - 120);
    final pricePad = const EdgeInsets.symmetric(horizontal: 40, vertical: 18);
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

    // 7) شريط سفلي صغير: "أُنشئ بواسطة فاتورة".
    _drawText(
      canvas,
      'أُنشئ بواسطة فاتورة',
      Offset(0.0, height - 50),
      maxWidth: width.toDouble(),
      style: TextStyle(
        color: dark.withValues(alpha: 0.5),
        fontSize: 20,
        fontFamily: 'NotoSansArabic',
      ),
      align: TextAlign.center,
    );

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

  // ---------- أدوات الرسم ----------

  static void _drawText(
    Canvas canvas,
    String text,
    Offset offset, {
    required double maxWidth,
    required TextStyle style,
    TextAlign align = TextAlign.right,
    int maxLines = 1,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: ui.TextDirection.rtl,
      textAlign: align,
      maxLines: maxLines,
      ellipsis: maxLines == 1 ? '…' : null,
    )..layout(maxWidth: maxWidth);
    painter.paint(canvas, offset);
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
  static Future<ui.Image?> _decodeImage(Uint8List bytes, {required int target}) async {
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
