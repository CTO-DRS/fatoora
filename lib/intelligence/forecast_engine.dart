/// محرك التنبؤ: تقدير إيراد الشهر القادم بمزج انحدار خطي مع متوسط
/// متحرك موزون، مع نطاق ثقة تقريبي من انحراف البواقي ووصف شفاف للطريقة.
library;

import 'math_utils.dart';
import 'models.dart';

/// محرك التنبؤ (دوال ثابتة بلا حالة).
class ForecastEngine {
  ForecastEngine._();

  /// يبني تنبؤاً للشهر التالي مباشرة بعد آخر نقطة في [history].
  /// يعيد null إذا لم توجد أي نقطة إيراد.
  static ForecastResult? forecast(List<MonthlyPoint> history) {
    if (history.isEmpty) return null;
    final ys = [for (final p in history) p.revenue];
    final nonZero = ys.where((v) => v > 0).length;
    if (nonZero == 0) return null;

    final n = ys.length;
    final last = history.last;
    var nextYear = last.year;
    var nextMonth = last.month + 1;
    if (nextMonth > 12) {
      nextMonth = 1;
      nextYear++;
    }

    // 1) الانحدار الخطي y = a + b·x على كل النقاط.
    final reg = linearRegression([
      for (var i = 0; i < n; i++) MapEntry(i.toDouble(), ys[i]),
    ]);
    final regPred = reg.predict(n.toDouble());

    // 2) المتوسط المتحرك الموزون (الأحدث وزن أكبر).
    final ma = weightedMovingAverage(ys, window: 3);

    // 3) المزج: كلما كانت جودة التوافق أعلى زاد وزن الانحدار.
    final regWeight = n >= 3 ? clamp01(0.4 + 0.5 * reg.r2) : 0.0;
    var forecastValue = regWeight * regPred + (1 - regWeight) * ma;
    if (forecastValue < 0) forecastValue = 0;

    // 4) نطاق ثقة تقريبي من انحراف البواقي.
    final residuals = <double>[];
    for (var i = 0; i < n; i++) {
      residuals.add(ys[i] - reg.predict(i.toDouble()));
    }
    final resStd = stdDevOf(residuals);
    final band = resStd * (n >= 6 ? 1.0 : 1.6);
    final lower = (forecastValue - band) < 0 ? 0.0 : forecastValue - band;
    final upper = forecastValue + band;

    // 5) درجة الثقة حسب حجم البيانات وجودة التوافق.
    final String confidence;
    if (n >= 6 && reg.r2 >= 0.5 && nonZero >= 4) {
      confidence = 'عالية';
    } else if (n >= 4 && nonZero >= 2) {
      confidence = 'متوسطة';
    } else {
      confidence = 'منخفضة';
    }

    // 6) اتجاه آخر شهر مقارنة بالذي قبله.
    double? trend;
    if (n >= 2) {
      final prev = ys[n - 2];
      if (prev > 0) trend = ((ys[n - 1] - prev) / prev) * 100;
    }

    final methodNote = n >= 3 && regWeight > 0
        ? 'مزج الانحدار الخطي (${(regWeight * 100).round()}%) مع المتوسط '
              'المتحرك الموزون لآخر ثلاثة أشهر'
        : 'المتوسط المتحرك الموزون — البيانات قليلة بعد';

    return ForecastResult(
      history: history,
      nextYear: nextYear,
      nextMonth: nextMonth,
      forecastValue: forecastValue,
      lower: lower,
      upper: upper,
      confidenceLabel: confidence,
      trendPct: trend,
      methodNote: methodNote,
    );
  }
}
