/// طبقات تحسين القوالب: خلفية حيّة بهوية المتجر + شريط العرض (جديد/خصم).
/// تدرجات وأشكال شفافة فقط، بلا مرشحات ضبابية أو طبقات حفظ (تفسد Impeller على أندرويد).
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

class CardLayers {
  CardLayers._();

  /// خلفية حيّة: تدرج بلون المتجر ودوائر شفافة وشريط قطري، تحل محل الأبيض/الأسود الصامت.
  static void backdrop(
    Canvas c,
    double w,
    double h, {
    required Color accent,
    required Color deep,
    required bool dark,
  }) {
    final rect = Rect.fromLTWH(0, 0, w, h);
    final top = dark ? Color.lerp(deep, Colors.black, 0.78)! : Colors.white;
    final bottom = dark
        ? Color.lerp(accent, Colors.black, 0.72)!
        : Color.lerp(Colors.white, accent, 0.20)!;
    c.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, Offset(0, h), [top, bottom]),
    );
    final tint = accent.withValues(alpha: dark ? 0.16 : 0.10);
    c.drawCircle(Offset(w * 0.92, h * 0.12), w * 0.42, Paint()..color = tint);
    c.drawCircle(
      Offset(w * 0.04, h * 0.78),
      w * 0.5,
      Paint()..color = tint.withValues(alpha: tint.a * 0.8),
    );
    final band = Path()
      ..moveTo(0, h * 0.36)
      ..lineTo(w, h * 0.22)
      ..lineTo(w, h * 0.30)
      ..lineTo(0, h * 0.44)
      ..close();
    c.drawPath(
      band,
      Paint()..color = accent.withValues(alpha: dark ? 0.08 : 0.06),
    );
  }

  /// شريط قطري في الزاوية العلوية اليسرى (لا يغطي الشعار على اليمين).
  static void ribbon(Canvas c, double w, String text, Color accent) {
    final t = text.trim();
    if (t.isEmpty) return;
    const side = 230.0;
    const thick = 56.0;
    // الشريط في الزاوية العليا اليمنى (ترويسة المتجر على اليسار فلا يغطيها).
    double x(double v) => w - v;
    c.save();
    c.clipRect(Rect.fromLTWH(w - side, 0, side, side));
    // ظل مرسوم بشكل شفاف (بلا blur).
    final shadow = Path()
      ..moveTo(x(0), side - thick + 6)
      ..lineTo(x(side - thick + 6), 0)
      ..lineTo(x(side + 6), 0)
      ..lineTo(x(0), side + 6)
      ..close();
    c.drawPath(shadow, Paint()..color = Colors.black.withValues(alpha: 0.18));
    final band = Path()
      ..moveTo(x(0), side - thick)
      ..lineTo(x(side - thick), 0)
      ..lineTo(x(side), 0)
      ..lineTo(x(0), side)
      ..close();
    final red = Color.lerp(accent, const Color(0xFFD62839), 0.75)!;
    c.drawPath(
      band,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(x(0), side),
          Offset(x(side), 0),
          [Color.lerp(red, Colors.black, 0.15)!, red],
        ),
    );
    // مركز الشريط على القطر: x + y = side - thick / 2.
    final mid = (side - thick / 2) / 2;
    c.translate(x(mid), mid);
    c.rotate(math.pi / 4);
    final p = TextPainter(
      text: TextSpan(
        text: t,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 27,
          fontWeight: FontWeight.w900,
          fontFamily: 'NotoSansArabic',
        ),
      ),
      textDirection: ui.TextDirection.rtl,
      textAlign: TextAlign.center,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: 150);
    p.paint(c, Offset(-p.width / 2, -p.height / 2));
    c.restore();
  }
}
