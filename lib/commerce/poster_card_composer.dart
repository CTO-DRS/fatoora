/// بطاقات المنتج بأسلوب البوستر التسويقي الفاخر (قالب ملكي داكن بمنصة
/// وإضاءة، وقالب رخامي فاتح بإطارات)، مرسومة بالكامل بالكود (Canvas) دون
/// أصول صور، فتبقى الحزمة صغيرة والعمل دون إنترنت. الألوان تتبع هوية
/// المتجر: لا ذهبي افتراضي، والذهبي يظهر فقط حين تكون هوية المتجر ذهبية.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'product_card_composer.dart';
import 'product_card_templates.dart';

class PosterCardComposer {
  PosterCardComposer._();

  static const _font = 'NotoSansArabic';

  static Future<ComposedProductCard> compose({
    required ProductCardData product,
    required StoreCardIdentity store,
    required ProductCardOptions options,
    required int width,
    required int height,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final ctx = _Ctx(
      canvas: canvas,
      w: width.toDouble(),
      h: height.toDouble(),
      product: product,
      store: store,
      options: options,
    );
    final photo = product.imageBytes == null
        ? null
        : await _decode(product.imageBytes!, 1400);
    if (options.templateId == ProductCardTemplates.marblePosterId) {
      _marble(ctx, photo);
    } else {
      _royal(ctx, photo);
    }
    final picture = recorder.endRecording();
    final img = await picture.toImage(width, height);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    picture.dispose();
    // لا نُتلف صورة المنتج قبل اكتمال الرسم: التفكيك المبكر يترك نسيجاً
    // محرَّراً فتظهر البطاقة فارغة ثم ضوضاء على أجهزة Android.
    photo?.dispose();
    return ComposedProductCard(
      bytes: data!.buffer.asUint8List(),
      width: width,
      height: height,
    );
  }

  // ───────────────────────── القالب الملكي الداكن ─────────────────────────

  static void _royal(_Ctx x, ui.Image? photo) {
    final c = x.canvas;
    final w = x.w, h = x.h;
    final pal = _Palette(x.store);

    // خلفية متدرجة داكنة بلون المتجر + توهج مركزي.
    final bgTop = _mix(pal.dark, Colors.black, 0.70);
    final bgBot = _mix(pal.dark, Colors.black, 0.88);
    c.drawRect(
      Rect.fromLTWH(0, 0, w, h),
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, Offset(0, h), [
          bgTop,
          bgBot,
        ]),
    );
    c.drawRect(
      Rect.fromLTWH(0, 0, w, h),
      Paint()
        ..shader = ui.Gradient.radial(Offset(w * 0.5, h * 0.52), w * 0.75, [
          _mix(pal.dark, Colors.white, 0.10),
          Colors.transparent,
        ]),
    );

    // زخرفة إسلامية في الزوايا + بوكيه ذهبي على اليسار.
    _geoCorner(
      c,
      const Offset(0, 0),
      330,
      pal.mid.withValues(alpha: 0.20),
      flipX: false,
      flipY: false,
    );
    _geoCorner(
      c,
      Offset(0, h),
      330,
      pal.mid.withValues(alpha: 0.12),
      flipX: false,
      flipY: true,
    );
    final rnd = math.Random(11);
    for (var i = 0; i < 46; i++) {
      final cx = rnd.nextDouble() * w * 0.26;
      final cy = h * 0.20 + rnd.nextDouble() * h * 0.46;
      final r = 5 + rnd.nextDouble() * 30;
      _softOval(
        c,
        Rect.fromCenter(
          center: Offset(cx, cy),
          width: r * 2.8,
          height: r * 2.8,
        ),
        i.isEven ? pal.light : pal.mid,
        0.10 + rnd.nextDouble() * 0.28,
      );
    }
    // خطوط ذهبية منحنية في الأعلى والأسفل.
    _swoosh(
      c,
      Offset(w * 0.55, 0),
      Offset(w, 205),
      Offset(w * 0.9, 20),
      14,
      pal,
    );
    _swoosh(
      c,
      Offset(w * 0.40, h),
      Offset(w, h - 150),
      Offset(w * 0.85, h - 20),
      16,
      pal,
    );

    // أشعة الإضاءة من الأعلى نحو المنصة.
    for (final dx in [-170.0, 0.0, 170.0]) {
      final p = Path()
        ..moveTo(w * 0.5 + dx * 0.12 - 18, 300)
        ..lineTo(w * 0.5 + dx * 0.12 + 18, 300)
        ..lineTo(w * 0.5 + dx * 1.5 + 90, 880)
        ..lineTo(w * 0.5 + dx * 1.5 - 90, 880)
        ..close();
      c.drawPath(
        p,
        Paint()
          ..shader =
              ui.Gradient.linear(const Offset(0, 300), const Offset(0, 880), [
                Colors.white.withValues(alpha: 0.30),
                Colors.white.withValues(alpha: 0.0),
              ]),
      );
      c.drawOval(
        Rect.fromCenter(
          center: Offset(w * 0.5 + dx * 0.12, 300),
          width: 52,
          height: 14,
        ),
        Paint()..color = Colors.white.withValues(alpha: 0.9),
      );
    }

    // الترويسة: شعار/تاج + اسم المتجر + الشعار اللفظي.
    _crown(c, Offset(w * 0.5, 62), 150, pal);
    _fit(
      c,
      x.store.name.isEmpty ? 'متجر' : x.store.name,
      Rect.fromLTWH(170, 108, w - 400, 88),
      size: 72,
      shader: pal.metal(Rect.fromLTWH(0, 108, w, 88)),
    );
    final tagline = x.options.tagline.isNotEmpty
        ? x.options.tagline
        : (x.product.category.isNotEmpty ? x.product.category : '');
    if (tagline.isNotEmpty) {
      _fit(
        c,
        tagline,
        Rect.fromLTWH(200, 200, w - 440, 54),
        size: 40,
        weight: FontWeight.w600,
        color: Colors.white,
      );
    }
    if (x.options.badgeText.isNotEmpty) {
      _award(c, Offset(w - 120, 130), 92, x.options.badgeText, pal);
    }

    // شارات المزايا الدائرية على اليسار.
    final hl = x.options.highlightsOrDefault;
    for (var i = 0; i < math.min(3, hl.length); i++) {
      _circleBadge(c, Offset(112, 420 + i * 196.0), 84, hl[i], pal);
    }

    // نافذة المنتج على المنصة.
    final win = _winRect(photo, 232, 520, 820, 380, 520);
    for (var i = 5; i >= 1; i--) {
      c.drawRRect(
        RRect.fromRectAndRadius(
          win.inflate(i * 6.0),
          Radius.circular(34 + i * 6.0),
        ),
        Paint()..color = pal.mid.withValues(alpha: 0.11),
      );
    }
    _photoWindow(c, photo, win, 34, x.options.enhanceImage, pal, true);

    // المنصة تحت النافذة.
    _podium(c, Offset(w * 0.5 - 14, 836), 330, pal);
    _sparkle(c, Offset(win.left - 6, win.top + 10), 20, Colors.white);
    _sparkle(c, Offset(win.right + 4, win.top + 150), 14, pal.light);
    _sparkle(c, Offset(win.right - 30, win.bottom + 28), 18, Colors.white);
    _sparkle(c, Offset(w * 0.5 - 330, 770), 12, pal.light);
    // خطان ذهبيان حول الشعار اللفظي.
    final lineP = Paint()
      ..strokeWidth = 3
      ..shader = pal.metal(Rect.fromLTWH(0, 220, w, 4));
    c.drawLine(const Offset(70, 228), Offset(w * 0.5 - 190, 228), lineP);
    c.drawLine(Offset(w * 0.5 + 190, 228), Offset(w - 250, 228), lineP);

    // شارات السعر والعدد والرقم على اليمين.
    var py = 510.0;
    if (x.options.showPrice) {
      _pill(
        c,
        Rect.fromLTWH(w - 290, py, 262, 86),
        'السعر: ${x.priceText}',
        pal,
      );
      py += 106;
    }
    if (x.options.quantity.isNotEmpty) {
      _pill(
        c,
        Rect.fromLTWH(w - 290, py, 262, 86),
        'العدد: ${x.options.quantity}',
        pal,
      );
      py += 106;
    }
    if (x.options.showCode && x.product.code.isNotEmpty) {
      _pill(
        c,
        Rect.fromLTWH(w - 290, py, 262, 86),
        'رقم الصنف: ${x.product.code}',
        pal,
        textScale: 0.82,
      );
    }

    // شريط الاسم.
    _ribbon(c, Rect.fromLTWH(70, 905, w - 140, 100), x.product.name, pal);

    // صف المزايا السفلي.
    _featureRow(c, x, pal, 1040, h - 20, dark: true);
    _footer(c, x, Colors.white.withValues(alpha: 0.55));
  }

