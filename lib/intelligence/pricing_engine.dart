/// محرك التسعير الذكي (تحليل الأسعار التاريخية) — إضافة 2.3.
///
/// يقرأ كل الأسعار الفعلية المباعة لكل صنف من الفواتير ويستنتج:
/// - السعر الأخير مقابل المتوسط والحد الأدنى (انخفاض سعر / تخفيض لا مبرر له).
/// - تشتت الأسعار (بيع نفس الصنف بأسعار متباعدة دون سبب واضح).
/// - اقتراح تقريب نفسي (نهايات .99) عند وجود سعر «متكسر».
/// - اتجاه السعر عبر آخر ثلاث صفقات (ارتفاع/انخفاض).
///
/// نقي بلا Flutter — قابل للاختبار مباشرة.
library;

import '../models/invoice.dart';
import 'currency_partition.dart';
import 'math_utils.dart';
import 'models.dart';
import 'text_utils.dart';

/// نوع توصية السعر.
enum PriceAction {
  underPriced,
  driftingDown,
  driftingUp,
  psychRounding,
  volatile,
  stable,
}

extension PriceActionX on PriceAction {
  /// التسمية المعروضة.
  String get label {
    switch (this) {
      case PriceAction.underPriced:
        return 'سعر أقل من المعتاد';
      case PriceAction.driftingDown:
        return 'اتجاه هابط للسعر';
      case PriceAction.driftingUp:
        return 'اتجاه صاعد للسعر';
      case PriceAction.psychRounding:
        return 'اقتراح تقريب نفسي';
      case PriceAction.volatile:
        return 'أسعار غير متسقة';
      case PriceAction.stable:
        return 'سعر مستقر';
    }
  }

  /// مفتاح الشدة للواجهة.
  String get severityKey {
    switch (this) {
      case PriceAction.underPriced:
        return 'warning';
      case PriceAction.driftingDown:
        return 'warning';
      case PriceAction.volatile:
        return 'warning';
      case PriceAction.driftingUp:
        return 'info';
      case PriceAction.psychRounding:
        return 'info';
      case PriceAction.stable:
        return 'success';
    }
  }
}

/// توصية سعرية لصنف واحد.
class PriceInsight {
  const PriceInsight({
    required this.label,
    required this.key,
    required this.action,
    required this.minPrice,
    required this.avgPrice,
    required this.lastPrice,
    required this.suggestedPrice,
    required this.salesCount,
    required this.dispersion,
    required this.hint,
  });

  final String label;

  /// المفتاح المطبع.
  final String key;
  final PriceAction action;

  /// أدنى سعر مباع.
  final double minPrice;

  /// متوسط السعر المباع.
  final double avgPrice;

  /// آخر سعر بيع.
  final double lastPrice;

  /// السعر المقترح (قد يساوي آخر سعر إن كان مستقراً).
  final double suggestedPrice;

  /// عدد مرات البيع المسجلة.
  final int salesCount;

  /// معامل التشتت (انحراف/متوسط).
  final double dispersion;

  /// جملة عربية جاهزة للعرض.
  final String hint;
}

/// تقرير التسعير.
class PricingReport {
  const PricingReport({required this.items, required this.watchedCount});

  /// التوصيات مرتبة: الأهم أولاً.
  final List<PriceInsight> items;

  /// عدد الأصناف التي لديها توصية فعلية.
  final int watchedCount;

  bool get isEmpty => items.isEmpty;

  bool get hasAlerts => items.any((i) => i.action != PriceAction.stable);
}

/// محرك التسعير (دوال ثابتة بلا حالة).
class PricingEngine {
  PricingEngine._();

