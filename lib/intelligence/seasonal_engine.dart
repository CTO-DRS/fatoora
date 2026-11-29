/// المحرك الموسمي: يتعلم أنماط أيام الأسبوع من تواريخ الفواتير،
/// ويقيس تركز الإيراد في أيام بعينها بمعامل الاختلاف، ويولد ملخصاً
/// عربياً جاهزاً للعرض والتوصية — Dart خالص بلا أي اعتماد.
///
/// الخوارزمية:
/// 1) نافذة تحليل [weeks] أسبوعاً (12 أسبوعاً = 84 يوماً) من تاريخ اليوم.
/// 2) توزيع إيراد الفواتير على أيام الأسبوع (بمعيار DateTime:
///    1 الإثنين .. 7 الأحد).
/// 3) حصة كل يوم من الإيراد ومؤشره (الحصة ÷ الحصة المتساوية 1/7).
/// 4) معامل الاختلاف CV = الانحراف المعياري ÷ المتوسط للإيراد اليومي؛
///    النمط "واضح" إذا CV >= 0.55، "متوسط" >= 0.35، وإلا ضعيف.
/// 5) النمط يعتبر صالحاً للبناء عليه عندما يوجد 8 فواتير فأكثر
///    في النافذة وCV >= 0.35.
library;

import '../models/invoice.dart';
import 'math_utils.dart';
import 'models.dart';

/// المحرك الموسمي (دوال ثابتة بلا حالة).
class SeasonalEngine {
  SeasonalEngine._();

  /// طول نافذة التحليل الافتراضية بالأيام (12 أسبوعاً).
  static const int defaultWindowDays = 84;

  /// عتبة معامل الاختلاف لنمط واضح.
  static const double cvStrong = 0.55;

  /// عتبة معامل الاختلاف لنمط متوسط.
  static const double cvMedium = 0.35;

  /// أقل عدد فواتير لاعتبار النمط معنوياً.
  static const int minInvoices = 8;

  /// أسماء أيام الأسبوع بترتيب معيار DateTime (1 الإثنين .. 7 الأحد).
  static const List<String> weekdayNames = [
    'الإثنين',
    'الثلاثاء',
    'الأربعاء',
    'الخميس',
    'الجمعة',
    'السبت',
    'الأحد',
  ];

  /// ترتيب العرض وفق الأسبوع السعودي: السبت أولاً.
  static const List<int> displayOrder = [6, 7, 1, 2, 3, 4, 5];

  /// اسم اليوم بالعربية من رقمه المعياري.
  static String dayName(int weekday) =>
      (weekday >= 1 && weekday <= 7) ? weekdayNames[weekday - 1] : '';

  /// يبني النمط الأسبوعي من [invoices] (فواتير فقط). يعيد null إذا
  /// لم توجد أي فاتورة في النافذة.
  static WeekdayPattern? weekdayPattern(
    List<InvoiceDoc> invoices, {
    DateTime? now,
    int windowDays = defaultWindowDays,
  }) {
    final at = now ?? DateTime.now();
    final invoicesOnly = invoices
        .where((d) => d.docType == DocType.invoice)
        .toList();
    if (invoicesOnly.isEmpty) return null;

    final start = at.subtract(Duration(days: windowDays - 1));
    final startDay = DateTime(start.year, start.month, start.day);
    final endDay = DateTime(at.year, at.month, at.day);

    final revenue = <int, double>{};
    final counts = <int, int>{};
    var inWindow = 0;

    for (final d in invoicesOnly) {
      final date = d.date;
      final day = DateTime(date.year, date.month, date.day);
      if (day.isBefore(startDay) || day.isAfter(endDay)) continue;
      final wd = date.weekday;
      revenue[wd] = (revenue[wd] ?? 0) + d.grandTotal;
      counts[wd] = (counts[wd] ?? 0) + 1;
      inWindow++;
    }
    if (inWindow == 0) return null;

    var total = 0.0;
    for (final v in revenue.values) {
      total += v;
    }

    final perDayRevenue = <double>[
      for (var wd = 1; wd <= 7; wd++) revenue[wd] ?? 0,
    ];
    final mean = meanOf(perDayRevenue);
    final sd = stdDevOf(perDayRevenue);
    final cv = mean > 0 ? sd / mean : 0.0;

    final days = <WeekdayPoint>[];
    for (final wd in displayOrder) {
      final rev = revenue[wd] ?? 0;
      final share = total > 0 ? rev / total : 0.0;
      days.add(
        WeekdayPoint(
          weekday: wd,
          label: dayName(wd),
          revenue: rev,
          invoices: counts[wd] ?? 0,
          share: share,
          index: share * 7,
        ),
      );
    }

    final String strength;
    if (cv >= cvStrong) {
      strength = 'واضح';
    } else if (cv >= cvMedium) {
      strength = 'متوسط';
    } else {
      strength = 'ضعيف';
    }
    final hasPattern = cv >= cvMedium && inWindow >= minInvoices;

    WeekdayPoint? best;
    for (final d in days) {
      if (best == null || d.revenue > best.revenue) best = d;
    }
    WeekdayPoint? worst;
    for (final d in days) {
      if (worst == null || d.revenue < worst.revenue) worst = d;
    }

    final String summary;
    if (best == null || best.revenue <= 0) {
      summary =
          'لا يوجد إيراد في نافذة آخر $windowDays يوماً بعد، '
          'لذا لا يمكن استخراج نمط أسبوعي.';
    } else if (!hasPattern) {
      summary =
          'النشاط موزع على أيام الأسبوع بتوازن معقول '
          '(قوة النمط: $strength) — لا يوجد يوم يتفوق بوضوح يستحق '
          'تركيز العروض عليه.';
    } else {
      final pct = (best.share * 100).round();
      final worstName = worst != null && worst.revenue <= 0
          ? ' بينما لا يسجل يوم ${worst.label} أي إيراد'
          : (worst != null && worst != best && worst.revenue > 0
                ? ' وأضعف يوم ${worst.label} بحصة '
                      '${(worst.share * 100).round()}%'
                : '');
      summary =
          'يتركز نشاطك في يوم ${best.label} بنسبة $pct% من '
          'إيراد آخر $windowDays يوماً$worstName — جدولة العروض '
          'الجديدة والمتابعة في هذا اليوم ترفع فرص التحويل.';
    }

    return WeekdayPattern(
      days: days,
      windowDays: windowDays,
      invoicesCount: inWindow,
      totalRevenue: total,
      cv: cv,
      strengthLabel: strength,
      hasPattern: hasPattern,
      summary: summary,
    );
  }

  /// توقع توزيع إيراد أسبوع قادم معلوم المجموع على الأيام حسب
  /// حصص النمط المكتشفة (يعيد قائمة نقاط الأيام).
  static List<WeekdayPoint> projectWeek(
    WeekdayPattern pattern,
    double weekRevenue,
  ) {
    return [
      for (final d in pattern.days)
        WeekdayPoint(
          weekday: d.weekday,
          label: d.label,
          revenue: weekRevenue * d.share,
          invoices: 0,
          share: d.share,
          index: d.index,
        ),
    ];
  }
}
