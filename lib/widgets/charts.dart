/// رسوم بيانية خفيفة مبنية بالكامل على CustomPainter — بدون أي حزم
/// خارجية: أعمدة الإيراد الشهري، ومخطط خطي للتنبؤ مع نطاق ثقة.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../intelligence/models.dart';
import '../intelligence/text_utils.dart' show fmtCompactEngine;

/// مخطط أعمدة للإيراد الشهري (آخر 6 أشهر).
class MonthlyBarsChart extends StatelessWidget {
  const MonthlyBarsChart({super.key, required this.points, this.height = 190});

  final List<MonthlyPoint> points;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _BarsPainter(
          points: points,
          primary: scheme.primary,
          grid: scheme.outlineVariant,
          labelColor: scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.points,
    required this.primary,
    required this.grid,
    required this.labelColor,
  });

  final List<MonthlyPoint> points;
  final Color primary;
  final Color grid;
  final Color labelColor;

  static const double _topPad = 24;
  static const double _bottomPad = 26;
  static const double _sidePad = 8;

  @override
  void paint(Canvas canvas, Size size) {
    final n = points.length;
    if (n == 0) return;
    final plotW = size.width - _sidePad * 2;
    final plotH = size.height - _topPad - _bottomPad;
    if (plotW <= 0 || plotH <= 0) return;

    var maxV = 0.0;
    for (final p in points) {
      if (p.revenue > maxV) maxV = p.revenue;
    }

    // خط الأساس.
    final baseY = size.height - _bottomPad;
    final basePaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(_sidePad, baseY),
      Offset(size.width - _sidePad, baseY),
      basePaint,
    );

    final slot = plotW / n;
    final barW = math.min(slot * 0.55, 36.0);
    final barPaint = Paint()..color = primary.withValues(alpha: 0.85);
    final zeroPaint = Paint()..color = grid;

    for (var i = 0; i < n; i++) {
      final p = points[i];
      final x = _sidePad + i * slot + (slot - barW) / 2;
      final h = maxV > 0 ? (p.revenue / maxV) * plotH : 0.0;
      if (p.revenue > 0 && h > 0) {
        final rect = Rect.fromLTWH(x, baseY - h, barW, h);
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            rect,
            topLeft: const Radius.circular(6),
            topRight: const Radius.circular(6),
          ),
          barPaint,
        );
        // قيمة مختصرة فوق العمود.
        _drawText(
          canvas,
          fmtCompactEngine(p.revenue),
          center: x + barW / 2,
          bottom: baseY - h - 4,
          color: labelColor,
        );
      } else {
        // شهر بدون إيراد: علامة صغيرة عند خط الأساس.
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(x, baseY - 3, barW, 3),
            topLeft: const Radius.circular(3),
            topRight: const Radius.circular(3),
          ),
          zeroPaint,
        );
        _drawText(
          canvas,
          '0',
          center: x + barW / 2,
          bottom: baseY - 16,
          color: labelColor,
        );
      }
      // اسم الشهر تحت العمود.
      _drawText(
        canvas,
        p.label,
        center: x + barW / 2,
        bottom: baseY + 6,
        color: labelColor,
      );
    }
  }

  void _drawText(
    Canvas canvas,
    String text, {
    required double center,
    required double bottom,
    required Color color,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontSize: 9.5, color: color),
      ),
      textDirection: TextDirection.rtl,
      maxLines: 1,
    )..layout();
    tp.paint(canvas, Offset(center - tp.width / 2, bottom));
  }

  @override
  bool shouldRepaint(_BarsPainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.primary != primary ||
      oldDelegate.labelColor != labelColor;
}

/// مخطط خطي يعرض الإيراد التاريخي مع نقطة التنبؤ الممتدة بخط منقوط
/// ونطاق ثقة مظلل.
class ForecastLineChart extends StatelessWidget {
  const ForecastLineChart({
    super.key,
    required this.history,
    required this.forecast,
    this.height = 190,
  });

