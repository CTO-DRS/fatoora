/// محرك الذكاء التجاري المتقدم — توصيات استباقية + ربحية + توقعات + تسعير ديناميكي + RFM.
///
/// يكمّل [BusinessIntelligenceEngine] بـ 5 خوارزميات احترافية إضافية:
/// - **توصيات استباقية ذكية**: تنبيهات بناءً على الأنماط المكتشفة.
/// - **تحليل ربحية لكل صنف**: هامش الربح + اقتراحات التحسين.
/// - **توقعات المبيعات**: للأسبوع/الشهر القادم بناءً على الاتجاه.
/// - **تسعير ديناميكي**: تسعير حسب الطلب والموسم.
/// - **تحليل RFM**: Recency, Frequency, Monetary لتقسيم العملاء.
///
/// نقي بلا Flutter — قابل للاختبار بمعزل.
library;

import '../models/invoice.dart';
import '../models/invoice_item.dart';

// =========================================================================
// 1. التوصيات الاستباقية الذكية
// =========================================================================

/// نوع التوصية الاستباقية.
enum ProactiveAlertType {
  stockLow,
  stockEmpty,
  priceDrop,
  priceSpike,
  customerChurn,
  customerVIP,
  seasonalPeak,
  seasonalLow,
  overduePayment,
  unusedProduct,
}

extension ProactiveAlertTypeX on ProactiveAlertType {
  String get label => switch (this) {
    ProactiveAlertType.stockLow => 'مخزون منخفض',
    ProactiveAlertType.stockEmpty => 'نفاد المخزون',
    ProactiveAlertType.priceDrop => 'انخفاض سعر',
    ProactiveAlertType.priceSpike => 'ارتفاع سعر',
    ProactiveAlertType.customerChurn => 'خطر فقدان عميل',
    ProactiveAlertType.customerVIP => 'عميل VIP',
    ProactiveAlertType.seasonalPeak => 'ذروة موسمية',
    ProactiveAlertType.seasonalLow => 'ركود موسمي',
    ProactiveAlertType.overduePayment => 'دفعة متأخرة',
    ProactiveAlertType.unusedProduct => 'صنف راكد',
  };

  String get icon => switch (this) {
    ProactiveAlertType.stockLow => 'warning',
    ProactiveAlertType.stockEmpty => 'error',
    ProactiveAlertType.priceDrop => 'trending_down',
    ProactiveAlertType.priceSpike => 'trending_up',
    ProactiveAlertType.customerChurn => 'person_off',
    ProactiveAlertType.customerVIP => 'star',
    ProactiveAlertType.seasonalPeak => 'peak',
    ProactiveAlertType.seasonalLow => 'low',
    ProactiveAlertType.overduePayment => 'schedule',
    ProactiveAlertType.unusedProduct => 'inventory_2',
  };

  bool get isCritical => switch (this) {
    ProactiveAlertType.stockEmpty => true,
    ProactiveAlertType.customerChurn => true,
    ProactiveAlertType.overduePayment => true,
    _ => false,
  };
}

/// توصية استباقية واحدة.
class ProactiveAlert {
  const ProactiveAlert({
    required this.type,
    required this.title,
    required this.description,
    required this.priority,
    required this.actionLabel,
  });

  final ProactiveAlertType type;
  final String title;
  final String description;
  final int priority; // 1=حرج، 2=عالٍ، 3=متوسط، 4=منخفض
  final String actionLabel;
}

/// محرك التوصيات الاستباقية.
class ProactiveIntelligenceEngine {
  ProactiveIntelligenceEngine._();

