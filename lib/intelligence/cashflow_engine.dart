/// محرك التدفق النقدي المتوقع — إضافة 3.3 من الإصدار 2.3.
///
/// يبني توقعات تحصيل للأربعة أسابيع القادمة من المستحقات المفتوحة،
/// مع مراعاة أمرين صارمين:
/// 1) العملات لا تُجمع أبداً: كل مبلغ محسوب ضمن عملته فقط، وكل أسبوع
///    يحمل خريطة «عملة -> مبلغ متوقع» و«عملة -> عدد المستندات».
/// 2) الاحتمال يُشتق من عمر الدين (سلوك تحصيل واقعي) وليس افتراضاً متفائلاً:
///    0-30 يوماً 85%، 31-60 70%، 61-90 50%، أكثر من 90 30%.
///
/// نقي بلا Flutter — قابل للاختبار مباشرة.
library;

import '../models/invoice.dart';
import 'models.dart';

/// أسبوع متوقع واحد.
class CashFlowWeek {
  const CashFlowWeek({
    required this.weekIndex,
    required this.label,
    required this.expectedByCurrency,
    required this.docsByCurrency,
  });

  /// 1..4.
  final int weekIndex;

  /// تسمية عربية ('الأسبوع الأول'...).
  final String label;

  /// المبلغ المتوقع لكل عملة.
  final Map<String, double> expectedByCurrency;

  /// عدد المستندات الموزونة لكل عملة.
  final Map<String, int> docsByCurrency;

  /// مجموع كل العملات (للعرض فقط — لا يُستخدم في قرارات محاسبية).
  double get totalAllCurrencies {
    var s = 0.0;
    for (final v in expectedByCurrency.values) {
      s += v;
    }
    return s;
  }
}

/// توقع التدفق النقدي الكامل.
class CashFlowForecast {
  const CashFlowForecast({
    required this.weeks,
    required this.expectedByCurrency,
    required this.atRiskByCurrency,
    required this.openCount,
  });

  /// الأربعة أسابيع القادمة.
  final List<CashFlowWeek> weeks;

  /// إجمالي المتوقع خلال 4 أسابيع لكل عملة.
  final Map<String, double> expectedByCurrency;

  /// المتبقي العالق (أكثر من 90 يوماً) لكل عملة — خارج التوقع.
  final Map<String, double> atRiskByCurrency;

  /// عدد المستندات المفتوحة المدروسة.
  final int openCount;

  bool get isEmpty => openCount == 0;

  /// العملات المرتبة حسب أهمية المبلغ المتوقع.
  List<String> get currenciesSorted {
    final keys = <String>[];
    keys.addAll(expectedByCurrency.keys);
    for (final k in atRiskByCurrency.keys) {
      if (!keys.contains(k)) keys.add(k);
    }
    keys.sort(
      (a, b) =>
          (expectedByCurrency[b] ?? 0).compareTo(expectedByCurrency[a] ?? 0),
    );
    return keys;
  }

  /// تسمية عملة للعرض ('-' إن فارغة).
  static String labelOf(String currency) =>
      currency.trim().isEmpty ? 'بلا عملة' : currency.trim();
}

/// محرك التدفق النقدي (دوال ثابتة بلا حالة).
class CashFlowEngine {
  CashFlowEngine._();

  /// احتمال التحصيل حسب عمر الدين (يوم).
  static double probabilityForAge(int ageDays) {
    if (ageDays <= 30) return 0.85;
    if (ageDays <= 60) return 0.70;
    if (ageDays <= 90) return 0.50;
    return 0.30;
  }

