/// محرك السلة التسويقية (تحليل الأصناف المُشتراة معاً) — إضافة 2.3.
///
/// يعمل على مستوى الفاتورة: لكل زوج أصناف يظهر معاً يحسب:
/// - عدد الفواتير المشتركة (Support).
/// - ثقة «إذا أضيف A فاحتمال ظهور B» P(B|A).
/// - نسبة الرفع Lift = P(A∩B) / (P(A)·P(B))؛ أكبر من 1 يعني ارتباطاً
///   حقيقياً أقوى من الصدفة.
/// ثم يرشح أفضل الأزواج للاقتراح في المحرر وفي شاشة الذكاء
/// (بيع متقاطع / عروض حزم).
///
/// نقي بلا Flutter — قابل للاختبار مباشرة.
library;

import '../models/invoice.dart';
import 'models.dart';
import 'text_utils.dart';

/// زوج أصناف مترابط.
class BundlePair {
  const BundlePair({
    required this.labelA,
    required this.labelB,
    required this.keyA,
    required this.keyB,
    required this.togetherCount,
    required this.countA,
    required this.countB,
    required this.confidence,
    required this.lift,
  });

  final String labelA;
  final String labelB;
  final String keyA;
  final String keyB;

  /// عدد الفواتير التي ظهر فيها الزوج معاً.
  final int togetherCount;

  /// عدد فواتير A، وعدد فواتير B.
  final int countA;
  final int countB;

  /// P(B|A): احتمال ظهور B عند وجود A (0..1).
  final double confidence;

  /// نسبة الرفع؛ > 1 ارتباط أقوى من الصدفة.
  final double lift;

  /// حصة الزوج من فواتير A.
  double get confidencePct => (confidence * 100).roundToDouble();

  /// جملة التوصية الجاهزة للعرض.
  String get hint =>
      '$labelB يظهر مع $labelA في $togetherCount فواتير '
      '(${confidencePct.round()}%) — اقترحه تلقائياً عند إضافة $labelA';
}

/// محرك السلة التسويقية (دوال ثابتة بلا حالة).
class BundleEngine {
  BundleEngine._();

  /// أقل عدد فواتير مشتركة للقبول (يتكيف مع حجم البيانات).
  static int _minSupport(int invoiceCount) =>
      invoiceCount >= 30 ? 3 : (invoiceCount >= 10 ? 2 : 2);

  /// تحليل الأصناف المترابطة من الفواتير.
  static List<BundlePair> analyze(List<InvoiceDoc> docs, {int limit = 8}) {
    final invoices = docs
        .where(
          (d) =>
              d.docType == DocType.invoice &&
              !d.isDraft &&
              d.docStatus != DocStatus.cancelled,
        )
        .toList();
    if (invoices.length < 2) return const <BundlePair>[];

    // مفاتيح الأصناف لكل فاتورة (مجموعة فريدة لمنع التكرار داخل الفاتورة).
    final itemKeysPerInvoice = <Set<String>>[];
    final itemLabels = <String, String>{};

    for (final inv in invoices) {
      final keys = <String>{};
      for (final line in inv.items) {
        final label = line.type.trim();
        if (label.isEmpty) continue;
        if ((line.quantity ?? 0) <= 0) continue;
        final key = normalizeArabic(label);
        keys.add(key);
        itemLabels[key] ??= label;
      }
      if (keys.isNotEmpty) itemKeysPerInvoice.add(keys);
    }

    final invoiceCount = itemKeysPerInvoice.length;
    if (invoiceCount < 2) return const <BundlePair>[];

    // عدد فواتير كل صنف، وعدد الفواتير المشتركة لكل زوج.
    final itemCount = <String, int>{};
    final pairCount = <String, int>{};
    for (final keys in itemKeysPerInvoice) {
      for (final k in keys) {
        itemCount[k] = (itemCount[k] ?? 0) + 1;
      }
      final list = keys.toList()..sort();
      for (var i = 0; i < list.length; i++) {
        for (var j = i + 1; j < list.length; j++) {
          final pair = '${list[i]}\u0001${list[j]}';
          pairCount[pair] = (pairCount[pair] ?? 0) + 1;
        }
      }
    }

    final minSupport = _minSupport(invoiceCount);
    final result = <BundlePair>[];
    for (final entry in pairCount.entries) {
      final together = entry.value;
      if (together < minSupport) continue;
      final parts = entry.key.split('\u0001');
      final keyA = parts[0];
      final keyB = parts[1];
      final countA = itemCount[keyA] ?? 0;
      final countB = itemCount[keyB] ?? 0;
      if (countA < 2 || countB < 2) continue;

      final pA = countA / invoiceCount;
      final pB = countB / invoiceCount;
      final pAB = together / invoiceCount;
      final lift = (pA > 0 && pB > 0) ? pAB / (pA * pB) : 0.0;
      // حد الارتباط 1.1: فوق الصدفة بقيمة عملية حتى مع بيانات صغيرة.
      if (lift < 1.1) continue;

      // الثقة بالاتجاه الأقوى.
      final confAtoB = countA > 0 ? together / countA : 0.0;
      final confBtoA = countB > 0 ? together / countB : 0.0;
      final double confidence;
      String labelMain;
      String labelSecond;
      String keyMain;
      String keySecond;
      int mainCount;
      if (confAtoB >= confBtoA) {
        confidence = confAtoB;
        labelMain = itemLabels[keyA] ?? keyA;
        labelSecond = itemLabels[keyB] ?? keyB;
        keyMain = keyA;
        keySecond = keyB;
        mainCount = countA;
      } else {
        confidence = confBtoA;
        labelMain = itemLabels[keyB] ?? keyB;
        labelSecond = itemLabels[keyA] ?? keyA;
        keyMain = keyB;
        keySecond = keyA;
        mainCount = countB;
      }
      if (mainCount >= together && confidence >= 0.3) {
        result.add(
          BundlePair(
            labelA: labelMain,
            labelB: labelSecond,
            keyA: keyMain,
            keyB: keySecond,
            togetherCount: together,
            countA: mainCount,
            countB: itemCount[keySecond] ?? 0,
            confidence: confidence,
            lift: lift,
          ),
        );
      }
    }

    // الترتيب: قوة الارتفاع × جذر المشتركات.
    result.sort(
      (a, b) => (b.lift * _sqrtN(b.togetherCount)).compareTo(
        a.lift * _sqrtN(a.togetherCount),
      ),
    );
    return result.take(limit).toList();
  }

  static double _sqrtN(int n) {
    if (n <= 0) return 0;
    var x = n.toDouble();
    var r = x;
    for (var i = 0; i < 24; i++) {
      r = 0.5 * (r + x / r);
    }
    return r;
  }

  /// رؤى تلقائية من السلة التسويقية.
  static List<Insight> buildInsights(List<BundlePair> pairs) {
    if (pairs.isEmpty) return const <Insight>[];
    final top = pairs.first;
    return <Insight>[
      Insight(
        id: 'bundle_top',
        severity: InsightSeverity.info,
        title: 'أصناف تُشترى معاً: ${top.labelA} + ${top.labelB}',
        body:
            'ظهرا معاً في ${top.togetherCount} فواتير بارتفاع ارتباط '
            '${top.lift.toStringAsFixed(1)}× — أطلق عرضاً مزدوجاً '
            'أو اقترح ${top.labelB} في محرر الفواتير تلقائياً.',
        icon: 'content_copy',
      ),
    ];
  }
}
