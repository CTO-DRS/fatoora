/// محرك الأوامر الذكية للذكاء التجاري (البند 14).
///
/// يحلل أوامر عربية متعلقة بالذكاء التجاري ويعيد إجابات ذكية:
/// - «ما توقعات الشهر؟» → توقعات المبيعات.
/// - «من أفضل عملائي؟» → RFM: الأبطال والأوفياء.
/// - «ما أكثر صنف ربحية؟» → تحليل الربحية.
/// - «هل هناك تنبيهات؟» → التوصيات الاستباقية.
/// - «ما السعر المقترح لـ[صنف]؟» → تسعير ديناميكي.
///
/// نقي بلا Flutter — قابل للاختبار بمعزل.
library;

import '../models/invoice.dart';
import 'advanced_business_intelligence_engine.dart';
import 'business_intelligence_engine.dart';

/// نوع الاستعلام التجاري.
enum BusinessQueryType {
  forecast,
  topCustomers,
  topProfit,
  alerts,
  pricingSuggestion,
  seasonalPatterns,
  general,
  unknown,
}

extension BusinessQueryTypeX on BusinessQueryType {
  String get label => switch (this) {
    BusinessQueryType.forecast => 'توقعات',
    BusinessQueryType.topCustomers => 'أفضل العملاء',
    BusinessQueryType.topProfit => 'ربحية',
    BusinessQueryType.alerts => 'تنبيهات',
    BusinessQueryType.pricingSuggestion => 'تسعير',
    BusinessQueryType.seasonalPatterns => 'موسمية',
    BusinessQueryType.general => 'عام',
    BusinessQueryType.unknown => 'غير مفهوم',
  };
}

/// نتيجة استعلام ذكي.
class BusinessQueryResult {
  const BusinessQueryResult({
    required this.type,
    required this.answer,
    required this.confidence,
  });

  final BusinessQueryType type;
  final String answer;
  final double confidence;
}

/// محرك الأوامر الذكية.
class BusinessQueryEngine {
  BusinessQueryEngine._();

