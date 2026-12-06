/// محرك الذكاء التجاري المتقدم — توصيات استباقية + ربحية + توقعات + RFM.
///
/// يكمّل [BusinessIntelligenceEngine] بـ 4 خوارزميات احترافية:
/// - **توصيات استباقية ذكية**: تنبيهات بناءً على الأنماط المكتشفة.
/// - **تحليل ربحية لكل صنف**: هامش الربح + اقتراحات التحسين.
/// - **توقعات المبيعات**: للأسبوع/الشهر القادم بناءً على الاتجاه.
/// - **تحليل RFM**: Recency, Frequency, Monetary لتقسيم العملاء.
///
/// التسعير الديناميكي (محرك + أنواعه) نُقل في المرحلة 2 إلى
/// `pricing_engine.dart` ليكون مجال التسعير بموديول واحد،
/// ويُعاد تصديره من هنا للتوافق الخلفي مع مستخدمي هذه المكتبة.
///
/// نقي بلا Flutter — قابل للاختبار بمعزل.
library;

import '../models/invoice.dart';
import '../models/invoice_item.dart';
import 'currency_partition.dart';

export 'pricing_engine.dart'
    show
        DynamicPriceRecommendation,
        DemandLevel,
        DemandLevelX,
        DynamicPricingEngine;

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
      if (!lastPurchase.containsKey(name) ||
          d.date.isAfter(lastPurchase[name]!)) {
        lastPurchase[name] = d.date;
      }
    }
    for (final entry in lastPurchase.entries) {
      final daysSince = at.difference(entry.value).inDays;
      if (daysSince > 45) {
        alerts.add(
          ProactiveAlert(
            type: ProactiveAlertType.customerChurn,
            title: 'خطر فقدان العميل: ${entry.key}',
            description:
                'لم يشترِ منذ $daysSince يوماً — تواصل لإعادة التنشيط.',
            priority: 1,
            actionLabel: 'تواصل مع العميل',
          ),
        );
      }
    }

    // 2. ذروة/ركود موسمي.
    if (seasonal != null && seasonal.isNotEmpty) {
      final currentMonth = at.month;
      final avgMonthly =
          seasonal.values.reduce((a, b) => a + b) / seasonal.length;
      final currentVal = seasonal[currentMonth] ?? 0;
      if (currentVal > avgMonthly * 1.3) {
        alerts.add(
          ProactiveAlert(
            type: ProactiveAlertType.seasonalPeak,
            title: 'ذروة موسمية هذا الشهر',
            description:
                'مبيعات هذا الشهر (${currentVal.toStringAsFixed(0)}) '
                'أعلى من المتوسط (${avgMonthly.toStringAsFixed(0)}) بـ 30%+.',
            priority: 2,
            actionLabel: 'جهّز المخزون',
          ),
        );
      } else if (currentVal < avgMonthly * 0.7 && currentVal > 0) {
        alerts.add(
          ProactiveAlert(
            type: ProactiveAlertType.seasonalLow,
            title: 'ركود موسمي هذا الشهر',
            description:
                'مبيعات هذا الشهر أقل من المتوسط بـ 30%+ — '
                'فكّر في عروض تحفيزية.',
            priority: 3,
            actionLabel: 'أنشئ عرضاً',
          ),
        );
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
        alerts.add(
          ProactiveAlert(
            type: ProactiveAlertType.unusedProduct,
            title: 'صنف راكد: ${entry.key}',
            description: 'لم يُبَع منذ $daysSince يوماً — خصّم أو أعرض.',
            priority: 3,
            actionLabel: 'خصّم الصنف',
          ),
        );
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
        suggestion =
            'هامش سلبي — خسارة في كل بيع. فكّر في إيقافه أو رفع السعر.';
      } else if (margin < 0.15) {
        suggestionType = ProfitSuggestionType.increasePrice;
        suggestion =
            'هامش منخفض (${(margin * 100).round()}%) — ارفع السعر لتحسين الربح.';
      } else if (margin > 0.5 && acc.quantity > 5) {
        suggestionType = ProfitSuggestionType.decreasePrice;
        suggestion =
            'هامش مرتفع (${(margin * 100).round()}%) وكمية كبيرة — '
            'قد يستفيد من خفض السعر لزيادة المبيعات.';
      } else if (margin < 0.25) {
        suggestionType = ProfitSuggestionType.negotiateCost;
        suggestion =
            'هامش متوسط (${(margin * 100).round()}%) — فاوض على التكلفة.';
      } else {
        suggestionType = ProfitSuggestionType.keepPrice;
        suggestion = 'هامش صحي (${(margin * 100).round()}%) — حافظ على السعر.';
      }

      results.add(
        ProductProfitability(
          itemName: acc.name,
          revenue: (acc.revenue * 100).round() / 100,
          estimatedCost: (cost * 100).round() / 100,
          profit: (profit * 100).round() / 100,
          margin: (margin * 100).round() / 100,
          quantitySold: acc.quantity,
          suggestion: suggestion,
          suggestionType: suggestionType,
        ),
      );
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
    this.currency = '',
  });

  final String period;
  final double predictedRevenue;
  final int predictedCount;
  final double confidence; // 0..1
  final ForecastTrend trend;
  final double trendPercentage; // نسبة التغير المتوقعة.
  final String basis;

  /// عملة المجموعة التي حُسب هذا التوقع داخلها (تجزئة المرحلة 2).
  /// كل المبالغ هنا بعملة واحدة حصراً.
  final String currency;

  /// لاحقة العملة للعرض في الواجهات.
  String get currencySuffix => currencyLabel(currency);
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
///
/// تجزئة المرحلة 2: كل توقع يُحسب داخل عملة واحدة حصراً. الواجهات
/// التفصيلية `forecastNextWeekByCurrency`/`forecastNextMonthByCurrency`
/// تعيد توقعاً لكل عملة؛ الواجهات القديمة تعيد توقع العملة المسيطرة
/// (سلوك التطبيق أحادي العملة مطابق تماماً لما قبله).
class SalesForecastEngine {
  SalesForecastEngine._();