  /// تحليل الأسعار من الفواتير.
  static PricingReport analyze(List<InvoiceDoc> docs) {
    final invoices =
        docs
            .where(
              (d) =>
                  d.docType == DocType.invoice &&
                  !d.isDraft &&
                  d.docStatus != DocStatus.cancelled,
            )
            .toList()
          ..sort((a, b) => a.date.compareTo(b.date));

    // أسعار كل صنف بالترتيب الزمني (سعر الفردي فقط للتجانس).
    final pricesByKey = <String, List<double>>{};
    final labelsByKey = <String, String>{};

    for (final inv in invoices) {
      for (final line in inv.items) {
        final label = line.type.trim();
        final price = line.unitPrice;
        final qty = line.quantity;
        if (label.isEmpty || price == null || qty == null) continue;
        if (price <= 0 || qty <= 0) continue;
        final key = normalizeArabic(label);
        pricesByKey.putIfAbsent(key, () => <double>[]).add(price);
        labelsByKey[key] ??= label;
      }
    }

    final out = <PriceInsight>[];
    for (final entry in pricesByKey.entries) {
      final key = entry.key;
      final prices = entry.value;
      if (prices.length < 2) continue; // لا يوجد مقارنة تاريخية

      final avg = meanOf(prices);
      final stdDev = stdDevOf(prices);
      final min = prices.fold<double>(prices.first, (m, p) => p < m ? p : m);
      final last = prices.last;
      final prev = prices[prices.length - 2];
      final dispersion = avg > 0 ? stdDev / avg : 0.0;

      var action = PriceAction.stable;
      var suggested = last;
      var hint =
          'آخر ${prices.length} مبيعات بمتوسط ${money(avg)} — السعر '
          'مستقر، استمر على ${money(last)}.';

      if (dispersion > 0.18) {
        action = PriceAction.volatile;
        hint =
            'تفرّق واضح في الأسعار (${money(min)} إلى ${money(last)}) '
            'لمبيعات متشابهة — وحّد جدول أسعار أو مبرر التفريق بالكمية.';
      }

      if (last < avg * 0.85 && prices.length >= 2) {
        action = PriceAction.underPriced;
        suggested = avg;
        hint =
            'آخر سعر ${money(last)} أدنى من متوسطك ${money(avg)} '
            'بأكثر من 15% — راجع الهامش قبل اعتماد هذا السعر مجدداً.';
      } else if (last < prev * 0.9) {
        action = PriceAction.driftingDown;
        hint =
            'السعر ينزلق: ${money(prev)} ثم ${money(last)}. '
            'تأكد أن الانخفاض مقصود ولا يأكل الهامش.';
      } else if (last > prev * 1.12 && last > avg * 1.1) {
        action = PriceAction.driftingUp;
        hint =
            'السعر يصعد: ${money(prev)} ثم ${money(last)}. '
            'أبلغ عملاءك المنتظمين قبل التمديد التالي.';
      }

      // اقتراح تقريب نفسي عند سعر «متكسر» وهامش تقريب معقول.
      final psych = _psychRound(last);
      if (action == PriceAction.stable &&
          psych != null &&
          psych > last &&
          (psych - last) <= last * 0.06) {
        action = PriceAction.psychRounding;
        suggested = psych;
        hint =
            'جرب ${money(psych)} بدلاً من ${money(last)} — النهاية '
            'الجميلة ترفع الاستقبال دون تأثير ملموس على الطلب.';
      }

      out.add(
        PriceInsight(
          label: labelsByKey[key] ?? key,
          key: key,
          action: action,
          minPrice: min,
          avgPrice: avg,
          lastPrice: last,
          suggestedPrice: suggested,
          salesCount: prices.length,
          dispersion: dispersion,
          hint: hint,
        ),
      );
    }

    // الترتيب: التحذيرات أولاً (أقل سعر/انخفاض) ثم التشتت ثم البقية.
    int rank(PriceInsight p) {
      switch (p.action) {
        case PriceAction.underPriced:
          return 0;
        case PriceAction.driftingDown:
          return 1;
        case PriceAction.volatile:
          return 2;
        case PriceAction.psychRounding:
          return 3;
        case PriceAction.driftingUp:
          return 4;
        case PriceAction.stable:
          return 5;
      }
    }

    out.sort((a, b) => rank(a).compareTo(rank(b)));

    var watched = 0;
    for (final p in out) {
      if (p.action != PriceAction.stable) watched++;
    }

    return PricingReport(items: out, watchedCount: watched);
  }

  /// اقتراح تقريب نفسي: أقرب نهاية .99 فوق السعر إن كان التقريب
  /// منطقياً، أو نفسه إن كان السعر جميلاً بالفعل؛ null إن لا شيء.
  static double? _psychRound(double v) {
    if (v <= 0 || !v.isFinite) return null;
    final frac = v - v.floorToDouble();
    if (frac >= 0.95) return null; // قريب من .99 أصلاً
    final candidate = v.floorToDouble() + 0.99;
    if (candidate <= v) return null;
    return (candidate * 100).roundToDouble() / 100;
  }