  final List<MonthlyPoint> history;
  final ForecastResult forecast;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _ForecastPainter(
          history: history,
          forecast: forecast,
          primary: scheme.primary,
          tertiary: scheme.tertiary,
          grid: scheme.outlineVariant,
          labelColor: scheme.onSurfaceVariant,
          surface: scheme.surface,
        ),
      ),
    );
  }
}

class _ForecastPainter extends CustomPainter {
  _ForecastPainter({
    required this.history,
    required this.forecast,
    required this.primary,
    required this.tertiary,
    required this.grid,
    required this.labelColor,
    required this.surface,
  });

  final List<MonthlyPoint> history;
  final ForecastResult forecast;
  final Color primary;
  final Color tertiary;
  final Color grid;
  final Color labelColor;

  /// لون سطح الثيم لحلقة نقطة التنبؤ — بدل الأبيض الثابت الذي
  /// كان يختفي في الوضع الداكن ويتنافر في الفاتح.
  final Color surface;

  static const double _topPad = 24;
  static const double _bottomPad = 26;
  static const double _sidePad = 8;

  @override
  void paint(Canvas canvas, Size size) {
    final n = history.length;
    if (n == 0) return;
    final plotW = size.width - _sidePad * 2;
    final plotH = size.height - _topPad - _bottomPad;
    if (plotW <= 0 || plotH <= 0) return;

    var maxV = forecast.upper;
    for (final p in history) {
      if (p.revenue > maxV) maxV = p.revenue;
    }
    if (maxV <= 0) return;

    // المواقع: آخر نقطة تاريخية عند 78% من العرض، والتنبؤ عند النهاية.
    final baseY = size.height - _bottomPad;
    final histEndX = size.width - _sidePad - plotW * 0.22;
    Offset pointAt(int i) => Offset(
      _sidePad + (histEndX - _sidePad) * (n == 1 ? 0 : i / (n - 1)),
      baseY - (history[i].revenue / maxV) * plotH,
    );

    // خط أساس خفيف.
    final basePaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(_sidePad, baseY),
      Offset(size.width - _sidePad, baseY),
      basePaint,
    );

    // نطاق الثقة حول نقطة التنبؤ.
    final lastP = pointAt(n - 1);
    final forecastX = size.width - _sidePad;
    final forecastY = baseY - (forecast.forecastValue / maxV) * plotH;
    final upperY = baseY - (forecast.upper / maxV) * plotH;
    final lowerY = baseY - (forecast.lower / maxV) * plotH;
    final band = Path()
      ..moveTo(lastP.dx, lastP.dy)
      ..lineTo(forecastX, upperY)
      ..lineTo(forecastX, lowerY)
      ..close();
    canvas.drawPath(band, Paint()..color = tertiary.withValues(alpha: 0.16));