  // ───────────────────────── القالب الرخامي الفاتح ─────────────────────────

  static void _marble(_Ctx x, ui.Image? photo) {
    final c = x.canvas;
    final w = x.w, h = x.h;
    final pal = _Palette(x.store);

    c.drawRect(
      Rect.fromLTWH(0, 0, w, h),
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, Offset(0, h), [
          _mix(Colors.white, pal.accent, 0.04),
          _mix(Colors.white, pal.accent, 0.14),
        ]),
    );
    // أرضية رخام بعروق خفيفة.
    final floorTop = h * 0.60;
    c.drawRect(
      Rect.fromLTWH(0, floorTop, w, h - floorTop),
      Paint()
        ..shader = ui.Gradient.linear(Offset(0, floorTop), Offset(0, h), [
          Colors.white.withValues(alpha: 0.9),
          _mix(Colors.white, pal.accent, 0.22).withValues(alpha: 0.9),
        ]),
    );
    final rnd = math.Random(5);
    for (var i = 0; i < 9; i++) {
      final p = Path()..moveTo(rnd.nextDouble() * w, floorTop);
      var px = 0.0, py = floorTop;
      for (var k = 0; k < 4; k++) {
        px = rnd.nextDouble() * w;
        py = floorTop + (k + 1) * (h - floorTop) / 4;
        p.quadraticBezierTo(rnd.nextDouble() * w, py - 40, px, py);
      }
      c.drawPath(
        p,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = pal.mid.withValues(alpha: 0.16),
      );
    }
    // عمود جانبي زخرفي.
    c.drawRect(
      Rect.fromLTWH(w - 62, 0, 18, floorTop + 40),
      Paint()..shader = pal.metal(Rect.fromLTWH(w - 62, 0, 18, floorTop + 40)),
    );
    c.drawRect(
      Rect.fromLTWH(w - 30, 0, 8, floorTop + 40),
      Paint()..color = pal.light.withValues(alpha: 0.7),
    );