  /// يبني قائمة توصيات استباقية من البيانات.
  static List<ProactiveAlert> build({
    required List<InvoiceDoc> docs,
    Map<int, double>? seasonal,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final alerts = <ProactiveAlert>[];

    // 1. خطر فقدان عملاء (آخر شراء > 45 يوماً).
    final lastPurchase = <String, DateTime>{};
    for (final d in docs) {
      if (d.docType != DocType.invoice || d.isDraft) continue;
      final name = d.clientName.trim();
      if (name.isEmpty) continue;
      if (!lastPurchase.containsKey(name) || d.date.isAfter(lastPurchase[name]!)) {
        lastPurchase[name] = d.date;
      }
    }
    for (final entry in lastPurchase.entries) {
      final daysSince = at.difference(entry.value).inDays;
      if (daysSince > 45) {
        alerts.add(ProactiveAlert(
          type: ProactiveAlertType.customerChurn,
          title: 'خطر فقدان العميل: ${entry.key}',
          description: 'لم يشترِ منذ $daysSince يوماً — تواصل لإعادة التنشيط.',
          priority: 1,
          actionLabel: 'تواصل مع العميل',
        ));
      }
    }

    // 2. ذروة/ركود موسمي.
    if (seasonal != null && seasonal.isNotEmpty) {
      final currentMonth = at.month;
      final avgMonthly = seasonal.values.reduce((a, b) => a + b) / seasonal.length;
      final currentVal = seasonal[currentMonth] ?? 0;
      if (currentVal > avgMonthly * 1.3) {
        alerts.add(ProactiveAlert(
          type: ProactiveAlertType.seasonalPeak,
          title: 'ذروة موسمية هذا الشهر',
          description: 'مبيعات هذا الشهر (${currentVal.toStringAsFixed(0)}) '
              'أعلى من المتوسط (${avgMonthly.toStringAsFixed(0)}) بـ 30%+.',
          priority: 2,
          actionLabel: 'جهّز المخزون',
        ));
      } else if (currentVal < avgMonthly * 0.7 && currentVal > 0) {
        alerts.add(ProactiveAlert(
          type: ProactiveAlertType.seasonalLow,
          title: 'ركود موسمي هذا الشهر',
          description: 'مبيعات هذا الشهر أقل من المتوسط بـ 30%+ — '
              'فكّر في عروض تحفيزية.',
          priority: 3,
          actionLabel: 'أنشئ عرضاً',
        ));
      }
    }

    // 3. أصناف راكدة (لم تُبَع منذ 60 يوماً).
    final lastSold = <String, DateTime>{};
    for (final d in docs) {
      if (d.docType != DocType.invoice || d.isDraft) continue;
      for (final item in d.items) {
        if (item.isEmpty) continue;
        final name = item.type.trim();
        if (name.isEmpty) continue;
        if (!lastSold.containsKey(name) || d.date.isAfter(lastSold[name]!)) {
          lastSold[name] = d.date;
        }
      }
    }
    for (final entry in lastSold.entries) {
      final daysSince = at.difference(entry.value).inDays;
      if (daysSince > 60) {
        alerts.add(ProactiveAlert(
          type: ProactiveAlertType.unusedProduct,
          title: 'صنف راكد: ${entry.key}',
          description: 'لم يُبَع منذ $daysSince يوماً — خصّم أو أعرض.',
          priority: 3,
          actionLabel: 'خصّم الصنف',
        ));
      }
    }

    // ترتيب بالأولوية.
    alerts.sort((a, b) => a.priority.compareTo(b.priority));
    return alerts;
  }
}

// =========================================================================
// 2. تحليل ربحية لكل صنف
// =========================================================================

/// ربحية صنف واحد.
class ProductProfitability {
  const ProductProfitability({
    required this.itemName,
    required this.revenue,
    required this.estimatedCost,
    required this.profit,
    required this.margin,
    required this.quantitySold,
    required this.suggestion,
    required this.suggestionType,
  });

