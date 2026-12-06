/// محرك تحليل ذروة المبيعات بالساعة واليوم (البند 14 — تحسينات عالمية).
///
/// يحلل توزيع المبيعات عبر ساعات اليوم وأيام الأسبوع من مجموعة فواتير،
/// فيكشف للتاجر:
/// - **ساعات الذروة**: أكثر الساعات مبيعاً (لجدولة الموظفين والعروض).
/// - **أيام الذروة**: أكثر أيام الأسبوع مبيعاً (للاستعداد والأقساط).
/// - **الساعات الميتة**: أقل الساعات نشاطاً (للتقليل أو النشاط التسويقي).
/// - **نمط الأسبوع**: توزيع المبيعات على أيام الأسبوع.
/// - **نصائح ذكية**: توصيات مبنية على البيانات (أفضل ساعة، أفضل يوم،
///   الفجوة بين الذروة والهدوء).
///
/// نقي دون Flutter — يأخذ `Iterable<InvoiceDoc>` ويعيد تحليلاً حتمياً.
/// لا يلمس الإنترنت ولا قاعدة البيانات. يستثني المسودات والملغاة وغير
/// الفواتير (عروض الأسعار والجرد والإشعارات لا تُحسب مبيعات). لا يجمع
/// عملات مختلفة؛ يحلل عملة واحدة (الأكثر استخداماً في الفترة) ويُظهر
/// تنبيهاً عند تعدد العملات.
library;

import '../models/invoice.dart';

/// نتيجة تحليل ساعة واحدة.
class HourBin {
  const HourBin({
    required this.hour,
    required this.count,
    required this.total,
    required this.collected,
  });

  /// ساعة اليوم 0-23.
  final int hour;

  /// عدد الفواتير في هذه الساعة.
  final int count;

  /// إجمالي المبيعات (grandTotal) في هذه الساعة.
  final double total;

  /// إجمالي المحصّل (paidAmount) في هذه الساعة.
  final double collected;

  @override
  String toString() => 'HourBin($hour: count=$count, total=$total)';
}

/// نتيجة تحليل يوم واحد من الأسبوع.
class DayBin {
  const DayBin({
    required this.weekday,
    required this.count,
    required this.total,
    required this.collected,
  });

  /// يوم الأسبوع: 1=الإثنين ... 7=الأحد (نفس `DateTime.weekday`).
  final int weekday;

  final int count;
  final double total;
  final double collected;

  /// الاسم العربي ليوم الأسبوع.
  String get label => weekdayLabel(weekday);

  @override
  String toString() => 'DayBin($label: count=$count, total=$total)';
}

/// الاسم العربي ليوم الأسبوع (1=الإثنين ... 7=الأحد).
String weekdayLabel(int weekday) {
  const labels = {
    1: 'الإثنين',
    2: 'الثلاثاء',
    3: 'الأربعاء',
    4: 'الخميس',
    5: 'الجمعة',
    6: 'السبت',
    7: 'الأحد',
  };
  return labels[weekday] ?? '—';
}

/// التحليل الكامل لذروة المبيعات.
class SalesPeakReport {
  const SalesPeakReport({
    required this.totalCount,
    required this.totalSales,
    required this.totalCollected,
    required this.currency,
    required this.mixedCurrencies,
    required this.hourly,
    required this.daily,
    required this.peakHour,
    required this.peakDay,
    required this.quietHour,
    required this.quietDay,
    required this.insights,
    required this.dateRangeStart,
    required this.dateRangeEnd,
  });

  /// إجمالي عدد الفواتير في الفترة.
  final int totalCount;

  /// إجمالي المبيعات في الفترة.
  final double totalSales;

  /// إجمالي المحصّل في الفترة.
  final double totalCollected;

  /// العملة المحلَّلة (الأكثر استخداماً).
  final String currency;

  /// هل توجد عملات متعددة في الفترة؟ (التحليل يقتصر على العملة الأكثر).
  final bool mixedCurrencies;

  /// 24 سلة (0-23) لكل ساعة من اليوم.
  final List<HourBin> hourly;

  /// 7 سلال (الإثنين-الأحد) لكل يوم من الأسبوع.
  final List<DayBin> daily;

  /// ساعة الذروة (أعلى مبيعاً). null إن لا بيانات.
  final HourBin? peakHour;

  /// يوم الذروة (أعلى مبيعاً). null إن لا بيانات.
  final DayBin? peakDay;

  /// الساعة الأهدأ (أقل مبيعاً بين الساعات النشطة). null إن لا بيانات.
  final HourBin? quietHour;

  /// اليوم الأهدأ. null إن لا بيانات.
  final DayBin? quietDay;

  /// نصائح ذكية مبنية على البيانات.
  final List<String> insights;

  /// بداية نطاق التواريخ المحلَّلة (ISO).
  final String dateRangeStart;

  /// نهاية نطاق التواريخ المحلَّلة (ISO).
  final String dateRangeEnd;

