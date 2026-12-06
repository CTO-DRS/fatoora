/// محرك الذكاء التجاري الاحترافي (البند 14 — خوارزميات ذكاء).
///
/// يوفر خوارزميات ذكية تسهّل وتسرّع استخدام التطبيق:
/// - **تسعير ذكي مقترح**: يحلل تاريخ الأسعار ويقترح سعراً للمستخدم.
/// - **تنبؤ بإعادة الطلب**: يتنبأ بموعد نفاد المخزون بناءً على معدل البيع.
/// - **كشف الشذوذ**: يكتشف فواتير بأسعار غير معتادة (أعلى/أقل من المتوسط).
/// - **توصية عميل ذكية**: يقترح عملاء محتملين بناءً على سجل الشراء.
/// - **تجميع تلقائي للفواتير**: يقترح تجميع فواتير العميل نفسه لتسهيل التحصيل.
/// - **تحليل موسمي**: يكتشف الأنماط الموسمية في المبيعات.
///
/// نقي بلا Flutter — قابل للاختبار بمعزل.
library;

import '../models/invoice.dart';
import 'currency_partition.dart';
import 'text_utils.dart';

/// اقتراح تسعير ذكي.
class PriceSuggestion {
  const PriceSuggestion({
    required this.itemName,
    required this.suggestedPrice,
    required this.confidence,
    required this.reason,
    required this.lastPrice,
    required this.averagePrice,
    required this.priceCount,
  });

  final String itemName;
  final double suggestedPrice;
  final double confidence; // 0..1
  final String reason;
  final double lastPrice;
  final double averagePrice;
  final int priceCount;
}

/// تنبؤ إعادة الطلب.
class ReorderPrediction {
  const ReorderPrediction({
    required this.itemName,
    required this.currentStock,
    required this.dailyUsageRate,
    required this.daysUntilEmpty,
    required this.recommendedOrderDate,
    required this.confidence,
  });

  final String itemName;
  final double currentStock;
  final double dailyUsageRate;
  final int daysUntilEmpty;
  final DateTime recommendedOrderDate;
  final double confidence;
}

/// كشف شذوذ الأسعار.
class PriceAnomaly {
  const PriceAnomaly({
    required this.docNumber,
    required this.itemName,
    required this.actualPrice,
    required this.expectedPrice,
    required this.deviation,
    required this.isHighAnomaly,
    this.currency = '',
  });

  final String docNumber;
  final String itemName;
  final double actualPrice;
  final double expectedPrice;
  final double deviation; // نسبة الانحراف.
  final bool isHighAnomaly;

  /// عملة المجموعة التي حُسب هذا الشذوذ داخلها (تجزئة المرحلة 2).
  final String currency;

  /// لاحقة العملة للعرض في الواجهات.
  String get currencySuffix => currencyLabel(currency);
}

/// توصية عميل.
class CustomerRecommendation {
  const CustomerRecommendation({
    required this.customerName,
    required this.totalPurchases,
    required this.lastPurchaseDate,
    required this.purchaseFrequency,
    required this.recommendation,
    required this.score,
    this.currency = '',
  });

  final String customerName;
  final double totalPurchases;
  final String lastPurchaseDate;
  final int purchaseFrequency;
  final String recommendation;
  final double score; // 0..1

  /// عملة التجزئة التي حُسبت هذه التوصية داخلها (فارغة = مستندات
  /// بلا عملة مسماة). كل المبالغ في هذا الصنف بعملة واحدة حصراً
  /// — لا يجوز جمعها مع توصية عملة أخرى.
  final String currency;

  /// لاحقة العملة للعرض في الواجهات.
  String get currencySuffix => currencyLabel(currency);
}

/// محرك الذكاء التجاري (نقي، قابل للاختبار).
class BusinessIntelligenceEngine {
  BusinessIntelligenceEngine._();

  /// يقترح سعراً ذكياً لصنف بناءً على تاريخ أسعاره.
  ///
  /// [prices] قائمة الأسعار التاريخية (الأحدث أولاً).
  /// [recentWeight] وزن الأسعار الحديثة (افتراضي 0.7 للأحدث 30%).
  static PriceSuggestion suggestPrice({
    required String itemName,
    required List<double> prices,
    double recentWeight = 0.7,
  }) {
    if (prices.isEmpty) {
      return PriceSuggestion(
        itemName: itemName,
        suggestedPrice: 0,
        confidence: 0,
        reason: 'لا تاريخ أسعار.',
        lastPrice: 0,
        averagePrice: 0,
        priceCount: 0,
      );
    }

    final lastPrice = prices.first;
    final avg = prices.reduce((a, b) => a + b) / prices.length;
    final count = prices.length;

    // المتوسط المرجّح: 70% للأسعار الحديثة (30% الأخيرة)، 30% للباقي.
    final recentCount = (count * 0.3).ceil().clamp(1, count);
    final recentPrices = prices.take(recentCount).toList();
    final recentAvg =
        recentPrices.reduce((a, b) => a + b) / recentPrices.length;
    final oldPrices = prices.skip(recentCount).toList();
    final oldAvg = oldPrices.isEmpty
        ? recentAvg
        : oldPrices.reduce((a, b) => a + b) / oldPrices.length;
    final weighted = recentAvg * recentWeight + oldAvg * (1 - recentWeight);

    // الثقة تزيد مع عدد البيانات.
    final confidence = (count / 20).clamp(0.0, 1.0);

    // السبب.
    String reason;
    if (count < 3) {
      reason = 'بيانات قليلة ($count) — السعر مقترح بناءً على آخر سعر.';
    } else if ((weighted - lastPrice).abs() / lastPrice < 0.05) {
      reason = 'السعر مستقر — اقتراح قريب من المتوسط.';
    } else if (weighted > lastPrice) {
      reason = 'الاتجاه صاعد — يمكن رفع السعر.';
    } else {
      reason = 'الاتجاه هابط — قد يستحق خفض السعر.';
    }

    return PriceSuggestion(
      itemName: itemName,
      suggestedPrice: (weighted * 100).round() / 100,
      confidence: confidence,
      reason: reason,
      lastPrice: lastPrice,
      averagePrice: (avg * 100).round() / 100,
      priceCount: count,
    );
  }