  final String itemName;
  final double revenue;
  final double estimatedCost;
  final double profit;
  final double margin; // 0..1
  final double quantitySold;
  final String suggestion;
  final ProfitSuggestionType suggestionType;
}

enum ProfitSuggestionType {
  keepPrice,
  increasePrice,
  decreasePrice,
  discontinue,
  negotiateCost,
}

extension ProfitSuggestionTypeX on ProfitSuggestionType {
  String get label => switch (this) {
    ProfitSuggestionType.keepPrice => 'حافظ على السعر',
    ProfitSuggestionType.increasePrice => 'ارفع السعر',
    ProfitSuggestionType.decreasePrice => 'اخفض السعر',
    ProfitSuggestionType.discontinue => 'فكّر في إيقافه',
    ProfitSuggestionType.negotiateCost => 'فاوض على التكلفة',
  };
}

/// محرك تحليل الربحية.
class ProfitabilityAnalysisEngine {
  ProfitabilityAnalysisEngine._();

  /// يحلل ربحية كل صنف ويقترح تحسينات.
  ///
  /// [docs] كل المستندات. [costRatio] نسبة التكلفة التقديرية من السعر
  /// (افتراضي 0.7 = 70% تكلفة). يمكن تمرير خريطة تكاليف فعليه لكل صنف.
  static List<ProductProfitability> analyze({
    required List<InvoiceDoc> docs,
    double defaultCostRatio = 0.7,
    Map<String, double>? costPerItem,
  }) {
    final data = <String, _ProfitAccumulator>{};

    for (final doc in docs) {
      if (doc.docType != DocType.invoice || doc.isDraft) continue;
      if (doc.docStatus == DocStatus.cancelled) continue;
      for (final item in doc.items) {
        if (item.isEmpty) continue;
        final name = item.type.trim();
        if (name.isEmpty) continue;
        data.putIfAbsent(name, () => _ProfitAccumulator(name));
        data[name]!.add(item);
      }
    }

    final results = <ProductProfitability>[];
    for (final acc in data.values) {
      final costRatio = costPerItem != null && costPerItem.containsKey(acc.name)
          ? costPerItem[acc.name]! / acc.avgPrice
          : defaultCostRatio;
      final cost = acc.revenue * costRatio;
      final profit = acc.revenue - cost;
      final margin = acc.revenue > 0 ? profit / acc.revenue : 0.0;

      // الاقتراح.
      ProfitSuggestionType suggestionType;
      String suggestion;
      if (margin < 0) {
        suggestionType = ProfitSuggestionType.discontinue;
        suggestion = 'هامش سلبي — خسارة في كل بيع. فكّر في إيقافه أو رفع السعر.';
      } else if (margin < 0.15) {
        suggestionType = ProfitSuggestionType.increasePrice;
        suggestion = 'هامش منخفض (${(margin * 100).round()}%) — ارفع السعر لتحسين الربح.';
      } else if (margin > 0.5 && acc.quantity > 5) {
        suggestionType = ProfitSuggestionType.decreasePrice;
        suggestion = 'هامش مرتفع (${(margin * 100).round()}%) وكمية كبيرة — '
            'قد يستفيد من خفض السعر لزيادة المبيعات.';
      } else if (margin < 0.25) {
        suggestionType = ProfitSuggestionType.negotiateCost;
        suggestion = 'هامش متوسط (${(margin * 100).round()}%) — فاوض على التكلفة.';
      } else {
        suggestionType = ProfitSuggestionType.keepPrice;
        suggestion = 'هامش صحي (${(margin * 100).round()}%) — حافظ على السعر.';
      }

      results.add(ProductProfitability(
        itemName: acc.name,
        revenue: (acc.revenue * 100).round() / 100,
        estimatedCost: (cost * 100).round() / 100,
        profit: (profit * 100).round() / 100,
        margin: (margin * 100).round() / 100,
        quantitySold: acc.quantity,
        suggestion: suggestion,
        suggestionType: suggestionType,
      ));
    }

    results.sort((a, b) => b.profit.compareTo(a.profit));
    return results;
  }
}

class _ProfitAccumulator {
  _ProfitAccumulator(this.name);
  final String name;
  double revenue = 0;
  double quantity = 0;
  double _priceSum = 0;
  int _priceCount = 0;