  /// بناء التوقع للأربعة أسابيع القادمة.
  static CashFlowForecast forecast(List<InvoiceDoc> docs, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final today = DateTime(at.year, at.month, at.day);

    final weekAmounts = <Map<String, double>>[
      for (var i = 0; i < 4; i++) <String, double>{},
    ];
    final weekDocs = <Map<String, int>>[
      for (var i = 0; i < 4; i++) <String, int>{},
    ];
    final totalExpected = <String, double>{};
    final atRisk = <String, double>{};
    var openCount = 0;

    final openDocs = docs
        .where(
          (d) =>
              d.docType == DocType.invoice &&
              !d.isDraft &&
              d.docStatus != DocStatus.cancelled &&
              d.remaining > 0.005,
        )
        .toList();

    for (final inv in openDocs) {
      final currency = inv.currency.trim();
      final due = inv.effectiveDueDate(30);
      final ageDays = today.difference(due).inDays;
      final prob = probabilityForAge(ageDays > 0 ? ageDays : 0);
      openCount++;

      // العالق (أكثر من 90 يوماً متأخر) خارج التوقع القريب.
      if (ageDays > 90) {
        atRisk[currency] = (atRisk[currency] ?? 0) + inv.remaining;
        continue;
      }

      final expected = inv.remaining * prob;

      // تحديد الأسبوع: المتأخرة تدخل الأسبوع الأول (متابعة فورية)،
      // والمستحقة القادمة تدخل أسبوع استحقاقها.
      int weekIdx;
      if (ageDays > 0) {
        weekIdx = 0;
      } else {
        final daysToDue = -ageDays;
        weekIdx = (daysToDue / 7).floor().clamp(0, 3);
      }

      weekAmounts[weekIdx][currency] =
          (weekAmounts[weekIdx][currency] ?? 0) + expected;
      weekDocs[weekIdx][currency] = (weekDocs[weekIdx][currency] ?? 0) + 1;
      totalExpected[currency] = (totalExpected[currency] ?? 0) + expected;
    }

    const labels = [
      'هذا الأسبوع',
      'الأسبوع القادم',
      'الأسبوع الثالث',
      'الأسبوع الرابع',
    ];
    final weeks = <CashFlowWeek>[];
    for (var i = 0; i < 4; i++) {
      weeks.add(
        CashFlowWeek(
          weekIndex: i + 1,
          label: labels[i],
          expectedByCurrency: weekAmounts[i],
          docsByCurrency: weekDocs[i],
        ),
      );
    }

    return CashFlowForecast(
      weeks: weeks,
      expectedByCurrency: totalExpected,
      atRiskByCurrency: atRisk,
      openCount: openCount,
    );
  }

  /// نص ملخص جاهز للعرض (العملة الأكبر).
  static String summary(CashFlowForecast f) {
    if (f.isEmpty) return 'لا توجد مستحقات مفتوحة — التدفق نظيف.';
    final currency = f.currenciesSorted.firstOrNull ?? '';
    final expected = f.expectedByCurrency[currency] ?? 0;
    final risk = f.atRiskByCurrency[currency] ?? 0;
    final cLabel = CashFlowForecast.labelOf(currency);
    final parts = <String>[
      'توقع تحصيل ${money(expected)} $cLabel خلال 4 أسابيع',
    ];
    if (risk > 0) {
      parts.add('مع ${money(risk)} $cLabel عالقة فوق 90 يوماً');
    }
    return '${parts.join('، ')}.';
  }

  /// رؤى تلقائية من التوقع.
  static List<Insight> buildInsights(CashFlowForecast? f) {
    if (f == null || f.isEmpty) {
      return const <Insight>[];
    }
    final out = <Insight>[];
    // أكثر عملة متوقعاً.
    final currency = f.currenciesSorted.firstOrNull;
    if (currency != null) {
      final expected = f.expectedByCurrency[currency] ?? 0;
      final cLabel = CashFlowForecast.labelOf(currency);
      if (expected > 0) {
        out.add(
          Insight(
            id: 'cashflow_expected',
            severity: InsightSeverity.info,
            title: 'توقع تحصيل ${money(expected)} $cLabel خلال 4 أسابيع',
            body:
                'محسوب من ${f.openCount} مستند مفتوح باحتمالات تحصيل '
                'حسب عمر كل دين (85% حتى 30 يوماً وتنخفض تدريجياً). '
                'اتبع الأسبوع الأول من التوقع في شاشة الذكاء.',
            icon: 'trending_up',
          ),
        );
      }
    }
    // عالق فوق 90 يوماً.
    for (final e in f.atRiskByCurrency.entries) {
      if (e.value > 0) {
        out.add(
          Insight(
            id: 'cashflow_risk_${e.key.isEmpty ? 'none' : e.key}',
            severity: InsightSeverity.warning,
            title:
                '${money(e.value)} ${CashFlowForecast.labelOf(e.key)} '
                'عالقة فوق 90 يوماً',
            body:
                'ديون متأخرة بعمر كبير — احتمال تحصيلها الافتراضي 30%. '
                'افتح ملف كل عميل وحدد خطة سداد أو مدّ أجلاً رسمياً.',
            icon: 'warning',
          ),
        );
        break;
      }
    }
    return out;
  }
}

/// امتداد firstOrNull محلي (Dart 3 يوفره في collection — نتجنب الاعتماد).
extension _FirstOrNull<T> on List<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