    // الخط التاريخي المتصل.
    if (n >= 2) {
      final line = Path()..moveTo(pointAt(0).dx, pointAt(0).dy);
      for (var i = 1; i < n; i++) {
        final p = pointAt(i);
        line.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(
        line,
        Paint()
          ..color = primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round,
      );
    }

    // خط منقوط من آخر نقطة تاريخية إلى التنبؤ.
    _drawDashed(
      canvas,
      lastP,
      Offset(forecastX, forecastY),
      color: tertiary,
      width: 2,
    );

    // نقاط البيانات.
    final dotPaint = Paint()..color = primary;
    for (var i = 0; i < n; i++) {
      canvas.drawCircle(pointAt(i), 3, dotPaint);
    }
    // نقطة التنبؤ بحلقة.
    canvas.drawCircle(
      Offset(forecastX, forecastY),
      4.5,
      Paint()..color = tertiary,
    );
    canvas.drawCircle(
      Offset(forecastX, forecastY),
      4.5,
      Paint()
        ..color = surface
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    // ملصقات: قيمة التنبؤ + اسم شهر التنبؤ + أسماء الشهور.
    _label(
      canvas,
      fmtCompactEngine(forecast.forecastValue),
      Offset(forecastX - 4, forecastY - 14),
      color: tertiary,
    );
    for (var i = 0; i < n; i++) {
      final p = pointAt(i);
      _label(
        canvas,
        history[i].label,
        Offset(p.dx - 12, baseY + 6),
        color: labelColor,
      );
    }
    _label(
      canvas,
      forecast.nextPoint.label,
      Offset(forecastX - 16, baseY + 6),
      color: tertiary,
    );
  }

  void _drawDashed(
    Canvas canvas,
    Offset from,
    Offset to, {
    required Color color,
    required double width,
  }) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    const dash = 5.0;
    const gap = 4.0;
    final dx = to.dx - from.dx;
    final dy = to.dy - from.dy;
    final len = dx.abs() + dy.abs() == 0 ? 1.0 : math.sqrt(dx * dx + dy * dy);
    final unit = Offset(dx / len, dy / len);
    var traveled = 0.0;
    while (traveled < len) {
      final start = from + unit * traveled;
      final end = from + unit * math.min(traveled + dash, len);
      canvas.drawLine(start, end, paint);
      traveled += dash + gap;
    }
  }

  void _label(Canvas canvas, String text, Offset at, {required Color color}) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontSize: 9.5, color: color),
      ),
      textDirection: TextDirection.rtl,
      maxLines: 1,
    )..layout();
    tp.paint(canvas, at);
  }

  @override
  bool shouldRepaint(_ForecastPainter oldDelegate) =>
      oldDelegate.history != history ||
      oldDelegate.forecast != forecast ||
      oldDelegate.primary != primary;
}

/// حلقة مؤشر الصحة الدائرية (جديد 2.0): قوس ملوّن بحسب الدرجة
/// مع الدرجة في المنتصف وخطوط مقارنة خفيفة.
class HealthRingChart extends StatelessWidget {
  const HealthRingChart({
    super.key,
    required this.score,
    this.size = 96,
    this.lineWidth = 9,
    this.label,
  });

  /// الدرجة 0..100.
  final int score;
  final double size;
  final double lineWidth;
  final String? label;

  Color get _color {
    if (score >= 85) return const Color(0xFF16A34A);
    if (score >= 70) return const Color(0xFF059669);
    if (score >= 50) return const Color(0xFFD97706);
    return const Color(0xFFDC2626);
  }

  @override
  Widget build(BuildContext context) {
    final track = Theme.of(context).colorScheme.surfaceContainerHighest;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: (score / 100).clamp(0, 1)),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) => SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
              size: Size(size, size),
              painter: _RingPainter(
                progress: value,
                color: _color,
                track: track,
                lineWidth: lineWidth,
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$score',
                  style: TextStyle(
                    fontSize: size * 0.28,
                    fontWeight: FontWeight.bold,
                    color: _color,
                    height: 1,
                  ),
                ),
                if (label != null)
                  Text(
                    label!,
                    style: TextStyle(
                      fontSize: size * 0.115,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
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

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.progress,
    required this.color,
    required this.track,
    required this.lineWidth,
  });

  final double progress;
  final Color color;
  final Color track;
  final double lineWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = lineWidth
      ..strokeCap = StrokeCap.round;
    final inset = lineWidth / 2 + 1;
    final rect = Rect.fromLTRB(
      inset,
      inset,
      size.width - inset,
      size.height - inset,
    );
    stroke.color = track;
    canvas.drawArc(rect, 0, math.pi * 2, false, stroke);
    stroke.color = color;
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * progress, false, stroke);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress || old.color != color;
}