  double get avgPrice => _priceCount > 0 ? _priceSum / _priceCount : 0;

  void add(InvoiceItem item) {
    final total = item.effectiveTotal;
    revenue += total;
    quantity += item.quantity ?? 0;
    if (item.unitPrice != null && item.unitPrice! > 0) {
      _priceSum += item.unitPrice!;
      _priceCount++;
    }
  }
}

// =========================================================================
// 3. توقعات المبيعات
// =========================================================================

/// توقعات المبيعات للفترة القادمة.
class SalesForecast {
  const SalesForecast({
    required this.period,
    required this.predictedRevenue,
    required this.predictedCount,
    required this.confidence,
    required this.trend,
    required this.trendPercentage,
    required this.basis,
  });

  final String period;
  final double predictedRevenue;
  final int predictedCount;
  final double confidence; // 0..1
  final ForecastTrend trend;
  final double trendPercentage; // نسبة التغير المتوقعة.
  final String basis;
}

enum ForecastTrend { up, down, stable }

extension ForecastTrendX on ForecastTrend {
  String get label => switch (this) {
    ForecastTrend.up => 'صاعد',
    ForecastTrend.down => 'هابط',
    ForecastTrend.stable => 'مستقر',
  };
}

/// محرك توقعات المبيعات.
class SalesForecastEngine {
  SalesForecastEngine._();

  /// يتنبأ بمبيعات الأسبوع القادم.
  static SalesForecast forecastNextWeek(
    List<InvoiceDoc> docs, {
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final thisWeekStart = at.subtract(Duration(days: at.weekday - 1));
    final lastWeekStart = thisWeekStart.subtract(const Duration(days: 7));

    final thisWeek = _filterByRange(docs, thisWeekStart, at);
    final lastWeek = _filterByRange(docs, lastWeekStart, thisWeekStart);

    final thisRevenue = _totalRevenue(thisWeek);
    final lastRevenue = _totalRevenue(lastWeek);

    return _buildForecast(
      period: 'الأسبوع القادم',
      current: thisRevenue,
      currentCount: thisWeek.length,
      previous: lastRevenue,
    );
  }

  /// يتنبأ بمبيعات الشهر القادم.
  static SalesForecast forecastNextMonth(
    List<InvoiceDoc> docs, {
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final thisMonthStart = DateTime(at.year, at.month, 1);
    final lastMonthStart = DateTime(at.year, at.month - 1, 1);

    final thisMonth = _filterByRange(docs, thisMonthStart, at);
    final lastMonth = _filterByRange(docs, lastMonthStart, thisMonthStart);

    final thisRevenue = _totalRevenue(thisMonth);
    final lastRevenue = _totalRevenue(lastMonth);

    return _buildForecast(
      period: 'الشهر القادم',
      current: thisRevenue,
      currentCount: thisMonth.length,
      previous: lastRevenue,
    );
  }

  static SalesForecast _buildForecast({
    required String period,
    required double current,
    required int currentCount,
    required double previous,
  }) {
    final changePct = previous > 0
        ? (current - previous) / previous
        : current > 0
            ? 1.0
            : 0.0;

    final trend = changePct > 0.05
        ? ForecastTrend.up
        : changePct < -0.05
            ? ForecastTrend.down
            : ForecastTrend.stable;

    // التوقع: الفترة الحالية × (1 + نسبة التغير).
    final predicted = current > 0
        ? current * (1 + changePct)
        : previous;
    final predictedCount = currentCount > 0
        ? (currentCount * (1 + changePct)).round()
        : 0;

    final confidence = (currentCount / 10).clamp(0.0, 1.0);

    return SalesForecast(
      period: period,
      predictedRevenue: (predicted * 100).round() / 100,
      predictedCount: predictedCount,
      confidence: confidence,
      trend: trend,
      trendPercentage: (changePct * 100).round() / 100,
      basis: 'بناءً على مقارنة الفترة الحالية بالسابقة '
          '($currentCount فاتورة).',
    );
  }

  static List<InvoiceDoc> _filterByRange(
    List<InvoiceDoc> docs,
    DateTime from,
    DateTime to,
  ) {
    return docs.where((d) {
      if (d.docType != DocType.invoice || d.isDraft) return false;
      return !d.date.isBefore(from) && d.date.isBefore(to);
    }).toList();
  }

  static double _totalRevenue(List<InvoiceDoc> docs) {
    return docs.fold(0.0, (s, d) => s + d.grandTotal);
  }
}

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
  });