  /// رؤى تلقائية من التقرير.
  static List<Insight> buildInsights(PricingReport? report) {
    if (report == null || report.isEmpty) return const <Insight>[];
    final out = <Insight>[];
    for (final p in report.items) {
      if (p.action == PriceAction.underPriced) {
        out.add(
          Insight(
            id: 'price_${p.key}',
            severity: InsightSeverity.warning,
            title: 'سعر ${p.label} أدنى من متوسطه',
            body: p.hint,
            icon: 'sell',
          ),
        );
        if (out.length >= 2) break;
      }
    }
    return out;
  }
}

// =========================================================================
// توحيد مجال التسعير (المرحلة 2): محرك التسعير الديناميكي كان مدفوناً
// داخل محرك الذكاء التجاري المتقدم — نُقل إلى هنا ليكون هذا الملف
// الموديول القياسي الوحيد لمجال التسعير (تحليل تاريخي + تسعير ديناميكي).
// =========================================================================
// =========================================================================
// 4. التسعير الديناميكي
// =========================================================================

/// توصية تسعير ديناميكي لصنف.
class DynamicPriceRecommendation {
  const DynamicPriceRecommendation({
    required this.itemName,
    required this.currentPrice,
    required this.recommendedPrice,
    required this.demandLevel,
    required this.seasonalFactor,
    required this.reason,
    required this.expectedImpact,
    this.currency = '',
  });

  final String itemName;
  final double currentPrice;
  final double recommendedPrice;
  final DemandLevel demandLevel;
  final double seasonalFactor; // >1=موسم ذروة، <1=ركود، 1=عادي
  final String reason;
  final String expectedImpact;

  /// عملة المجموعة التي حُسبت هذه التوصية داخلها (تجزئة المرحلة 2).
  final String currency;

  /// لاحقة العملة للعرض في الواجهات.
  String get currencySuffix => currencyLabel(currency);
}

enum DemandLevel { low, medium, high, veryHigh }

extension DemandLevelX on DemandLevel {
  String get label => switch (this) {
    DemandLevel.low => 'منخفض',
    DemandLevel.medium => 'متوسط',
    DemandLevel.high => 'مرتفع',
    DemandLevel.veryHigh => 'مرتفع جداً',
  };
}

/// محرك التسعير الديناميكي.
///
/// تجزئة المرحلة 2: التوصيات تُحسب داخل عملة واحدة حصراً، والموسمية
/// عند عدم تمريرها تُستنتج من مستندات العملة نفسها فقط.
class DynamicPricingEngine {
  DynamicPricingEngine._();

  /// يوصي بأسعار ديناميكية لكل صنف بناءً على الطلب والموسم.
  ///
  /// [docs] كل المستندات. [seasonal] خريطة الأنماط الموسمية (اختياري —
  /// تُطبّق على كل مجموعة عملة). [currentMonth] الشهر الحالي (1-12).
  /// عند إغفال [seasonal] تُستنتج الموسمية من مستندات كل عملة على حدة.
  static List<DynamicPriceRecommendation> recommend({
    required List<InvoiceDoc> docs,
    Map<int, double>? seasonal,
    int? currentMonth,
  }) {
    final month = currentMonth ?? DateTime.now().month;
    final results = <DynamicPriceRecommendation>[];

    for (final entry in partitionByCurrency(docs).entries) {
      _recommendSingleCurrency(
        docs: entry.value,
        currency: entry.key,
        seasonal: seasonal,
        month: month,
        sink: results,
      );
    }

    results.sort((a, b) => b.demandLevel.index.compareTo(a.demandLevel.index));
    return results;
  }