  /// هل التحليل فارغ (لا فواتير)؟
  bool get isEmpty => totalCount == 0;
}

/// محرك تحليل ذروة المبيعات (نقي، حتمي).
class SalesPeakEngine {
  SalesPeakEngine._();

  /// يحلل مجموعة فواتير ويبني تقرير الذروة.
  ///
  /// [docs] كل الفواتير المتاحة. يُرشّح داخلياً للفواتير الفعلية فقط
  /// (تجاهل المسودات والملغاة وعروض الأسعار والجرد والإشعارات).
  /// [now] للمرجع الزمني (افتراضياً الآن) — لا يؤثر على التحليل نفسه
  /// بل قد يُستخدم لاحتساب الفترة النشطة في الواجهة.
  static SalesPeakReport analyze(Iterable<InvoiceDoc> docs, {DateTime? now}) {
    final valid = docs.where(_isValid).toList();
    if (valid.isEmpty) {
      return _emptyReport(now);
    }

    // اختيار العملة الأكثر استخداماً.
    final freq = <String, int>{};
    for (final d in valid) {
      freq[d.currency] = (freq[d.currency] ?? 0) + 1;
    }
    String currency = '';
    int best = 0;
    freq.forEach((k, v) {
      if (v > best) {
        best = v;
        currency = k;
      }
    });
    final sameCurrency = valid.where((d) => d.currency == currency).toList();
    final mixedCurrencies = freq.length > 1;

    // السلال الساعية (24) ويومية (7).
    final hourCounts = List<int>.filled(24, 0);
    final hourTotals = List<double>.filled(24, 0.0);
    final hourCollected = List<double>.filled(24, 0.0);
    final dayCounts = List<int>.filled(8, 0); // 1-7، 0 غير مستخدم.
    final dayTotals = List<double>.filled(8, 0.0);
    final dayCollected = List<double>.filled(8, 0.0);

    String? minDate;
    String? maxDate;

    for (final d in sameCurrency) {
      final dt = d.date;
      hourCounts[dt.hour]++;
      hourTotals[dt.hour] += d.grandTotal;
      hourCollected[dt.hour] += d.paidAmount;
      dayCounts[dt.weekday]++;
      dayTotals[dt.weekday] += d.grandTotal;
      dayCollected[dt.weekday] += d.paidAmount;

      final iso = d.dateIso;
      if (iso.isNotEmpty) {
        if (minDate == null || iso.compareTo(minDate) < 0) minDate = iso;
        if (maxDate == null || iso.compareTo(maxDate) > 0) maxDate = iso;
      }
    }

    final totalSales = sameCurrency.fold(0.0, (s, d) => s + d.grandTotal);
    final totalCollected = sameCurrency.fold(0.0, (s, d) => s + d.paidAmount);

    final hourly = <HourBin>[];
    for (var h = 0; h < 24; h++) {
      hourly.add(
        HourBin(
          hour: h,
          count: hourCounts[h],
          total: hourTotals[h],
          collected: hourCollected[h],
        ),
      );
    }

    final daily = <DayBin>[];
    for (var w = 1; w <= 7; w++) {
      daily.add(
        DayBin(
          weekday: w,
          count: dayCounts[w],
          total: dayTotals[w],
          collected: dayCollected[w],
        ),
      );
    }

    // ذروة الساعة: أعلى مبيعاً.
    HourBin? peakHour;
    for (final b in hourly) {
      if (b.count > 0) {
        if (peakHour == null || b.total > peakHour.total) {
          peakHour = b;
        }
      }
    }

    // أهدأ ساعة: أقل مبيعاً بين الساعات النشطة (count > 0).
    HourBin? quietHour;
    for (final b in hourly) {
      if (b.count > 0) {
        if (quietHour == null || b.total < quietHour.total) {
          quietHour = b;
        }
      }
    }

    // ذروة اليوم وأهدأ يوم.
    DayBin? peakDay;
    for (final b in daily) {
      if (b.count > 0) {
        if (peakDay == null || b.total > peakDay.total) {
          peakDay = b;
        }
      }
    }
    DayBin? quietDay;
    for (final b in daily) {
      if (b.count > 0) {
        if (quietDay == null || b.total < quietDay.total) {
          quietDay = b;
        }
      }
    }

    final insights = _buildInsights(
      totalCount: sameCurrency.length,
      totalSales: totalSales,
      peakHour: peakHour,
      quietHour: quietHour,
      peakDay: peakDay,
      quietDay: quietDay,
      mixedCurrencies: mixedCurrencies,
      currency: currency,
    );

    return SalesPeakReport(
      totalCount: sameCurrency.length,
      totalSales: totalSales,
      totalCollected: totalCollected,
      currency: currency,
      mixedCurrencies: mixedCurrencies,
      hourly: hourly,
      daily: daily,
      peakHour: peakHour,
      peakDay: peakDay,
      quietHour: quietHour,
      quietDay: quietDay,
      insights: insights,
      dateRangeStart: minDate ?? '',
      dateRangeEnd: maxDate ?? '',
    );
  }