  final String itemName;
  final double currentPrice;
  final double recommendedPrice;
  final DemandLevel demandLevel;
  final double seasonalFactor; // >1=موسم ذروة، <1=ركود، 1=عادي
  final String reason;
  final String expectedImpact;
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
class DynamicPricingEngine {
  DynamicPricingEngine._();

  /// يوصي بأسعار ديناميكية لكل صنف بناءً على الطلب والموسم.
  ///
  /// [docs] كل المستندات. [seasonal] خريطة الأنماط الموسمية.
  /// [currentMonth] الشهر الحالي (1-12).
  static List<DynamicPriceRecommendation> recommend({
    required List<InvoiceDoc> docs,
    Map<int, double>? seasonal,
    int? currentMonth,
  }) {
    final month = currentMonth ?? DateTime.now().month;
    final avgMonthly = seasonal != null && seasonal.isNotEmpty
        ? seasonal.values.reduce((a, b) => a + b) / seasonal.length
        : 0.0;
    final seasonalFactor = seasonal != null && seasonal.containsKey(month) && avgMonthly > 0
        ? seasonal[month]! / avgMonthly
        : 1.0;

    // تجميع بيانات كل صنف.
    final items = <String, _ItemDemand>{};
    for (final doc in docs) {
      if (doc.docType != DocType.invoice || doc.isDraft) continue;
      for (final item in doc.items) {
        if (item.isEmpty || item.unitPrice == null || item.unitPrice! <= 0) continue;
        final name = item.type.trim();
        if (name.isEmpty) continue;
        items.putIfAbsent(name, () => _ItemDemand(name));
        items[name]!.add(item.unitPrice!, item.quantity ?? 1);
      }
    }

    final results = <DynamicPriceRecommendation>[];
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
        impact = 'زيادة المبيعات المتوقعة: ${((1 - adjustment) * 100).round()}%';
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

      results.add(DynamicPriceRecommendation(
        itemName: item.name,
        currentPrice: (item.avgPrice * 100).round() / 100,
        recommendedPrice: (recommended * 100).round() / 100,
        demandLevel: demand,
        seasonalFactor: (seasonalFactor * 100).round() / 100,
        reason: reason,
        expectedImpact: impact,
      ));
    }

    results.sort((a, b) => b.demandLevel.index.compareTo(a.demandLevel.index));
    return results;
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

// =========================================================================
// 5. تحليل RFM للعملاء
// =========================================================================

/// شريحة RFM للعميل.
enum RFMSegment {
  champions,
  loyal,
  potentialLoyalist,
  recentCustomers,
  promising,
  needingAttention,
  aboutToSleep,
  atRisk,
  cantLoseThem,
  hibernating,
  lost,
}

extension RFMSegmentX on RFMSegment {
  String get label => switch (this) {
    RFMSegment.champions => 'أبطال',
    RFMSegment.loyal => 'أوفياء',
    RFMSegment.potentialLoyalist => 'عملاء أوفياء محتملون',
    RFMSegment.recentCustomers => 'عملاء جدد',
    RFMSegment.promising => 'واعدون',
    RFMSegment.needingAttention => 'يحتاجون اهتماماً',
    RFMSegment.aboutToSleep => 'على وشك النوم',
    RFMSegment.atRisk => 'في خطر',
    RFMSegment.cantLoseThem => 'لا يمكن خسارتهم',
    RFMSegment.hibernating => 'خاملون',
    RFMSegment.lost => 'مفقودون',
  };

