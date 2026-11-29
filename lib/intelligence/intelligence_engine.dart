/// واجهة محرك الذكاء الموحدة: نقطة واحدة تحلل كل بيانات المستندات
/// وتنتج تقريراً كاملاً (مؤشرات + سلسلة شهرية + تنبؤ + صحة + رؤى
/// + شذوذ + أعلى عملاء وأصناف + نقاط العملاء + السلة التسويقية
/// + التسعير + تدقيق الترقيم + التدفق النقدي المتوقع).
library;

import '../models/invoice.dart';
import 'aging_engine.dart';
import 'analytics_engine.dart';
import 'anomaly_detector.dart';
import 'bundle_engine.dart';
import 'cashflow_engine.dart';
import 'customer_scoring_engine.dart';
import 'forecast_engine.dart';
import 'insights_engine.dart';
import 'item_classifier.dart';
import 'models.dart';
import 'pricing_engine.dart';
import 'proactive_engine.dart';
import 'seasonal_engine.dart';
import 'sequence_anomaly_engine.dart';

/// المحرك الرئيسي (دوال ثابتة بلا حالة).
class IntelligenceEngine {
  IntelligenceEngine._();

  /// تحليل كامل لكل المستندات. [now] يُمرر للاختبارات، وإلا اللحظة الحالية.
  static IntelligenceReport analyze(List<InvoiceDoc> docs, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final kpis = AnalyticsEngine.computeKpis(docs, at);
    final invoices = docs.where((d) => d.docType == DocType.invoice).toList();
    final monthly = AnalyticsEngine.monthlySeries(invoices, at, months: 6);
    final forecast = ForecastEngine.forecast(monthly);
    final health = invoices.isEmpty
        ? null
        : InsightsEngine.health(kpis, invoices, at);
    final anomalies = AnomalyDetector.detect(docs, at);
    final classes = ItemClassifier.classify(invoices, now: at);
    final weekday = SeasonalEngine.weekdayPattern(invoices, now: at);
    final insights = InsightsEngine.build(
      kpis: kpis,
      invoices: invoices,
      allDocs: docs,
      anomalies: anomalies,
      health: health,
      now: at,
      classification: classes,
      weekday: weekday,
    );
    final topClients = AnalyticsEngine.topClients(invoices, limit: 5);
    final topItems = AnalyticsEngine.topItems(invoices, limit: 5);
    // جديد 2.0: التحليل الاستباقي وأعمار الديون.
    final proactive = docs.isEmpty
        ? null
        : ProactiveEngine.analyze(docs, now: at);
    final aging = docs.isEmpty ? null : AgingEngine.build(docs, now: at);
    // جديد 2.3: المستوى الذكي العالمي.
    final customers = docs.isEmpty
        ? null
        : CustomerScoringEngine.analyze(docs, now: at);
    final bundles = BundleEngine.analyze(docs);
    final pricing = PricingEngine.analyze(docs);
    final sequenceIssues = SequenceAnomalyEngine.detect(docs);
    final cashflow = CashFlowEngine.forecast(docs, now: at);

    // دمج رؤى المحركات الجديدة مع الرؤى الأساسية (الحرجة أولاً ثم البقية).
    final advancedInsights = <Insight>[
      ...SequenceAnomalyEngine.buildInsights(sequenceIssues),
      ...CashFlowEngine.buildInsights(cashflow),
      ...CustomerScoringEngine.buildInsights(customers),
      ...PricingEngine.buildInsights(pricing),
      ...BundleEngine.buildInsights(bundles),
    ];
    final allInsights = _mergeInsights(insights, advancedInsights);

    return IntelligenceReport(
      generatedAt: at,
      kpis: kpis,
      monthly: monthly,
      forecast: forecast,
      health: health,
      insights: allInsights,
      topClients: topClients,
      topItems: topItems,
      classification: classes.isEmpty ? null : classes,
      weekday: weekday,
      proactive: proactive,
      aging: aging,
      customers: customers,
      bundles: bundles.isEmpty ? null : bundles,
      pricing: pricing,
      sequenceIssues: sequenceIssues.isEmpty ? null : sequenceIssues,
      cashflow: cashflow,
    );
  }

  /// دمج الرؤى: القديمة أولاً (لحماية الترتيب المعتمد في الاختبارات)،
  /// ثم الجديدة، مع إزالة المكرر بالمعرف.
  static List<Insight> _mergeInsights(
    List<Insight> base,
    List<Insight> advanced,
  ) {
    final seen = <String>{};
    final out = <Insight>[];
    for (final i in [...base, ...advanced]) {
      if (seen.contains(i.id)) continue;
      seen.add(i.id);
      out.add(i);
    }
    return out;
  }
}