    // لوحة اسم المتجر.
    final plaque = Rect.fromLTWH(w * 0.5 - 300, 80, 600, 150);
    _crown(c, Offset(w * 0.5, 54), 130, pal);
    c.drawRRect(
      RRect.fromRectAndRadius(plaque, const Radius.circular(50)),
      Paint()..color = Colors.white.withValues(alpha: 0.85),
    );
    c.drawRRect(
      RRect.fromRectAndRadius(plaque, const Radius.circular(50)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..shader = pal.metal(plaque),
    );
    _fit(
      c,
      x.store.name.isEmpty ? 'متجر' : x.store.name,
      plaque.deflate(26),
      size: 74,
      shader: pal.metal(plaque),
    );
    if (x.options.tagline.isNotEmpty) {
      _fit(
        c,
        x.options.tagline,
        Rect.fromLTWH(w * 0.5 - 260, 236, 520, 46),
        size: 32,
        weight: FontWeight.w600,
        color: pal.deep,
      );
    }

    // بطاقة السعر السداسية المعلقة.
    if (x.options.showPrice) {
      final hc = Offset(150, 330);
      c.drawLine(
        const Offset(150, 0),
        Offset(150, hc.dy - 118),
        Paint()
          ..strokeWidth = 4
          ..color = pal.mid,
      );
      final hex = Path();
      for (var i = 0; i < 6; i++) {
        final a = math.pi / 3 * i - math.pi / 2;
        final pt = Offset(hc.dx + 118 * math.cos(a), hc.dy + 118 * math.sin(a));
        i == 0 ? hex.moveTo(pt.dx, pt.dy) : hex.lineTo(pt.dx, pt.dy);
      }
      hex.close();
      _dropShadow(c, hex);
      c.drawPath(
        hex,
        Paint()..shader = pal.metal(Rect.fromCircle(center: hc, radius: 118)),
      );
      c.drawPath(
        hex,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..color = Colors.white.withValues(alpha: 0.7),
      );
      _fit(
        c,
        'السعر',
        Rect.fromLTWH(hc.dx - 80, hc.dy - 80, 160, 40),
        size: 30,
        color: pal.onMetal,
      );
      _fit(
        c,
        x.priceNumber,
        Rect.fromLTWH(hc.dx - 90, hc.dy - 36, 180, 80),
        size: 64,
        weight: FontWeight.w900,
        color: pal.onMetal,
      );
      _fit(
        c,
        x.product.currency,
        Rect.fromLTWH(hc.dx - 80, hc.dy + 44, 160, 40),
        size: 30,
        color: pal.onMetal,
      );
    }

    // شارة العدد.
    if (x.options.quantity.isNotEmpty) {
      _pill(
        c,
        Rect.fromLTWH(w - 330, 262, 262, 76),
        'العدد: ${x.options.quantity}',
        pal,
        light: true,
      );
    }

    // نافذة المنتج وظل الأرضية.
    final win = _winRect(photo, 210, 620, 900, 400, 540);
    _softOval(
      c,
      Rect.fromCenter(
        center: Offset(w * 0.5 - 30, 905),
        width: 700,
        height: 80,
      ),
      Colors.black,
      0.28,
    );
    _geoCorner(
      c,
      Offset(w, h),
      300,
      pal.mid.withValues(alpha: 0.16),
      flipX: true,
      flipY: true,
    );
    _photoWindow(c, photo, win, 40, x.options.enhanceImage, pal, false);
    _sparkle(c, Offset(win.left - 8, win.top + 20), 20, pal.mid);
    _sparkle(c, Offset(win.right + 6, win.bottom - 40), 16, pal.mid);
    _sparkle(c, Offset(win.right - 60, win.top - 8), 12, Colors.white);

    // اسم المنتج.
    _fit(
      c,
      x.product.name,
      Rect.fromLTWH(80, 925, w - 160, 84),
      size: 54,
      weight: FontWeight.w900,
      color: pal.deep,
      maxLines: 1,
    );
    // لوحة رقم الصنف.
    if (x.options.showCode && x.product.code.isNotEmpty) {
      final r = Rect.fromLTWH(w * 0.5 - 230, 1018, 460, 70);
      c.drawRRect(
        RRect.fromRectAndRadius(r, const Radius.circular(35)),
        Paint()..shader = pal.metal(r),
      );
      _fit(
        c,
        'رقم الصنف: ${x.product.code}',
        r.deflate(10),
        size: 36,
        color: pal.onMetal,
      );
    }
    _featureRow(c, x, pal, 1090, h - 60, dark: false, count: 3);
    _footer(c, x, pal.deep.withValues(alpha: 0.6));
  }

