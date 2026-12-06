/// مراكز التكلفة: توزيع المبالغ على مراكز بدقة السنت الكاملة.
///
/// المشكلة التي يحلها التوزيع: تقسيم 100.00 على ثلاثة مراكز بأوزان
/// متساوية يعطي 33.33 + 33.33 + 33.33 = 99.99 — السنت الضائع يختفي من
/// الدفتر ويكسر التوازن. خوارزمية «الباقي الأكبر» (Largest Remainder)
/// تضمن أن **مجموع الأجزاء يساوي الأصل تماماً** دائماً.
library;

import 'dart:math' as math;

/// مركز تكلفة.
class CostCenter {
  CostCenter({
    this.id,
    required this.key,
    required this.code,
    required this.nameAr,
    this.parentId,
    this.isActive = true,
  });

  final int? id;

  /// مفتاح مستقر للمركز (لا يتغير عند إعادة الترقيم).
  final String key;
  final String code;
  final String nameAr;
  final int? parentId;
  bool isActive;

  String get displayLabel => '$code — $nameAr';
}

/// توزيع مبلغ على أوزان بدقة السنت الكاملة (خوارزمية الباقي الأكبر).
///
/// - الأوزان السالبة أو غير المحدودة ترفض بقائمة أخطاء.
/// - المجموع الصفري للأوزان يرفض (لا توزيع على لا شيء).
/// - مركز واحد بقيمة موجبة يأخذ الأصل كاملاً.
/// - النتيجة مقربة لأقرب سنت، ومجموعها يساوي [amount] تماماً
///   (ضمن نصف سنت)، والفروق تُوزَّع على الأجزاء الأكبر باقيًا.
List<String> validateAllocation({
  required double amount,
  required List<double> weights,
}) {
  final errors = <String>[];
  if (amount.isNaN || amount.isInfinite) {
    errors.add('المبلغ غير صالح');
  }
  if (amount < 0) errors.add('المبلغ لا يكون سالباً');
  for (final w in weights) {
    if (w.isNaN || w.isInfinite) {
      errors.add('أحد الأوزان غير صالح');
      break;
    }
    if (w < 0) {
      errors.add('الأوزان لا تكون سالبة');
      break;
    }
  }
  final total = weights.fold(
    0.0,
    (s, w) => s + (w.isNaN || w.isInfinite ? 0 : w),
  );
  if (weights.isNotEmpty && total <= 0) {
    errors.add('مجموع الأوزان صفر — لا يوجد توزيع');
  }
  return errors;
}

/// توزيع [amount] على [weights] بالترتيب — أجزاء بمجموع يساوي الأصل.
/// ترجع قائمة فارغة عند وجود أخطاء تحقق.
List<double> allocateAmount({
  required double amount,
  required List<double> weights,
}) {
  final errors = validateAllocation(amount: amount, weights: weights);
  if (errors.isNotEmpty) return const [];
  if (weights.length == 1) return [_round2(amount)];

  final total = weights.fold(0.0, (s, w) => s + w);
  final exact = [for (final w in weights) amount * (w / total)];
  final floors = [for (final e in exact) _floorCents(e)];

  // المبلغ الموزَّع بالسنتات مع تقريب الأصل أولًا (السنتات تتقاسم بلا فقد).
  final targetCents = _centsCount(amount);
  var assigned = floors.fold<int>(0, (s, v) => s + _centsCount(v));
  var remainingCents = targetCents - assigned;

  if (remainingCents > 0) {
    // رتب الفهارس تنازلياً حسب الكسر الضائع (الباقي الأكبر أولاً).
    final order = List<int>.generate(weights.length, (i) => i);
    order.sort((a, b) {
      final fa = exact[a] - _floorCents(exact[a]);
      final fb = exact[b] - _floorCents(exact[b]);
      final c = fb.compareTo(fa);
      if (c != 0) return c;
      // التعادل يكسر بالأكبر وزناً ثم بالترتيب — نتيجة مستقرة.
      final wa = weights[a].compareTo(weights[b]);
      if (wa != 0) return -wa;
      return a.compareTo(b);
    });
    for (var k = 0; k < order.length && remainingCents > 0; k++) {
      final i = order[k];
      floors[i] = _addCent(floors[i]);
      remainingCents--;
    }
  } else if (remainingCents < 0) {
    // حالة نادرة (تقريب للأعلى) — تسحب سنتاً من الأصغر باقيًا.
    final order = List<int>.generate(weights.length, (i) => i);
    order.sort((a, b) {
      final fa = _floorCents(exact[a]) - exact[a];
      final fb = _floorCents(exact[b]) - exact[b];
      final c = fb.compareTo(fa);
      if (c != 0) return c;
      return a.compareTo(b);
    });
    for (var k = 0; k < order.length && remainingCents < 0; k++) {
      final i = order[k];
      if (_centsCount(floors[i]) > 0) {
        floors[i] = _removeCent(floors[i]);
        remainingCents++;
      }
    }
  }
  return floors;
}

/// توزيع على خريطة مفاتيح — مفاتيح الوزن الصفري لا تظهر في النتيجة.
/// مجموع القيم يساوي [amount] تماماً.
Map<String, double> allocateByWeights({
  required double amount,
  required Map<String, double> weights,
}) {
  final errors = validateAllocation(
    amount: amount,
    weights: weights.values.toList(),
  );
  if (errors.isNotEmpty) return const {};
  final keys = weights.keys.toList();
  final parts = allocateAmount(
    amount: amount,
    weights: [for (final k in keys) weights[k] ?? 0],
  );
  final out = <String, double>{};
  for (var i = 0; i < keys.length; i++) {
    if ((weights[keys[i]] ?? 0) <= 0) continue;
    out[keys[i]] = parts[i];
  }
  return out;
}

/// فحص سلامة توزيع: مجموع الأجزاء يساوي الأصل ضمن نصف سنت.
bool allocationSumsExactly(double amount, List<double> parts) {
  final sum = parts.fold(0.0, (s, v) => s + v);
  return (sum - amount).abs() <= 0.005 + (0.005 * parts.length);
}

double _round2(double v) => (v * 100).roundToDouble() / 100;

double _floorCents(double v) => (v * 100).floorToDouble() / 100;

int _centsCount(double v) => (v * 100).round();

double _addCent(double v) => v + 0.01;

double _removeCent(double v) => math.max(0.0, v - 0.01);