  /// يحلل استعلام ويعيد إجابة ذكية.
  static BusinessQueryResult query(
    String text, {
    required List<InvoiceDoc> docs,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final s = _normalize(text);
    final type = _detectType(s);
    final answer = _buildAnswer(type, s, docs, at);
    return BusinessQueryResult(
      type: type,
      answer: answer,
      confidence: type == BusinessQueryType.unknown ? 0.1 : 0.9,
    );
  }

  static BusinessQueryType _detectType(String s) {
    if (_containsAny(s, ['توقع', 'توقعات', 'مبيعات الشهر', 'مبيعات الاسبوع', 'القادم'])) {
      return BusinessQueryType.forecast;
    }
    if (_containsAny(s, ['افضل العملاء', 'افضل عملاء', 'افضل عمل', 'من هم العملاء', 'العملاء', 'عملاء', 'vip'])) {
      return BusinessQueryType.topCustomers;
    }
    if (_containsAny(s, ['ربح', 'ربحيه', 'هامش', 'اكثر ربح'])) {
      return BusinessQueryType.topProfit;
    }
    if (_containsAny(s, ['تنبيه', 'تنبيهات', 'خطر', 'تحذير', 'مشاكل', 'انتبه'])) {
      return BusinessQueryType.alerts;
    }
    if (_containsAny(s, ['سعر', 'اسعار', 'تسعير', 'كم السعر', 'السعر المقترح'])) {
      return BusinessQueryType.pricingSuggestion;
    }
    if (_containsAny(s, ['موسم', 'موسمي', 'انماط', 'ذروه', 'ذروة'])) {
      return BusinessQueryType.seasonalPatterns;
    }
    if (_containsAny(s, ['تقرير', 'ملخص', 'احصائيه', 'احصائية', 'كيف الحال'])) {
      return BusinessQueryType.general;
    }
    return BusinessQueryType.unknown;
  }

  static String _buildAnswer(
    BusinessQueryType type,
    String query,
    List<InvoiceDoc> docs,
    DateTime now,
  ) {
    switch (type) {
      case BusinessQueryType.forecast:
        return _forecastAnswer(docs, now);
      case BusinessQueryType.topCustomers:
        return _topCustomersAnswer(docs, now);
      case BusinessQueryType.topProfit:
        return _topProfitAnswer(docs);
      case BusinessQueryType.alerts:
        return _alertsAnswer(docs, now);
      case BusinessQueryType.pricingSuggestion:
        return _pricingAnswer(docs);
      case BusinessQueryType.seasonalPatterns:
        return _seasonalAnswer(docs);
      case BusinessQueryType.general:
        return _generalAnswer(docs);
      case BusinessQueryType.unknown:
        return 'لم أفهم استعلامك. جرب: «ما توقعات الشهر؟»، «من أفضل عملائي؟»، '
            '«ما أكثر صنف ربحية؟»، «هل هناك تنبيهات؟»، «ما السعر المقترح؟»';
    }
  }

  static String _forecastAnswer(List<InvoiceDoc> docs, DateTime now) {
    final week = SalesForecastEngine.forecastNextWeek(docs, now: now);
    final month = SalesForecastEngine.forecastNextMonth(docs, now: now);
    return '📊 توقعات المبيعات:\n\n'
        'الأسبوع القادم: ${week.predictedRevenue.toStringAsFixed(0)} ر.س '
        '(${week.predictedCount} فاتورة) — اتجاه ${week.trend.label} '
        '(${(week.trendPercentage * 100).toStringAsFixed(0)}%).\n\n'
        'الشهر القادم: ${month.predictedRevenue.toStringAsFixed(0)} ر.س '
        '(${month.predictedCount} فاتورة) — اتجاه ${month.trend.label}.\n\n'
        '${month.basis}';
  }

  static String _topCustomersAnswer(List<InvoiceDoc> docs, DateTime now) {
    final rfm = RFMAnalysisEngine.analyze(docs: docs, now: now);
    if (rfm.isEmpty) return 'لا بيانات عملاء كافية.';
    final champions = rfm.where((r) => r.segment == RFMSegment.champions).toList();
    final loyal = rfm.where((r) => r.segment == RFMSegment.loyal).toList();
    final sb = StringBuffer('⭐ أفضل عملائك:\n\n');
    if (champions.isNotEmpty) {
      sb.writeln('🥇 الأبطال (${champions.length}):');
      for (final c in champions.take(5)) {
        sb.writeln('  • ${c.customerName} — ${c.monetary.toStringAsFixed(0)} ر.س (${c.frequency} مرة)');
      }
    }
    if (loyal.isNotEmpty) {
      sb.writeln('\n🥈 الأوفياء (${loyal.length}):');
      for (final c in loyal.take(5)) {
        sb.writeln('  • ${c.customerName} — ${c.monetary.toStringAsFixed(0)} ر.س');
      }
    }
    if (champions.isEmpty && loyal.isEmpty && rfm.isNotEmpty) {
      sb.writeln('أفضل عميل: ${rfm.first.customerName} (${rfm.first.segment.label})');
    }
    return sb.toString();
  }

  static String _topProfitAnswer(List<InvoiceDoc> docs) {
    final profit = ProfitabilityAnalysisEngine.analyze(docs: docs);
    if (profit.isEmpty) return 'لا بيانات ربحية كافية.';
    final sb = StringBuffer('💰 أكثر الأصناف ربحية:\n\n');
    for (final p in profit.take(5)) {
      sb.writeln('  • ${p.itemName} — ربح ${p.profit.toStringAsFixed(0)} ر.س '
          '(هامش ${(p.margin * 100).round()}%)');
    }
    if (profit.any((p) => p.margin < 0)) {
      final losers = profit.where((p) => p.margin < 0).toList();
      sb.writeln('\n⚠️ أصناف خاسرة:');
      for (final p in losers) {
        sb.writeln('  • ${p.itemName} — خسارة ${p.profit.abs().toStringAsFixed(0)} ر.س');
      }
    }
    return sb.toString();
  }

  static String _alertsAnswer(List<InvoiceDoc> docs, DateTime now) {
    final seasonal = BusinessIntelligenceEngine.detectSeasonalPatterns(docs);
    final alerts = ProactiveIntelligenceEngine.build(
      docs: docs,
      seasonal: seasonal,
      now: now,
    );
    if (alerts.isEmpty) return '✅ لا تنبيهات — كل شيء على ما يرام!';
    final sb = StringBuffer('🔔 لديك ${alerts.length} تنبيه:\n\n');
    for (final a in alerts.take(10)) {
      sb.writeln('${a.type.isCritical ? "🚨" : "⚠️"} ${a.title}');
      sb.writeln('   ${a.description}\n');
    }
    return sb.toString();
  }

  static String _pricingAnswer(List<InvoiceDoc> docs) {
    final seasonal = BusinessIntelligenceEngine.detectSeasonalPatterns(docs);
    final pricing = DynamicPricingEngine.recommend(
      docs: docs,
      seasonal: seasonal,
    );
    if (pricing.isEmpty) return 'لا بيانات تسعير كافية.';
    final sb = StringBuffer('🏷️ توصيات التسعير الديناميكي:\n\n');
    for (final p in pricing.take(10)) {
      final change = p.recommendedPrice - p.currentPrice;
      final arrow = change > 0 ? '↑' : change < 0 ? '↓' : '=';
      sb.writeln('  • ${p.itemName}: ${p.recommendedPrice.toStringAsFixed(0)} ر.س '
          '$arrow (من ${p.currentPrice.toStringAsFixed(0)})');
      sb.writeln('   ${p.reason}\n');
    }
    return sb.toString();
  }

  static String _seasonalAnswer(List<InvoiceDoc> docs) {
    final seasonal = BusinessIntelligenceEngine.detectSeasonalPatterns(docs);
    if (seasonal.isEmpty) return 'لا بيانات موسمية كافية.';
    const monthNames = [
      '', 'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
      'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر',
    ];
    final sb = StringBuffer('📅 الأنماط الموسمية:\n\n');
    final sorted = seasonal.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    for (final e in sorted) {
      sb.writeln('  ${monthNames[e.key]}: ${e.value.toStringAsFixed(0)} ر.س');
    }
    // أعلى وأقل شهر.
    final peak = sorted.first;
    final low = sorted.last;
    sb.writeln('\nذروة المبيعات: ${monthNames[peak.key]} (${peak.value.toStringAsFixed(0)} ر.س)');
    sb.writeln('أقل الشهور: ${monthNames[low.key]} (${low.value.toStringAsFixed(0)} ر.س)');
    return sb.toString();
  }

  static String _generalAnswer(List<InvoiceDoc> docs) {
    final valid = docs.where((d) =>
        d.docType == DocType.invoice && !d.isDraft &&
        d.docStatus != DocStatus.cancelled).toList();
    final total = valid.fold(0.0, (s, d) => s + d.grandTotal);
    final collected = valid.fold(0.0, (s, d) => s + d.paidAmount);
    return '📊 ملخص أعمالك:\n\n'
        '  • الفواتير: ${valid.length}\n'
        '  • إجمالي المبيعات: ${total.toStringAsFixed(0)} ر.س\n'
        '  • المحصّل: ${collected.toStringAsFixed(0)} ر.س\n'
        '  • المتبقي: ${(total - collected).toStringAsFixed(0)} ر.س\n\n'
        'اسأل عن: التوقعات، أفضل العملاء، الربحية، التنبيهات، التسعير، الموسمية.';
  }

  static String _normalize(String s) {
    return s
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toLowerCase();
  }

  static bool _containsAny(String s, List<String> patterns) {
    for (final p in patterns) {
      if (s.contains(p)) return true;
    }
    return false;
  }
}