  // ───────────────────────── عناصر مشتركة ─────────────────────────

  static void _photoWindow(
    Canvas c,
    ui.Image? photo,
    Rect r,
    double radius,
    bool enhance,
    _Palette pal,
    bool dark,
  ) {
    final rr = RRect.fromRectAndRadius(r, Radius.circular(radius));
    c.save();
    c.clipRRect(rr);
    c.drawRect(
      r,
      Paint()
        ..shader = ui.Gradient.linear(r.topCenter, r.bottomCenter, [
          dark ? _mix(pal.dark, Colors.white, 0.18) : Colors.white,
          dark
              ? _mix(pal.dark, Colors.black, 0.55)
              : _mix(Colors.white, pal.accent, 0.18),
        ]),
    );
    if (photo != null) {
      final iw = photo.width.toDouble(), ih = photo.height.toDouble();
      // خلفية: نفس الصورة مكبّرة ومموّهة، ثم الصورة كاملة فوقها دون اقتصاص.
      final cover = math.max(r.width / iw, r.height / ih);
      final sw = r.width / cover, sh = r.height / cover;
      // بلا saveLayer/ImageFilter: يُنتج ضوضاء على بعض أجهزة Android (Impeller).
      c.drawImageRect(
        photo,
        Rect.fromLTWH((iw - sw) / 2, (ih - sh) / 2, sw, sh),
        r,
        Paint()..color = Colors.white.withValues(alpha: 0.30),
      );
      final fit = math.min(r.width / iw, r.height / ih);
      final dst = Rect.fromCenter(
        center: r.center,
        width: iw * fit,
        height: ih * fit,
      );
      c.drawImageRect(
        photo,
        Rect.fromLTWH(0, 0, iw, ih),
        dst,
        _photoPaint(enhance),
      );
    } else {
      c.drawCircle(
        r.center,
        r.shortestSide * 0.16,
        Paint()..color = pal.mid.withValues(alpha: 0.25),
      );
      _fit(
        c,
        'بلا صورة',
        Rect.fromCenter(
          center: r.center.translate(0, r.shortestSide * 0.26),
          width: 300,
          height: 50,
        ),
        size: 32,
        color: pal.mid,
      );
    }
    c.restore();
    c.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7
        ..shader = pal.metal(r),
    );
  }

  /// شريط ذهبي منحنٍ مدبّب الطرفين (مثل الخطوط الذهبية في البوستر المرجعي).
  static void _swoosh(
    Canvas c,
    Offset a,
    Offset b,
    Offset ctrl,
    double thick,
    _Palette pal,
  ) {
    final n = Offset(-(b.dy - a.dy), b.dx - a.dx);
    final len = n.distance == 0 ? 1.0 : n.distance;
    final off = Offset(n.dx / len * thick, n.dy / len * thick);
    final p = Path()
      ..moveTo(a.dx, a.dy)
      ..quadraticBezierTo(ctrl.dx, ctrl.dy, b.dx, b.dy)
      ..quadraticBezierTo(ctrl.dx + off.dx, ctrl.dy + off.dy, a.dx, a.dy)
      ..close();
    c.drawPath(p, Paint()..shader = pal.metal(p.getBounds()));
  }

  /// نجمة لمعان رباعية.
  static void _sparkle(Canvas c, Offset o, double r, Color color) {
    final p = Path()
      ..moveTo(o.dx, o.dy - r)
      ..quadraticBezierTo(o.dx, o.dy, o.dx + r, o.dy)
      ..quadraticBezierTo(o.dx, o.dy, o.dx, o.dy + r)
      ..quadraticBezierTo(o.dx, o.dy, o.dx - r, o.dy)
      ..quadraticBezierTo(o.dx, o.dy, o.dx, o.dy - r)
      ..close();
    c.drawPath(p, Paint()..color = color);
    _softOval(
      c,
      Rect.fromCenter(center: o, width: r * 3, height: r * 3),
      color,
      0.35,
    );
  }

  /// زخرفة إسلامية: شبكة نجوم ثمانية خطوطها رفيعة، تُقصّ على الربع.
  static void _geoCorner(
    Canvas c,
    Offset corner,
    double size,
    Color color, {
    required bool flipX,
    required bool flipY,
  }) {
    c.save();
    c.translate(corner.dx, corner.dy);
    c.scale(flipX ? -1 : 1, flipY ? -1 : 1);
    c.clipRect(Rect.fromLTWH(0, 0, size, size));
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = color;
    const cell = 92.0;
    for (var gx = 0; gx < 4; gx++) {
      for (var gy = 0; gy < 4; gy++) {
        final o = Offset(gx * cell, gy * cell);
        final s = Path();
        for (var i = 0; i < 16; i++) {
          final a = math.pi / 8 * i;
          final r = i.isEven ? cell * 0.48 : cell * 0.27;
          final pt = o + Offset(r * math.cos(a), r * math.sin(a));
          i == 0 ? s.moveTo(pt.dx, pt.dy) : s.lineTo(pt.dx, pt.dy);
        }
        s.close();
        c.drawPath(s, line);
      }
    }
    c.restore();
  }

  /// توهّج ناعم بتدرج شعاعي (بديل MaskFilter.blur غير الموثوق على الجهاز).
  static void _softOval(Canvas c, Rect r, Color color, double alpha) {
    c.save();
    c.translate(r.center.dx, r.center.dy);
    c.scale(1, r.height / r.width);
    c.drawCircle(
      Offset.zero,
      r.width / 2,
      Paint()
        ..shader = ui.Gradient.radial(Offset.zero, r.width / 2, [
          color.withValues(alpha: alpha),
          color.withValues(alpha: 0),
        ]),
    );
    c.restore();
  }

  /// ظل بطبقات شفافة متراكبة (بديل Canvas.drawShadow).
  static void _dropShadow(Canvas c, Path path) {
    for (var i = 4; i >= 1; i--) {
      c.save();
      c.translate(0, i * 2.2);
      c.drawPath(path, Paint()..color = Colors.black.withValues(alpha: 0.07));
      c.restore();
    }
  }

  /// مستطيل النافذة: العرض ثابت والارتفاع يتبع نسبة الصورة (ضمن حدود).
  static Rect _winRect(
    ui.Image? photo,
    double left,
    double width,
    double bottom,
    double minH,
    double maxH,
  ) {
    var aspect = 1.0;
    if (photo != null) aspect = photo.width / photo.height;
    final hgt = (width / aspect).clamp(minH, maxH).toDouble();
    return Rect.fromLTWH(left, bottom - hgt, width, hgt);
  }

  static Paint _photoPaint(bool enhance) {
    final p = Paint()..filterQuality = FilterQuality.high;
    if (enhance) {
      const s = 1.18, k = 1.08;
      const lr = 0.2126, lg = 0.7152, lb = 0.0722;
      const sr = (1 - s) * lr, sg = (1 - s) * lg, sb = (1 - s) * lb;
      const t = 128 * (1 - k);
      p.colorFilter = const ColorFilter.matrix(<double>[
        (sr + s) * k,
        sg * k,
        sb * k,
        0,
        t,
        sr * k,
        (sg + s) * k,
        sb * k,
        0,
        t,
        sr * k,
        sg * k,
        (sb + s) * k,
        0,
        t,
        0,
        0,
        0,
        1,
        0,
      ]);
    }
    return p;
  }

  static void _podium(Canvas c, Offset center, double rx, _Palette pal) {
    _softOval(
      c,
      Rect.fromCenter(
        center: center.translate(0, 36),
        width: rx * 2.4,
        height: 150,
      ),
      pal.light,
      0.38,
    );
    final base = Rect.fromCenter(
      center: center.translate(0, 26),
      width: rx * 2,
      height: 100,
    );
    c.drawOval(base, Paint()..color = _mix(pal.dark, Colors.black, 0.35));
    c.drawOval(
      base,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..shader = pal.metal(base),
    );
    final top = Rect.fromCenter(center: center, width: rx * 2 - 20, height: 90);
    c.drawOval(
      top,
      Paint()
        ..shader = ui.Gradient.radial(center, rx, [
          _mix(pal.light, Colors.white, 0.4),
          _mix(pal.dark, Colors.white, 0.25),
        ]),
    );
    c.drawOval(
      top,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = pal.light,
    );
  }

  static void _crown(Canvas c, Offset center, double w, _Palette pal) {
    final h = w * 0.62;
    final l = center.dx - w / 2, t = center.dy - h / 2, r = center.dx + w / 2;
    final b = center.dy + h / 2;
    final p = Path()
      ..moveTo(l, b)
      ..lineTo(l - 2, t + h * 0.18)
      ..lineTo(l + w * 0.26, t + h * 0.52)
      ..lineTo(center.dx, t)
      ..lineTo(r - w * 0.26, t + h * 0.52)
      ..lineTo(r + 2, t + h * 0.18)
      ..lineTo(r, b)
      ..close();
    final rect = Rect.fromLTRB(l, t, r, b);
    c.drawPath(p, Paint()..shader = pal.metal(rect));
    c.drawRect(Rect.fromLTRB(l, b - h * 0.16, r, b), Paint()..color = pal.deep);
    for (final pt in [
      Offset(l - 2, t + h * 0.18),
      Offset(center.dx, t),
      Offset(r + 2, t + h * 0.18),
    ]) {
      c.drawCircle(pt, w * 0.045, Paint()..color = pal.light);
    }
    final d = Path()
      ..moveTo(center.dx, b - h * 0.62)
      ..lineTo(center.dx + w * 0.07, b - h * 0.42)
      ..lineTo(center.dx, b - h * 0.24)
      ..lineTo(center.dx - w * 0.07, b - h * 0.42)
      ..close();
    c.drawPath(d, Paint()..color = Colors.white.withValues(alpha: 0.85));
  }

  static void _award(
    Canvas c,
    Offset center,
    double r,
    String text,
    _Palette pal,
  ) {
    final p = Path();
    const n = 28;
    for (var i = 0; i <= n * 2; i++) {
      final a = math.pi * i / n;
      final rad = i.isEven ? r : r - 9;
      final pt = Offset(
        center.dx + rad * math.cos(a),
        center.dy + rad * math.sin(a),
      );
      i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
    }
    p.close();
    final rect = Rect.fromCircle(center: center, radius: r);
    c.drawPath(p, Paint()..shader = pal.metal(rect));
    c.drawCircle(
      center,
      r - 18,
      Paint()..color = _mix(pal.dark, Colors.black, 0.5),
    );
    c.drawCircle(
      center,
      r - 18,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = pal.light,
    );
    _fit(
      c,
      text,
      Rect.fromCenter(
        center: center.translate(0, -6),
        width: r * 1.4,
        height: r * 1.0,
      ),
      size: 30,
      color: Colors.white,
      maxLines: 2,
      height: 1.1,
    );
    for (var i = 0; i < 5; i++) {
      _star(
        c,
        Offset(center.dx - 36 + i * 18.0, center.dy + r * 0.52),
        7,
        pal.light,
      );
    }
  }

  static void _star(Canvas c, Offset o, double r, Color col) {
    final p = Path();
    for (var i = 0; i < 10; i++) {
      final a = -math.pi / 2 + math.pi * i / 5;
      final rad = i.isEven ? r : r * 0.45;
      final pt = Offset(o.dx + rad * math.cos(a), o.dy + rad * math.sin(a));
      i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
    }
    p.close();
    c.drawPath(p, Paint()..color = col);
  }

  static void _circleBadge(
    Canvas c,
    Offset o,
    double r,
    String text,
    _Palette pal,
  ) {
    final rect = Rect.fromCircle(center: o, radius: r);
    c.drawCircle(
      o,
      r,
      Paint()
        ..color = _mix(pal.dark, Colors.black, 0.45).withValues(alpha: 0.85),
    );
    c.drawCircle(
      o,
      r - 4,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7
        ..shader = pal.metal(rect),
    );
    _fit(
      c,
      text,
      Rect.fromCenter(center: o, width: r * 1.4, height: r * 1.3),
      size: 34,
      color: Colors.white,
      maxLines: 2,
      height: 1.1,
    );
  }

  static void _pill(
    Canvas c,
    Rect r,
    String text,
    _Palette pal, {
    double textScale = 1,
    bool light = false,
  }) {
    final rr = RRect.fromRectAndRadius(r, Radius.circular(r.height / 2));
    _dropShadow(c, Path()..addRRect(rr));
    c.drawRRect(rr, Paint()..shader = pal.metal(r));
    c.drawRRect(
      rr.deflate(3),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white.withValues(alpha: 0.55),
    );
    _fit(
      c,
      text,
      r.deflate(12),
      size: 42 * textScale,
      weight: FontWeight.w900,
      color: pal.onMetal,
    );
  }

  static void _ribbon(Canvas c, Rect r, String text, _Palette pal) {
    final tail = r.height * 0.62;
    final center = Rect.fromLTRB(
      r.left + tail * 0.6,
      r.top,
      r.right - tail * 0.6,
      r.bottom,
    );
    for (final left in [true, false]) {
      final p = Path();
      if (left) {
        p
          ..moveTo(r.left, r.top + 18)
          ..lineTo(center.left + 6, r.top + 18)
          ..lineTo(center.left + 6, r.bottom + 4)
          ..lineTo(r.left, r.bottom + 4)
          ..lineTo(r.left + tail * 0.35, r.center.dy + 12)
          ..close();
      } else {
        p
          ..moveTo(r.right, r.top + 18)
          ..lineTo(center.right - 6, r.top + 18)
          ..lineTo(center.right - 6, r.bottom + 4)
          ..lineTo(r.right, r.bottom + 4)
          ..lineTo(r.right - tail * 0.35, r.center.dy + 12)
          ..close();
      }
      c.drawPath(p, Paint()..color = pal.deep);
    }
    _dropShadow(c, Path()..addRect(center));
    c.drawRect(center, Paint()..shader = pal.metal(center));
    c.drawRect(
      center.deflate(6),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white.withValues(alpha: 0.5),
    );
    _fit(
      c,
      text,
      center.deflate(18),
      size: 52,
      weight: FontWeight.w900,
      color: pal.onMetal,
    );
  }

  static void _featureRow(
    Canvas c,
    _Ctx x,
    _Palette pal,
    double top,
    double bottom, {
    required bool dark,
    int count = 4,
  }) {
    final feats = x.options.featuresOrDefault;
    final n = math.min(count, feats.length);
    if (n == 0) return;
    final colW = (x.w - 60) / n;
    final textCol = dark ? Colors.white : pal.deep;
    for (var i = 0; i < n; i++) {
      final cx = x.w - 30 - colW * (i + 0.5);
      if (i > 0) {
        c.drawLine(
          Offset(cx + colW / 2, top + 14),
          Offset(cx + colW / 2, bottom - 36),
          Paint()
            ..strokeWidth = 1.5
            ..color = pal.mid.withValues(alpha: 0.6),
        );
      }
      _icon(c, i, Offset(cx, top + 52), 36, pal);
      _fit(
        c,
        feats[i],
        Rect.fromLTWH(
          cx - colW / 2 + 12,
          top + 98,
          colW - 24,
          math.min(92.0, bottom - top - 104),
        ),
        size: 30,
        color: textCol,
        maxLines: 2,
        weight: FontWeight.w700,
        height: 1.15,
      );
    }
  }

  static void _icon(Canvas c, int kind, Offset o, double r, _Palette pal) {
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..shader = pal.metal(Rect.fromCircle(center: o, radius: r));
    c.drawCircle(o, r + 14, stroke..strokeWidth = 3);
    stroke.strokeWidth = 4;
    final p = Path();
    switch (kind % 4) {
      case 0: // درع وعلامة صح
        p
          ..moveTo(o.dx, o.dy - r * 0.85)
          ..lineTo(o.dx + r * 0.7, o.dy - r * 0.55)
          ..lineTo(o.dx + r * 0.7, o.dy + r * 0.1)
          ..quadraticBezierTo(
            o.dx + r * 0.6,
            o.dy + r * 0.6,
            o.dx,
            o.dy + r * 0.9,
          )
          ..quadraticBezierTo(
            o.dx - r * 0.6,
            o.dy + r * 0.6,
            o.dx - r * 0.7,
            o.dy + r * 0.1,
          )
          ..lineTo(o.dx - r * 0.7, o.dy - r * 0.55)
          ..close()
          ..moveTo(o.dx - r * 0.3, o.dy)
          ..lineTo(o.dx - r * 0.05, o.dy + r * 0.28)
          ..lineTo(o.dx + r * 0.35, o.dy - r * 0.2);
      case 1: // ماسة
        p
          ..moveTo(o.dx - r * 0.8, o.dy - r * 0.25)
          ..lineTo(o.dx - r * 0.4, o.dy - r * 0.75)
          ..lineTo(o.dx + r * 0.4, o.dy - r * 0.75)
          ..lineTo(o.dx + r * 0.8, o.dy - r * 0.25)
          ..lineTo(o.dx, o.dy + r * 0.85)
          ..close()
          ..moveTo(o.dx - r * 0.8, o.dy - r * 0.25)
          ..lineTo(o.dx + r * 0.8, o.dy - r * 0.25);
      case 2: // نجمة
        for (var i = 0; i < 10; i++) {
          final a = -math.pi / 2 + math.pi * i / 5;
          final rad = (i.isEven ? r * 0.9 : r * 0.4);
          final pt = Offset(o.dx + rad * math.cos(a), o.dy + rad * math.sin(a));
          i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
        }
        p.close();
      default: // علامة صح داخل دائرة
        p
          ..addOval(Rect.fromCircle(center: o, radius: r * 0.75))
          ..moveTo(o.dx - r * 0.35, o.dy)
          ..lineTo(o.dx - r * 0.05, o.dy + r * 0.3)
          ..lineTo(o.dx + r * 0.4, o.dy - r * 0.25);
    }
    c.drawPath(p, stroke);
  }

  static void _footer(Canvas c, _Ctx x, Color col) {
    // هاتف المتجر فقط؛ الختم والتوقيع الثابت في الشريط السفلي (brand_band.dart).
    if (x.options.showPhone && x.store.phone.isNotEmpty) {
      _fit(
        c,
        x.store.phone,
        Rect.fromLTWH(60, x.h - 52, x.w - 120, 36),
        size: 24,
        color: col,
        weight: FontWeight.w500,
      );
    }
  }

  /// نص مركزي يصغّر خطه تلقائياً حتى يتسع للمربع.
  static void _fit(
    Canvas c,
    String text,
    Rect box, {
    required double size,
    FontWeight weight = FontWeight.w800,
    Color? color,
    Shader? shader,
    int maxLines = 1,
    double minSize = 14,
    double height = 1.15,
    ui.TextDirection dir = ui.TextDirection.rtl,
  }) {
    var s = size;
    late TextPainter p;
    while (true) {
      p = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: s,
            fontWeight: weight,
            fontFamily: _font,
            height: height,
            color: shader == null ? (color ?? Colors.white) : null,
            foreground: shader == null ? null : (Paint()..shader = shader),
          ),
        ),
        textDirection: dir,
        textAlign: TextAlign.center,
        maxLines: maxLines,
        ellipsis: '…',
      )..layout(minWidth: box.width, maxWidth: box.width);
      if (!p.didExceedMaxLines || s <= minSize) break;
      s -= 2;
    }
    p.paint(c, Offset(box.left, box.center.dy - p.height / 2));
  }

  static Future<ui.Image?> _decode(Uint8List bytes, int target) async {
    try {
      // allowUpscaling:false: صورة أصغر من الهدف (مثل 768 من الذكاء) تُفك بحجمها
      // الأصلي؛ التكبير القسري كان يُنتج نسيجاً فاسداً (ضوضاء) على أجهزة Android.
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: target,
        allowUpscaling: false,
      );
      final f = await codec.getNextFrame();
      codec.dispose();
      return f.image;
    } catch (_) {
      return null;
    }
  }

  static Color _mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;
}