  String get recommendation => switch (this) {
    RFMSegment.champions => 'كافئهم — عروض VIP ومنتجات حصرية.',
    RFMSegment.loyal => 'حافظ على التواصل — نقاط ولاء وكوبونات.',
    RFMSegment.potentialLoyalist => 'شجّع التكرار — عضوية ولاء وعروض تجريبية.',
    RFMSegment.recentCustomers => 'تابع بهم — رسائل ترحيب وعروض أولى.',
    RFMSegment.promising => 'غذّ العلاقة — تذكيرات وعروض مخصصة.',
    RFMSegment.needingAttention => 'استعد الاهتمام — عروض خاصة واتصال شخصي.',
    RFMSegment.aboutToSleep => 'أيقظهم — خصومات محدودة الوقت.',
    RFMSegment.atRisk => 'أنقذهم — عروض قوية واعتذار إن لزم.',
    RFMSegment.cantLoseThem => 'استعدهم فوراً — مكالمات وعروض استثنائية.',
    RFMSegment.hibernating => 'أعد التنشيط — حملة بريدية وخصومات كبيرة.',
    RFMSegment.lost => 'تجاهل أو حاول استعادتهم بحملة شاملة.',
  };

  String get color => switch (this) {
    RFMSegment.champions => '#12B886',
    RFMSegment.loyal => '#0F766E',
    RFMSegment.potentialLoyalist => '#22C55E',
    RFMSegment.recentCustomers => '#3B82F6',
    RFMSegment.promising => '#6366F1',
    RFMSegment.needingAttention => '#F59E0B',
    RFMSegment.aboutToSleep => '#F97316',
    RFMSegment.atRisk => '#EF4444',
    RFMSegment.cantLoseThem => '#DC2626',
    RFMSegment.hibernating => '#6B7280',
    RFMSegment.lost => '#9CA3AF',
  };
}

/// تحليل RFM لعميل واحد.
class CustomerRFM {
  const CustomerRFM({
    required this.customerName,
    required this.recency,
    required this.frequency,
    required this.monetary,
    required this.rScore,
    required this.fScore,
    required this.mScore,
    required this.segment,
    required this.recommendation,
  });

  final String customerName;
  final int recency; // أيام منذ آخر شراء.
  final int frequency; // عدد المشتريات.
  final double monetary; // إجمالي الإنفاق.
  final int rScore; // 1-5
  final int fScore; // 1-5
  final int mScore; // 1-5
  final RFMSegment segment;
  final String recommendation;
}

/// محرك تحليل RFM.
class RFMAnalysisEngine {
  RFMAnalysisEngine._();

