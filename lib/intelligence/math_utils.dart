/// دوال إحصائية وخوارزميات عددية يحتاجها محرك الذكاء — Dart خالص.
library;

/// المتوسط الحسابي. قائمة فارغة تعيد 0.
double meanOf(List<double> xs) {
  if (xs.isEmpty) return 0;
  var sum = 0.0;
  for (final x in xs) {
    sum += x;
  }
  return sum / xs.length;
}

/// الانحراف المعياري (بمقام n-1 — العينة). أقل من قيمتين يعيد 0.
double stdDevOf(List<double> xs) {
  if (xs.length < 2) return 0;
  final m = meanOf(xs);
  var ss = 0.0;
  for (final x in xs) {
    final d = x - m;
    ss += d * d;
  }
  return ss == 0 ? 0 : _sqrt(ss / (xs.length - 1));
}

/// الوسيط (median). قائمة فارغة تعيد 0.
double medianOf(List<double> xs) {
  if (xs.isEmpty) return 0;
  final sorted = List<double>.of(xs)..sort();
  final n = sorted.length;
  if (n % 2 == 1) return sorted[n ~/ 2];
  return (sorted[n ~/ 2 - 1] + sorted[n ~/ 2]) / 2.0;
}

/// جذر تربيعي بطريقة نيوتن (تجنباً لدالة dart:math في السياق الرمزي).
double _sqrt(double x) {
  if (x <= 0) return 0;
  var guess = x;
  for (var i = 0; i < 64; i++) {
    final next = 0.5 * (guess + x / guess);
    if ((next - guess).abs() < 1e-12) return next;
    guess = next;
  }
  return guess;
}

/// الدرجة المعيارية z-score لقيمة ضمن عينة.
double zScore(double value, double mean, double stdDev) =>
    stdDev == 0 ? 0 : (value - mean) / stdDev;

/// نتيجة الانحدار الخطي البسيط: y = a + b·x.
class LinRegResult {
  const LinRegResult({
    required this.slope,
    required this.intercept,
    required this.r2,
  });

  /// الميل (اتجاه النمو لكل خطوة زمنية).
  final double slope;
  final double intercept;

  /// معامل التحديد R² (جودة التوافق 0..1).
  final double r2;

  /// التوقع عند قيمة x معينة.
  double predict(double x) => intercept + slope * x;
}

/// انحدار خطي بسيط بمستطاعات الصغر. يحتاج نقطتين على الأقل.
LinRegResult linearRegression(List<MapEntry<double, double>> points) {
  final n = points.length;
  if (n == 0) {
    return const LinRegResult(slope: 0, intercept: 0, r2: 0);
  }
  if (n == 1) {
    return LinRegResult(slope: 0, intercept: points.first.value, r2: 0);
  }
  var sx = 0.0, sy = 0.0, sxx = 0.0, sxy = 0.0;
  for (final p in points) {
    sx += p.key;
    sy += p.value;
    sxx += p.key * p.key;
    sxy += p.key * p.value;
  }
  final denom = n * sxx - sx * sx;
  if (denom == 0) {
    return LinRegResult(slope: 0, intercept: sy / n, r2: 0);
  }
  final slope = (n * sxy - sx * sy) / denom;
  final intercept = (sy - slope * sx) / n;
  // حساب R²
  final meanY = sy / n;
  var ssTot = 0.0, ssRes = 0.0;
  for (final p in points) {
    final d = p.value - meanY;
    ssTot += d * d;
    final r = p.value - (intercept + slope * p.key);
    ssRes += r * r;
  }
  final r2 = ssTot == 0 ? 1.0 : (1 - ssRes / ssTot).clamp(0.0, 1.0);
  return LinRegResult(slope: slope, intercept: intercept, r2: r2);
}

/// المتوسط المتحرك الموزون لآخر [window] قيم بأوزان 1,2,3..N
/// (الأحدث وزن أعلى). يعيد آخر قيمة إذا كانت القيم أقل من النافذة.
double weightedMovingAverage(List<double> ys, {int window = 3}) {
  if (ys.isEmpty) return 0;
  final w = window < 1 ? 1 : (window > ys.length ? ys.length : window);
  final tail = ys.sublist(ys.length - w);
  var sum = 0.0;
  var weights = 0.0;
  for (var i = 0; i < tail.length; i++) {
    final weight = i + 1; // الأحدث في نهاية القائمة له الوزن الأعلى.
    sum += tail[i] * weight;
    weights += weight;
  }
  return weights == 0 ? 0 : sum / weights;
}

/// تقييد قيمة بين حدّين.
double clamp01(double x) => x < 0 ? 0 : (x > 1 ? 1 : x);