  /// توقعات الأسبوع القادم لكل عملة على حدة.
  static Map<String, SalesForecast> forecastNextWeekByCurrency(
    List<InvoiceDoc> docs, {
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final thisWeekStart = at.subtract(Duration(days: at.weekday - 1));
    final lastWeekStart = thisWeekStart.subtract(const Duration(days: 7));
    return _forecastByCurrency(
      docs: docs,
      now: at,
      period: 'الأسبوع القادم',
      fromCurrent: thisWeekStart,
      toCurrent: at,
      fromPrevious: lastWeekStart,
      toPrevious: thisWeekStart,
    );
  }

  /// توقعات الشهر القادم لكل عملة على حدة.
  static Map<String, SalesForecast> forecastNextMonthByCurrency(
    List<InvoiceDoc> docs, {
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final thisMonthStart = DateTime(at.year, at.month, 1);
    final lastMonthStart = DateTime(at.year, at.month - 1, 1);
    return _forecastByCurrency(
      docs: docs,
      now: at,
      period: 'الشهر القادم',
      fromCurrent: thisMonthStart,
      toCurrent: at,
      fromPrevious: lastMonthStart,
      toPrevious: thisMonthStart,
    );
  }

  /// يتنبأ بمبيعات الأسبوع القادم (عملة المسيطرة).
  static SalesForecast forecastNextWeek(
    List<InvoiceDoc> docs, {
    DateTime? now,
  }) {
    return _pickDominant(forecastNextWeekByCurrency(docs, now: now), docs);
  }

  /// يتنبأ بمبيعات الشهر القادم (عملة المسيطرة).
  static SalesForecast forecastNextMonth(
    List<InvoiceDoc> docs, {
    DateTime? now,
  }) {
    return _pickDominant(forecastNextMonthByCurrency(docs, now: now), docs);
  }

  static SalesForecast _pickDominant(
    Map<String, SalesForecast> byCurrency,
    List<InvoiceDoc> docs,
  ) {
    final pick = dominantCurrency(docs);
    final dominant = byCurrency[pick];
    if (dominant != null) return dominant;
    if (byCurrency.isEmpty) {
      return _buildForecast(
        period: '—',
        current: 0,
        currentCount: 0,
        previous: 0,
        currency: '',
      );
    }
    return byCurrency.values.first;
  }

  static Map<String, SalesForecast> _forecastByCurrency({
    required List<InvoiceDoc> docs,
    required DateTime now,
    required String period,
    required DateTime fromCurrent,
    required DateTime toCurrent,
    required DateTime fromPrevious,
    required DateTime toPrevious,
  }) {
    final out = <String, SalesForecast>{};
    for (final entry in partitionByCurrency(docs).entries) {
      final thisPeriod = _filterByRange(entry.value, fromCurrent, toCurrent);
      final lastPeriod = _filterByRange(entry.value, fromPrevious, toPrevious);
      out[entry.key] = _buildForecast(
        period: period,
        current: _totalRevenue(thisPeriod),
        currentCount: thisPeriod.length,
        previous: _totalRevenue(lastPeriod),
        currency: entry.key,
      );
    }
    return out;
  }

  static SalesForecast _buildForecast({
    required String period,
    required double current,
    required int currentCount,
    required double previous,
    required String currency,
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
    final predicted = current > 0 ? current * (1 + changePct) : previous;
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
      basis:
          'بناءً على مقارنة الفترة الحالية بالسابقة '
          '($currentCount فاتورة).',
      currency: currency,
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
    this.currency = '',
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

  /// عملة المجموعة التي حُسب هذا التحليل داخلها (تجزئة المرحلة 2).
  /// العميل الذي يشتري بعملتين له سطران مستقلان لا يجمع بينهما.
  final String currency;

  /// لاحقة العملة للعرض في الواجهات.
  String get currencySuffix => currencyLabel(currency);
}

/// محرك تحليل RFM.
class RFMAnalysisEngine {
  RFMAnalysisEngine._();

  /// يحلل كل العملاء بـ RFM ويصنّفهم لشرائح.
  ///
  /// تجزئة المرحلة 2: الدرجات والمقارنات داخل عملة واحدة حصراً —
  /// خماسية المبالغ (quintiles) بعملة واحدة لا عبر مجموعات مختلطة.
  static List<CustomerRFM> analyze({
    required List<InvoiceDoc> docs,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final results = <CustomerRFM>[];

    for (final entry in partitionByCurrency(docs).entries) {
      _analyzeSingleCurrency(
        docs: entry.value,
        currency: entry.key,
        at: at,
        sink: results,
      );
    }

    // ترتيب: الأبطال أولاً.
    results.sort(
      (a, b) =>
          _segmentPriority(a.segment).compareTo(_segmentPriority(b.segment)),
    );
    return results;
  }

  static void _analyzeSingleCurrency({
    required List<InvoiceDoc> docs,
    required String currency,
    required DateTime at,
    required List<CustomerRFM> sink,
  }) {
    final stats = <String, _RFMAccumulator>{};

    for (final doc in docs) {
      if (doc.docType != DocType.invoice || doc.isDraft) continue;
      if (doc.docStatus == DocStatus.cancelled) continue;
      final name = doc.clientName.trim();
      if (name.isEmpty) continue;
      stats.putIfAbsent(name, () => _RFMAccumulator(name));
      stats[name]!.add(doc.grandTotal, doc.date);
    }

    if (stats.isEmpty) return;

    // حساب الإحصائيات للتقسيم.
    final recencies =
        stats.values.map((s) => at.difference(s.lastDate).inDays).toList()
          ..sort();
    final frequencies = stats.values.map((s) => s.count).toList()..sort();
    final monetaries = stats.values.map((s) => s.total).toList()..sort();

    for (final s in stats.values) {
      final recency = at.difference(s.lastDate).inDays;
      final frequency = s.count;
      final monetary = s.total;

      // درجات 1-5 بناءً على الربيع (quintiles).
      final rScore = _scoreInt(recency, recencies, lowerIsBetter: true);
      final fScore = _scoreInt(frequency, frequencies, lowerIsBetter: false);
      final mScore = _scoreDouble(monetary, monetaries, lowerIsBetter: false);

      final segment = _classify(rScore, fScore, mScore);

      sink.add(
        CustomerRFM(
          customerName: s.name,
          recency: recency,
          frequency: frequency,
          monetary: (monetary * 100).round() / 100,
          rScore: rScore,
          fScore: fScore,
          mScore: mScore,
          segment: segment,
          recommendation: segment.recommendation,
          currency: currency,
        ),
      );
    }
  }

  /// يحسب درجة 1-5 بناءً على الموضع في القائمة المرتبة (int).
  static int _scoreInt(
    int value,
    List<int> sorted, {
    required bool lowerIsBetter,
  }) {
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
  static int _scoreDouble(
    double value,
    List<double> sorted, {
    required bool lowerIsBetter,
  }) {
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