  /// يحلل كل العملاء بـ RFM ويصنّفهم لشرائح.
  static List<CustomerRFM> analyze({
    required List<InvoiceDoc> docs,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final stats = <String, _RFMAccumulator>{};

    for (final doc in docs) {
      if (doc.docType != DocType.invoice || doc.isDraft) continue;
      if (doc.docStatus == DocStatus.cancelled) continue;
      final name = doc.clientName.trim();
      if (name.isEmpty) continue;
      stats.putIfAbsent(name, () => _RFMAccumulator(name));
      stats[name]!.add(doc.grandTotal, doc.date);
    }

    if (stats.isEmpty) return const [];

    // حساب الإحصائيات للتقسيم.
    final recencies = stats.values.map((s) => at.difference(s.lastDate).inDays).toList()..sort();
    final frequencies = stats.values.map((s) => s.count).toList()..sort();
    final monetaries = stats.values.map((s) => s.total).toList()..sort();

    final results = <CustomerRFM>[];
    for (final s in stats.values) {
      final recency = at.difference(s.lastDate).inDays;
      final frequency = s.count;
      final monetary = s.total;

      // درجات 1-5 بناءً على الربيع (quintiles).
      final rScore = _scoreInt(recency, recencies, lowerIsBetter: true);
      final fScore = _scoreInt(frequency, frequencies, lowerIsBetter: false);
      final mScore = _scoreDouble(monetary, monetaries, lowerIsBetter: false);

      final segment = _classify(rScore, fScore, mScore);

      results.add(CustomerRFM(
        customerName: s.name,
        recency: recency,
        frequency: frequency,
        monetary: (monetary * 100).round() / 100,
        rScore: rScore,
        fScore: fScore,
        mScore: mScore,
        segment: segment,
        recommendation: segment.recommendation,
      ));
    }

    // ترتيب: الأبطال أولاً.
    results.sort((a, b) => _segmentPriority(a.segment).compareTo(_segmentPriority(b.segment)));
    return results;
  }

  /// يحسب درجة 1-5 بناءً على الموضع في القائمة المرتبة (int).
  static int _scoreInt(int value, List<int> sorted, {required bool lowerIsBetter}) {
    if (sorted.isEmpty) return 3;
    final n = sorted.length;
    var pos = 0;
    for (final v in sorted) {
      if (lowerIsBetter) {
        if (v <= value) pos++;
      } else {
        if (v >= value) pos++;
      }
    }
    return ((pos / n) * 5).ceil().clamp(1, 5);
  }

  /// يحسب درجة 1-5 بناءً على الموضع في القائمة المرتبة (double).
  static int _scoreDouble(double value, List<double> sorted, {required bool lowerIsBetter}) {
    if (sorted.isEmpty) return 3;
    final n = sorted.length;
    var pos = 0;
    for (final v in sorted) {
      if (lowerIsBetter) {
        if (v <= value) pos++;
      } else {
        if (v >= value) pos++;
      }
    }
    return ((pos / n) * 5).ceil().clamp(1, 5);
  }

  /// يصنّف العميل لشريحة RFM بناءً على الدرجات.
  static RFMSegment _classify(int r, int f, int m) {
    // أبسط تقسيم: R و F و M كلها ≥ 4 = champions.
    if (r >= 4 && f >= 4 && m >= 4) return RFMSegment.champions;
    if (r >= 4 && f >= 3) return RFMSegment.loyal;
    if (r >= 4 && f >= 2) return RFMSegment.potentialLoyalist;
    if (r >= 4) return RFMSegment.recentCustomers;
    if (r >= 3 && f >= 3) return RFMSegment.promising;
    if (r >= 3) return RFMSegment.needingAttention;
    if (r >= 2 && f >= 2) return RFMSegment.aboutToSleep;
    if (r == 2) return RFMSegment.atRisk;
    if (f >= 4 || m >= 4) return RFMSegment.cantLoseThem;
    if (f >= 2) return RFMSegment.hibernating;
    return RFMSegment.lost;
  }

  /// أولوية الشريحة (للترتيب).
  static int _segmentPriority(RFMSegment s) => switch (s) {
    RFMSegment.champions => 1,
    RFMSegment.loyal => 2,
    RFMSegment.potentialLoyalist => 3,
    RFMSegment.recentCustomers => 4,
    RFMSegment.promising => 5,
    RFMSegment.needingAttention => 6,
    RFMSegment.aboutToSleep => 7,
    RFMSegment.atRisk => 8,
    RFMSegment.cantLoseThem => 9,
    RFMSegment.hibernating => 10,
    RFMSegment.lost => 11,
  };
}

class _RFMAccumulator {
  _RFMAccumulator(this.name);
  final String name;
  double total = 0;
  int count = 0;
  DateTime lastDate = DateTime(2000);
  DateTime firstDate = DateTime.now();

  void add(double amount, DateTime date) {
    total += amount;
    count++;
    if (date.isAfter(lastDate)) lastDate = date;
    if (date.isBefore(firstDate)) firstDate = date;
  }
}
