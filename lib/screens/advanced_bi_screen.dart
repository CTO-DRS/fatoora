/// شاشة عرض الذكاء التجاري المتقدم (البند 14 — توصيات + ربحية + توقعات + تسعير + RFM).
///
/// تعرض نتائج [AdvancedBusinessIntelligenceEngine] و[BusinessIntelligenceEngine]
/// في تبويبات منظمة:
/// - التوصيات الاستباقية (تنبيهات ذكية).
/// - تحليل الربحية لكل صنف.
/// - توقعات المبيعات.
/// - التسعير الديناميكي.
/// - تحليل RFM للعملاء.
///
/// ألوان النعناعي #12B886 والتيل #0F766E بلا ذهبي.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../intelligence/advanced_business_intelligence_engine.dart';
import '../intelligence/business_intelligence_engine.dart';
import '../services/invoices_provider.dart';
import '../utils/formatters.dart';

const Color _kMint = Color(0xFF12B886);
const Color _kTeal = Color(0xFF0F766E);

class AdvancedBIScreen extends StatefulWidget {
  const AdvancedBIScreen({super.key});

  @override
  State<AdvancedBIScreen> createState() => _AdvancedBIScreenState();
}

class _AdvancedBIScreenState extends State<AdvancedBIScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  List<ProactiveAlert> _alerts = const [];
  List<ProductProfitability> _profitability = const [];
  SalesForecast? _weekForecast;
  SalesForecast? _monthForecast;
  List<DynamicPriceRecommendation> _pricing = const [];
  List<CustomerRFM> _rfm = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 5, vsync: this);
    _compute();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  void _compute() {
    final docs = context.read<InvoicesProvider>().allInvoices;
    final seasonal = BusinessIntelligenceEngine.detectSeasonalPatterns(docs);

    setState(() {
      _alerts = ProactiveIntelligenceEngine.build(
        docs: docs,
        seasonal: seasonal,
      );
      _profitability = ProfitabilityAnalysisEngine.analyze(docs: docs);
      _weekForecast = SalesForecastEngine.forecastNextWeek(docs);
      _monthForecast = SalesForecastEngine.forecastNextMonth(docs);
      _pricing = DynamicPricingEngine.recommend(docs: docs, seasonal: seasonal);
      _rfm = RFMAnalysisEngine.analyze(docs: docs);
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('الذكاء التجاري المتقدم'),
        bottom: TabBar(
          controller: _tabCtrl,
          isScrollable: true,
          tabs: const [
            Tab(
              icon: Icon(Icons.notifications_active_rounded, size: 18),
              text: 'تنبيهات',
            ),
            Tab(icon: Icon(Icons.trending_up_rounded, size: 18), text: 'ربحية'),
            Tab(icon: Icon(Icons.insights_rounded, size: 18), text: 'توقعات'),
            Tab(
              icon: Icon(Icons.price_change_rounded, size: 18),
              text: 'تسعير',
            ),
            Tab(icon: Icon(Icons.people_rounded, size: 18), text: 'RFM'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabCtrl,
        children: [
          _AlertsTab(alerts: _alerts),
          _ProfitabilityTab(items: _profitability),
          _ForecastTab(week: _weekForecast, month: _monthForecast),
          _PricingTab(items: _pricing),
          _RFMTab(items: _rfm),
        ],
      ),
    );
  }
}

// ===================== تبويب التنبيهات =====================

class _AlertsTab extends StatelessWidget {
  const _AlertsTab({required this.alerts});
  final List<ProactiveAlert> alerts;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (alerts.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.check_circle_rounded,
              size: 48,
              color: _kMint.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 12),
            Text(
              'لا تنبيهات — كل شيء على ما يرام!',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: alerts.length,
      itemBuilder: (ctx, i) => _AlertCard(alert: alerts[i]),
    );
  }
}

class _AlertCard extends StatelessWidget {
  const _AlertCard({required this.alert});
  final ProactiveAlert alert;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = alert.type.isCritical
        ? Colors.red
        : alert.priority <= 2
        ? _kTeal
        : Colors.amber;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: color.withValues(alpha: 0.3)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: Icon(
                alert.type.isCritical
                    ? Icons.priority_high_rounded
                    : Icons.lightbulb_outline_rounded,
                color: color,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    alert.title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    alert.description,
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                alert.actionLabel,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ===================== تبويب الربحية =====================

class _ProfitabilityTab extends StatelessWidget {
  const _ProfitabilityTab({required this.items});
  final List<ProductProfitability> items;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (items.isEmpty)
      return Center(
        child: Text(
          'لا بيانات ربحية.',
          style: TextStyle(color: scheme.onSurfaceVariant),
        ),
      );
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: items.length,
      itemBuilder: (ctx, i) {
        final p = items[i];
        final color = p.margin >= 0.3
            ? _kMint
            : p.margin >= 0.15
            ? Colors.amber
            : Colors.red;
        return Card(
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        p.itemName,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '${(p.margin * 100).round()}%',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: color,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    _stat('إيراد', fmtMoney(p.revenue), scheme),
                    _stat('ربح', fmtMoney(p.profit), scheme),
                    _stat('كمية', p.quantitySold.toStringAsFixed(0), scheme),
                  ],
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.lightbulb_outline_rounded,
                        size: 16,
                        color: color,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          p.suggestion,
                          style: TextStyle(
                            fontSize: 11,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _stat(String label, String value, ColorScheme scheme) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
          ),
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

// ===================== تبويب التوقعات =====================

class _ForecastTab extends StatelessWidget {
  const _ForecastTab({required this.week, required this.month});
  final SalesForecast? week;
  final SalesForecast? month;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (week != null) _ForecastCard(forecast: week!, scheme: scheme),
        const SizedBox(height: 12),
        if (month != null) _ForecastCard(forecast: month!, scheme: scheme),
      ],
    );
  }
}

class _ForecastCard extends StatelessWidget {
  const _ForecastCard({required this.forecast, required this.scheme});
  final SalesForecast forecast;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final trendColor = forecast.trend == ForecastTrend.up
        ? _kMint
        : forecast.trend == ForecastTrend.down
        ? Colors.red
        : Colors.amber;
    final trendIcon = forecast.trend == ForecastTrend.up
        ? Icons.trending_up_rounded
        : forecast.trend == ForecastTrend.down
        ? Icons.trending_down_rounded
        : Icons.trending_flat_rounded;
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: trendColor.withValues(alpha: 0.3)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(trendIcon, color: trendColor, size: 22),
                const SizedBox(width: 8),
                Text(
                  forecast.period,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: trendColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    forecast.trend.label,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: trendColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _stat(
                  'الإيراد المتوقع',
                  '${fmtMoney(forecast.predictedRevenue)}${forecast.currencySuffix}',
                  trendColor,
                ),
                _stat('عدد الفواتير', '${forecast.predictedCount}', trendColor),
                _stat(
                  'الثقة',
                  '${(forecast.confidence * 100).round()}%',
                  trendColor,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              forecast.basis,
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(String label, String value, Color color) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
          ),
          Text(
            value,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 14,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

// ===================== تبويب التسعير الديناميكي =====================

class _PricingTab extends StatelessWidget {
  const _PricingTab({required this.items});
  final List<DynamicPriceRecommendation> items;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (items.isEmpty)
      return Center(
        child: Text(
          'لا بيانات تسعير.',
          style: TextStyle(color: scheme.onSurfaceVariant),
        ),
      );
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: items.length,
      itemBuilder: (ctx, i) {
        final p = items[i];
        final isUp = p.recommendedPrice > p.currentPrice;
        final isDown = p.recommendedPrice < p.currentPrice;
        final color = isUp
            ? _kMint
            : isDown
            ? Colors.amber
            : scheme.onSurfaceVariant;
        return Card(
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.itemName,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        'طلب: ${p.demandLevel.label} • موسم: ${(p.seasonalFactor * 100).round()}%',
                        style: TextStyle(
                          fontSize: 10,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        p.reason,
                        style: TextStyle(fontSize: 11, color: scheme.onSurface),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${fmtMoney(p.recommendedPrice)}${p.currencySuffix}',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        color: color,
                      ),
                    ),
                    Text(
                      'من ${fmtMoney(p.currentPrice)}${p.currencySuffix}',
                      style: TextStyle(
                        fontSize: 10,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ===================== تبويب RFM =====================

class _RFMTab extends StatelessWidget {
  const _RFMTab({required this.items});
  final List<CustomerRFM> items;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (items.isEmpty)
      return Center(
        child: Text(
          'لا بيانات RFM.',
          style: TextStyle(color: scheme.onSurfaceVariant),
        ),
      );
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: items.length,
      itemBuilder: (ctx, i) {
        final r = items[i];
        // Parse hex color from segment.
        final hex = r.segment.color.replaceFirst('#', '0xFF');
        final color = Color(int.parse(hex));
        return Card(
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: color.withValues(alpha: 0.3)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Text(
                      '${r.rScore}${r.fScore}${r.mScore}',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: color,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.customerName,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          r.segment.label,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: color,
                          ),
                        ),
                      ),
                      Text(
                        r.recommendation,
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${fmtMoney(r.monetary)}${r.currencySuffix}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                    Text(
                      '${r.frequency} مرة',
                      style: TextStyle(
                        fontSize: 10,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      '${r.recency} يوم',
                      style: TextStyle(
                        fontSize: 10,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