/// خط مصغر سريع (Sparkline) لبطاقة الإيراد في لوحة القيادة.
class SparklineChart extends StatelessWidget {
  const SparklineChart({
    super.key,
    required this.values,
    this.width = 120,
    this.height = 36,
    this.color,
  });

  final List<double> values;
  final double width;
  final double height;

  /// لون الخط — عند الإهمال يتبع `colorScheme.primary` فيتكيف مع
  /// الوضع الداكن والفاتح تلقائياً (كان أبيض ثابتاً غير مرئي في الفاتح).
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final resolved = color ?? Theme.of(context).colorScheme.primary;
    return SizedBox(
      width: width,
      height: height,
      child: CustomPaint(
        painter: _SparklinePainter(values: values, color: resolved),
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  _SparklinePainter({required this.values, required this.color});

  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final n = values.length;
    if (n < 2) return;
    var maxV = 0.0;
    for (final v in values) {
      if (v > maxV) maxV = v;
    }
    if (maxV <= 0) maxV = 1;
    final dx = size.width / (n - 1);
    Offset at(int i) => Offset(
      size.width - i * dx, // RTL: الأحدث يساراً
      size.height - 3 - (values[i] / maxV) * (size.height - 6),
    );
    final line = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < n; i++) {
      line.lineTo(at(i).dx, at(i).dy);
    }
    // تعبئة ناعمة تحت الخط.
    final fill = Path.from(line)
      ..lineTo(at(n - 1).dx, size.height)
      ..lineTo(at(0).dx, size.height)
      ..close();
    canvas.drawPath(fill, Paint()..color = color.withValues(alpha: 0.14));
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
    final last = at(0);
    canvas.drawCircle(last, 3, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_SparklinePainter old) =>
      old.values != values || old.color != color;
}

/// أعمدة شرائح أعمار الديون (جديد 2.0): عمود لكل شريحة بنسبتها.
class AgingBarsChart extends StatelessWidget {
  const AgingBarsChart({super.key, required this.data, this.height = 130});

  /// قائمة (تسمية قصيرة، قيمة نسبية 0..1، لون).
  final List<(String, double, Color)> data;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _AgingBarsPainter(
          data: data,
          grid: scheme.outlineVariant,
          labelColor: scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _AgingBarsPainter extends CustomPainter {
  _AgingBarsPainter({
    required this.data,
    required this.grid,
    required this.labelColor,
  });

  final List<(String, double, Color)> data;
  final Color grid;
  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    final n = data.length;
    if (n == 0) return;
    final bottomPad = 24.0;
    final topPad = 18.0;
    final plotH = size.height - bottomPad - topPad;
    if (plotH <= 0) return;
    final slot = size.width / n;
    final barW = math.min(slot * 0.5, 34.0);
    final baseY = size.height - bottomPad;
    final basePaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    canvas.drawLine(Offset(6, baseY), Offset(size.width - 6, baseY), basePaint);
    for (var i = 0; i < n; i++) {
      final (label, ratio, color) = data[i];
      final x = i * slot + (slot - barW) / 2;
      final h = (ratio.clamp(0, 1)) * plotH;
      if (h > 0.5) {
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(x, baseY - h, barW, h),
            topLeft: const Radius.circular(6),
            topRight: const Radius.circular(6),
          ),
          Paint()..color = color.withValues(alpha: 0.9),
        );
      } else {
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(x, baseY - 3, barW, 3),
            topLeft: const Radius.circular(3),
            topRight: const Radius.circular(3),
          ),
          Paint()..color = grid,
        );
      }
      _text(canvas, label, x + barW / 2, baseY + 5);
    }
  }

  void _text(Canvas canvas, String s, double cx, double y) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(fontSize: 9.5, color: labelColor),
      ),
      textDirection: TextDirection.rtl,
      maxLines: 1,
    )..layout();
    tp.paint(canvas, Offset(cx - tp.width / 2, y));
  }

  @override
  bool shouldRepaint(_AgingBarsPainter old) => old.data != data;
}