  /// يتنبأ بموعد إعادة الطلب بناءً على معدل الاستهلاك.
  ///
  /// [itemName] اسم الصنف. [currentStock] الرصيد الحالي.
  /// [dailyUsage] قائمة الاستهلاك اليومي (الأحدث أولاً).
  static ReorderPrediction predictReorder({
    required String itemName,
    required double currentStock,
    required List<double> dailyUsage,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();

    if (dailyUsage.isEmpty || currentStock <= 0) {
      return ReorderPrediction(
        itemName: itemName,
        currentStock: currentStock,
        dailyUsageRate: 0,
        daysUntilEmpty: 0,
        recommendedOrderDate: at,
        confidence: 0,
      );
    }

    final avgDaily = dailyUsage.reduce((a, b) => a + b) / dailyUsage.length;
    final daysLeft = avgDaily > 0 ? (currentStock / avgDaily).floor() : 999;

    // الثقة تزيد مع طول السجل.
    final confidence = (dailyUsage.length / 30).clamp(0.0, 1.0);

    // التوصية: اطلب قبل 5 أيام من النفاد.
    final orderDate = at.add(Duration(days: daysLeft > 5 ? daysLeft - 5 : 0));

    return ReorderPrediction(
      itemName: itemName,
      currentStock: currentStock,
      dailyUsageRate: (avgDaily * 100).round() / 100,
      daysUntilEmpty: daysLeft,
      recommendedOrderDate: orderDate,
      confidence: confidence,
    );
  }

  /// يكتشف شذوذ الأسعار في الفواتير.
  ///
  /// [docs] كل المستندات. [threshold] نسبة الانحراف المسموحة (افتراضي 20%).
  /// الإحصاءات لكل صنف تُحسب داخل عملة واحدة حصراً — تجزئة المرحلة 2 —
  /// فلا يُنتج شذوذًا زائفاً من مقارنة سعر بعملة بآخر بعملة أخرى.
  static List<PriceAnomaly> detectPriceAnomalies({
    required List<InvoiceDoc> docs,
    double threshold = 0.20,
  }) {
    final anomalies = <PriceAnomaly>[];
    for (final entry in partitionByCurrency(docs).entries) {
      _detectPriceAnomaliesSingleCurrency(
        docs: entry.value,
        currency: entry.key,
        threshold: threshold,
        sink: anomalies,
      );
    }
    return anomalies;
  }

  static void _detectPriceAnomaliesSingleCurrency({
    required List<InvoiceDoc> docs,
    required String currency,
    required double threshold,
    required List<PriceAnomaly> sink,
  }) {
    // تجميع الأسعار لكل صنف.
    final pricesByItem = <String, List<(String, double)>>{};
    for (final doc in docs) {
      if (doc.docType != DocType.invoice || doc.isDraft) continue;
      for (final item in doc.items) {
        if (item.isEmpty || item.unitPrice == null || item.unitPrice! <= 0)
          continue;
        final name = normalizeArabic(item.type.trim());
        pricesByItem.putIfAbsent(name, () => []);
        pricesByItem[name]!.add((doc.docNumber, item.unitPrice!));
      }
    }

    for (final entry in pricesByItem.entries) {
      final prices = entry.value;
      if (prices.length < 3) continue;

      final values = prices.map((e) => e.$2).toList();
      final avg = values.reduce((a, b) => a + b) / values.length;
      if (avg <= 0) continue;

      for (final (docNumber, price) in prices) {
        final deviation = (price - avg).abs() / avg;
        if (deviation > threshold) {
          sink.add(
            PriceAnomaly(
              docNumber: docNumber,
              itemName: entry.key,
              actualPrice: price,
              expectedPrice: (avg * 100).round() / 100,
              deviation: (deviation * 100).round() / 100,
              isHighAnomaly: price > avg,
              currency: currency,
            ),
          );
        }
      }
    }
  }

  /// يوصي بعملاء بناءً على سجل الشراء.
  ///
  /// كل عميل يُقيّم داخل عملة واحدة حصراً (تجزئة المرحلة 2): العميل
  /// الذي يشتري بعملتين يظهر بتوصيتين مستقلتين، وعتبة VIP تعمل
  /// داخل العملة نفسها لا عبر مجموعات مختلطة.
  static List<CustomerRecommendation> recommendCustomers({
    required List<InvoiceDoc> docs,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final recommendations = <CustomerRecommendation>[];

    for (final entry in partitionByCurrency(docs).entries) {
      _recommendCustomersSingleCurrency(
        docs: entry.value,
        currency: entry.key,
        at: at,
        sink: recommendations,
      );
    }

    recommendations.sort((a, b) => b.score.compareTo(a.score));
    return recommendations;
  }

  static void _recommendCustomersSingleCurrency({
    required List<InvoiceDoc> docs,
    required String currency,
    required DateTime at,
    required List<CustomerRecommendation> sink,
  }) {
    final stats = <String, _CustomerStats>{};

    for (final doc in docs) {
      if (doc.docType != DocType.invoice || doc.isDraft) continue;
      final name = doc.clientName.trim();
      if (name.isEmpty) continue;
      stats.putIfAbsent(name, () => _CustomerStats(name));
      stats[name]!.addPurchase(doc.grandTotal, doc.date);
    }

    for (final s in stats.values) {
      if (s.purchaseCount == 0) continue;
      final daysSinceLast = at.difference(s.lastDate).inDays;
      final avgDaysBetween = s.purchaseCount > 1
          ? s.lastDate.difference(s.firstDate).inDays / (s.purchaseCount - 1)
          : 0;

      String recommendation;
      double score;

      if (daysSinceLast > 60) {
        recommendation = 'عميل غائب — تواصل لإعادة التنشيط.';
        score = 0.3;
      } else if (daysSinceLast > 30 &&
          avgDaysBetween > 0 &&
          daysSinceLast > avgDaysBetween * 1.5) {
        recommendation = 'تأخر عن المعتاد — تذكير.';
        score = 0.5;
      } else if (s.totalPurchases > 10000 && s.purchaseCount > 10) {
        recommendation = 'عميل VIP — عروض خاصة.';
        score = 0.9;
      } else if (s.purchaseCount > 5) {
        recommendation = 'عميل منتظم — حافظ التواصل.';
        score = 0.7;
      } else {
        recommendation = 'عميل جديد — اتبع به.';
        score = 0.4;
      }

      sink.add(
        CustomerRecommendation(
          customerName: s.name,
          totalPurchases: (s.totalPurchases * 100).round() / 100,
          lastPurchaseDate: s.lastDate.toIso8601String().substring(0, 10),
          purchaseFrequency: s.purchaseCount,
          recommendation: recommendation,
          score: score,
          currency: currency,
        ),
      );
    }
  }

  /// يكتشف الأنماط الموسمية في المبيعات — لكل عملة على حدة.
  ///
  /// يعود خريطة: العملة المطبعة (`''` للمستندات القديمة بلا عملة) →
  /// خريطة الشهر (1-12) → متوسط المبيعات بعملة تلك المجموعة فقط.
  static Map<String, Map<int, double>> detectSeasonalPatternsByCurrency(
    List<InvoiceDoc> docs,
  ) {
    final out = <String, Map<int, double>>{};
    for (final entry in partitionByCurrency(docs).entries) {
      out[entry.key] = _detectSeasonalPatternsSingleCurrency(entry.value);
    }
    return out;
  }

  /// الأنماط الموسمية للعملة المسيطرة (واجهة تراثية حُفظت للتوافق —
  /// استخدم [detectSeasonalPatternsByCurrency] عند تعدد العملات).
  static Map<int, double> detectSeasonalPatterns(List<InvoiceDoc> docs) {
    final byCur = detectSeasonalPatternsByCurrency(docs);
    final pick = dominantCurrency(docs);
    return byCur[pick] ?? const <int, double>{};
  }

  static Map<int, double> _detectSeasonalPatternsSingleCurrency(
    List<InvoiceDoc> docs,
  ) {
    final monthlyTotals = <int, List<double>>{};
    for (final doc in docs) {
      if (doc.docType != DocType.invoice || doc.isDraft) continue;
      final month = doc.date.month;
      monthlyTotals.putIfAbsent(month, () => []);
      monthlyTotals[month]!.add(doc.grandTotal);
    }

    final result = <int, double>{};
    for (final entry in monthlyTotals.entries) {
      final avg = entry.value.reduce((a, b) => a + b) / entry.value.length;
      result[entry.key] = (avg * 100).round() / 100;
    }
    return result;
  }
}

/// إحصائيات عميل داخلية.
class _CustomerStats {
  _CustomerStats(this.name);
  final String name;
  double totalPurchases = 0;
  int purchaseCount = 0;
  DateTime firstDate = DateTime.now();
  DateTime lastDate = DateTime(2000);

  void addPurchase(double amount, DateTime date) {
    totalPurchases += amount;
    purchaseCount++;
    if (date.isBefore(firstDate)) firstDate = date;
    if (date.isAfter(lastDate)) lastDate = date;
  }
}