  /// شرط صحة الفاتورة للتحليل: فاتورة فعلية، ليست مسودة، ليست ملغاة.
  static bool _isValid(InvoiceDoc d) {
    if (d.docType != DocType.invoice) return false;
    if (d.isDraft) return false;
    if (d.docStatus == DocStatus.cancelled) return false;
    return true;
  }

  /// تقرير فارغ (لا فواتير).
  static SalesPeakReport _emptyReport(DateTime? now) {
    return SalesPeakReport(
      totalCount: 0,
      totalSales: 0,
      totalCollected: 0,
      currency: '',
      mixedCurrencies: false,
      hourly: [
        for (var h = 0; h < 24; h++)
          HourBin(hour: h, count: 0, total: 0, collected: 0),
      ],
      daily: [
        for (var w = 1; w <= 7; w++)
          DayBin(weekday: w, count: 0, total: 0, collected: 0),
      ],
      peakHour: null,
      peakDay: null,
      quietHour: null,
      quietDay: null,
      insights: const ['لا توجد فواتير كافية للتحليل بعد.'],
      dateRangeStart: '',
      dateRangeEnd: '',
    );
  }

  /// يبني نصائح ذكية مبنية على البيانات.
  static List<String> _buildInsights({
    required int totalCount,
    required double totalSales,
    required HourBin? peakHour,
    required HourBin? quietHour,
    required DayBin? peakDay,
    required DayBin? quietDay,
    required bool mixedCurrencies,
    required String currency,
  }) {
    final out = <String>[];
    if (totalCount == 0) {
      out.add('لا توجد فواتير كافية للتحليل بعد.');
      return out;
    }

    // ذروة الساعة.
    if (peakHour != null && peakHour.count > 0) {
      final sharePct = totalSales > 0
          ? (peakHour.total / totalSales * 100).toStringAsFixed(1)
          : '0.0';
      out.add(
        'ساعة الذروة: ${_hourLabel(peakHour.hour)} — '
        '${peakHour.count} فاتورة بقيمة ${_fmt(peakHour.total)} $currency '
        '($sharePct% من إجمالي المبيعات).',
      );
      out.add(
        'وجّه موظفيك وعروضك لهذه الساعة، وتأكد من توفر المخزون والكاشير.',
      );
    }

    // الساعة الأهدأ.
    if (quietHour != null && quietHour.count > 0 && peakHour != null) {
      final ratio = quietHour.total > 0
          ? peakHour.total / quietHour.total
          : double.infinity;
      if (ratio > 3) {
        out.add(
          'الساعة ${_hourLabel(quietHour.hour)} هادئة جداً '
          '(${quietHour.count} فاتورة فقط) — فكّر في عروض تحفيزية أو '
          'تقليل التغطية فيها إن لم يكن هناك طلب.',
        );
      }
    }

    // ذروة اليوم.
    if (peakDay != null && peakDay.count > 0) {
      final sharePct = totalSales > 0
          ? (peakDay.total / totalSales * 100).toStringAsFixed(1)
          : '0.0';
      out.add(
        'يوم الذروة: ${peakDay.label} — '
        '${peakDay.count} فاتورة بقيمة ${_fmt(peakDay.total)} $currency '
        '($sharePct% من إجمالي المبيعات).',
      );
    }

    // اليوم الأهدأ.
    if (quietDay != null && quietDay.count > 0 && peakDay != null) {
      final ratio = quietDay.total > 0
          ? peakDay.total / quietDay.total
          : double.infinity;
      if (ratio > 2.5) {
        out.add(
          'يوم ${quietDay.label} أهدأ من ${peakDay.label} بـ ${ratio.toStringAsFixed(1)}x — '
          'وزّع الإجازات والصيانة على الأيام الهادئة.',
        );
      }
    }

    // تنبيه تعدد العملات.
    if (mixedCurrencies) {
      out.add(
        'توجد عملات متعددة في الفترة — التحليل أعلاه للعملة الأكثر '
        'استخداماً ($currency) فقط، ولا يجمع عبر العملات.',
      );
    }

    // متوسط قيمة الفاتورة.
    if (totalCount > 0 && totalSales > 0) {
      final avg = totalSales / totalCount;
      out.add(
        'متوسط قيمة الفاتورة: ${_fmt(avg)} $currency '
        'عبر $totalCount فاتورة.',
      );
    }

    return out;
  }

  /// تسمية الساعة بصيغة 12 ساعة عربية.
  static String _hourLabel(int hour) {
    if (hour == 0) return '12 منتصف الليل';
    if (hour < 12) return '$hour صباحاً';
    if (hour == 12) return '12 ظهراً';
    return '${hour - 12} مساءً';
  }

  /// تنسيق مبلغ: بلا فواصل عشرية زائدة.
  static String _fmt(double v) {
    if (v == v.truncateToDouble()) return v.truncate().toString();
    return v.toStringAsFixed(2);
  }
}