class _Ctx {
  _Ctx({
    required this.canvas,
    required this.w,
    required this.h,
    required this.product,
    required this.store,
    required this.options,
  });

  final Canvas canvas;
  final double w, h;
  final ProductCardData product;
  final StoreCardIdentity store;
  final ProductCardOptions options;

  String get priceNumber {
    final p = product.price;
    if (p == null) return '—';
    return p == p.roundToDouble() ? p.toStringAsFixed(0) : p.toStringAsFixed(2);
  }

  String get priceText =>
      product.price == null ? 'عند الطلب' : '$priceNumber ${product.currency}';
}

/// لوحة ألوان البوستر المشتقة من هوية المتجر.
class _Palette {
  _Palette(StoreCardIdentity s) : accent = s.accentColor, dark = s.darkColor {
    light = Color.lerp(accent, Colors.white, 0.45)!;
    mid = accent;
    deep = Color.lerp(accent, Colors.black, 0.45)!;
    onMetal = Color.lerp(accent, Colors.black, 0.78)!;
  }

  final Color accent;
  final Color dark;
  late final Color light;
  late final Color mid;
  late final Color deep;
  late final Color onMetal;

  /// تدرج معدني (فاتح ← أساسي ← داكن ← أساسي) داخل المستطيل.
  Shader metal(Rect r) => ui.Gradient.linear(
    r.topLeft,
    r.bottomRight,
    [light, mid, deep, mid, light],
    [0.0, 0.3, 0.55, 0.8, 1.0],
  );
}