  static void _recommendSingleCurrency({
    required List<InvoiceDoc> docs,
    required String currency,
    required Map<int, double>? seasonal,
    required int month,
    required List<DynamicPriceRecommendation> sink,
  }) {
    final seasonalFactor = seasonal != null && seasonal.isNotEmpty
        ? _seasonalFactorFromMap(seasonal, month)
        : _internalSeasonalFactor(docs, month);

    // تجميع بيانات كل صنف.
    final items = <String, _ItemDemand>{};
    for (final doc in docs) {
      if (doc.docType != DocType.invoice || doc.isDraft) continue;
      for (final item in doc.items) {
        if (item.isEmpty || item.unitPrice == null || item.unitPrice! <= 0)
          continue;
        final name = item.type.trim();
        if (name.isEmpty) continue;
        items.putIfAbsent(name, () => _ItemDemand(name));
        items[name]!.add(item.unitPrice!, item.quantity ?? 1);
      }
    }

    for (final item in items.values) {
      if (item.saleCount < 2) continue;

      // مستوى الطلب بناءً على عدد مرات البيع.
      DemandLevel demand;
      if (item.saleCount >= 20) {
        demand = DemandLevel.veryHigh;
      } else if (item.saleCount >= 10) {
        demand = DemandLevel.high;
      } else if (item.saleCount >= 5) {
        demand = DemandLevel.medium;
      } else {
        demand = DemandLevel.low;
      }

      // التسعير: اضبط السعر حسب الطلب × الموسم.
      var adjustment = 1.0;
      String reason;
      String impact;

      if (demand == DemandLevel.veryHigh && seasonalFactor > 1.1) {
        // طلب عالٍ جداً + موسم ذروة → ارفع السعر.
        adjustment = 1.05 + (seasonalFactor - 1) * 0.3;
        reason = 'طلب مرتفع جداً في موسم ذروة — ارفع السعر.';
        impact = 'زيادة الربح المتوقعة: ${(adjustment * 100 - 100).round()}%';
      } else if (demand == DemandLevel.low && seasonalFactor < 0.9) {
        // طلب منخفض + ركود → اخفض السعر.
        adjustment = 0.95 - (1 - seasonalFactor) * 0.2;
        reason = 'طلب منخفض في ركود موسمي — اخفض السعر لتحفيز البيع.';
        impact =
            'زيادة المبيعات المتوقعة: ${((1 - adjustment) * 100).round()}%';
      } else if (demand == DemandLevel.high) {
        adjustment = 1.02;
        reason = 'طلب مرتفع — يمكن رفع السعر قليلاً.';
        impact = 'زيادة الربح المتوقعة: 2%';
      } else if (demand == DemandLevel.low) {
        adjustment = 0.98;
        reason = 'طلب منخفض — تخفيض طفيف قد يحفز البيع.';
        impact = 'زيادة المبيعات المتوقعة: 2%';
      } else {
        adjustment = 1.0;
        reason = 'طلب متوسط — السعر الحالي مناسب.';
        impact = 'لا تغيير متوقع';
      }

      final recommended = item.avgPrice * adjustment;

      sink.add(
        DynamicPriceRecommendation(
          itemName: item.name,
          currentPrice: (item.avgPrice * 100).round() / 100,
          recommendedPrice: (recommended * 100).round() / 100,
          demandLevel: demand,
          seasonalFactor: (seasonalFactor * 100).round() / 100,
          reason: reason,
          expectedImpact: impact,
          currency: currency,
        ),
      );
    }
  }

  /// معامل الموسمية من خريطة ممرَّرة (الواجهة التراثية):
  /// متوسط شهر [month] ÷ متوسط قيم الخريطة.
  static double _seasonalFactorFromMap(Map<int, double> seasonal, int month) {
    final avgMonthly =
        seasonal.values.reduce((a, b) => a + b) / seasonal.length;
    if (avgMonthly <= 0) return 1.0;
    if (!seasonal.containsKey(month)) return 1.0;
    return seasonal[month]! / avgMonthly;
  }

  /// استنتاج الموسمية داخلياً من مستندات عملة واحدة (تجزئة المرحلة 2):
  /// متوسط مبيعات الشهر الحالي ÷ متوسط متوسطات الأشهر — و1.0 عندما
  /// لا توجد بيانات كافية (أقل من شهرين) للقياس.
  static double _internalSeasonalFactor(List<InvoiceDoc> docs, int month) {
    final monthlyTotals = <int, List<double>>{};
    for (final doc in docs) {
      if (doc.docType != DocType.invoice || doc.isDraft) continue;
      monthlyTotals.putIfAbsent(doc.date.month, () => []).add(doc.grandTotal);
    }
    if (monthlyTotals.length < 2) return 1.0; // لا موسمية قابلة للقياس.

    final monthAverages = <int, double>{};
    for (final entry in monthlyTotals.entries) {
      monthAverages[entry.key] =
          entry.value.reduce((a, b) => a + b) / entry.value.length;
    }
    final avgOfAverages =
        monthAverages.values.reduce((a, b) => a + b) / monthAverages.length;
    if (avgOfAverages <= 0) return 1.0;
    final current = monthAverages[month];
    if (current == null) return 1.0;
    return current / avgOfAverages;
  }
}

class _ItemDemand {
  _ItemDemand(this.name);
  final String name;
  double _priceSum = 0;
  int _priceCount = 0;
  int saleCount = 0;

  double get avgPrice => _priceCount > 0 ? _priceSum / _priceCount : 0;

  void add(double price, double qty) {
    _priceSum += price;
    _priceCount++;
    saleCount++;
  }
}
