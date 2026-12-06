/// شاشة عرض الذكاء التجاري (البند 14 — تسعير + تنبؤ + شذوذ + توصيات).
///
/// تعرض نتائج [BusinessIntelligenceEngine] ببطاقات مرئية:
/// - تسعير ذكي مقترح لكل صنف.
/// - تنبؤ إعادة الطلب.
/// - كشف شذوذ الأسعار.
/// - توصية العملاء.
/// - الأنماط الموسمية.
///
/// ألوان النعناعي #12B886 والتيل #0F766E بلا ذهبي.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../intelligence/business_intelligence_engine.dart';
import '../models/invoice.dart';
import '../services/invoices_provider.dart';
import '../utils/formatters.dart';
import '../widgets/ui_kit.dart';

const Color _kMint = Color(0xFF12B886);
const Color _kTeal = Color(0xFF0F766E);

class BusinessIntelligenceScreen extends StatefulWidget {
  const BusinessIntelligenceScreen({super.key});

  @override
  State<BusinessIntelligenceScreen> createState() =>
      _BusinessIntelligenceScreenState();
}

class _BusinessIntelligenceScreenState
    extends State<BusinessIntelligenceScreen> {
  List<PriceSuggestion> _priceSuggestions = const [];
  List<PriceAnomaly> _anomalies = const [];
  List<CustomerRecommendation> _recommendations = const [];
  Map<int, double> _seasonal = const {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _compute();
  }

  void _compute() {
    final docs = context.read<InvoicesProvider>().allInvoices;

    // تجميع الأسعار لكل صنف.
    final pricesByItem = <String, List<double>>{};
    for (final doc in docs) {
      if (doc.docType != DocType.invoice || doc.isDraft) continue;
      for (final item in doc.items) {
        if (item.isEmpty || item.unitPrice == null || item.unitPrice! <= 0)
          continue;
        pricesByItem.putIfAbsent(item.type.trim(), () => []);
        pricesByItem[item.type.trim()]!.insert(0, item.unitPrice!);
      }
    }

    final suggestions = <PriceSuggestion>[];
    for (final entry in pricesByItem.entries) {
      if (entry.value.length < 2) continue;
      suggestions.add(
        BusinessIntelligenceEngine.suggestPrice(
          itemName: entry.key,
          prices: entry.value,
        ),
      );
    }
    suggestions.sort((a, b) => b.confidence.compareTo(a.confidence));

    final anomalies = BusinessIntelligenceEngine.detectPriceAnomalies(
      docs: docs,
    );
    final recs = BusinessIntelligenceEngine.recommendCustomers(docs: docs);
    final seasonal = BusinessIntelligenceEngine.detectSeasonalPatterns(docs);

    if (mounted) {
      setState(() {
        _priceSuggestions = suggestions.take(20).toList();
        _anomalies = anomalies.take(20).toList();
        _recommendations = recs.take(15).toList();
        _seasonal = seasonal;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      appBar: AppBar(title: const Text('الذكاء التجاري')),
      body: RefreshIndicator(
        onRefresh: () async => _compute(),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // توصية العملاء.
            const SectionHeader(
              title: 'توصية العملاء',
              icon: Icons.people_rounded,
            ),
            const SizedBox(height: 10),
            if (_recommendations.isEmpty)
              _emptyCard('لا بيانات عملاء كافية.')
            else
              for (final r in _recommendations)
                _CustomerRecommendationCard(rec: r),
            const SizedBox(height: 16),

            // تسعير ذكي.
            const SectionHeader(
              title: 'تسعير ذكي مقترح',
              icon: Icons.price_change_rounded,
            ),
            const SizedBox(height: 10),
            if (_priceSuggestions.isEmpty)
              _emptyCard('لا أسعار كافية للتسعير الذكي.')
            else
              for (final s in _priceSuggestions)
                _PriceSuggestionCard(suggestion: s),
            const SizedBox(height: 16),

            // شذوذ الأسعار.
            const SectionHeader(
              title: 'كشف شذوذ الأسعار',
              icon: Icons.warning_amber_rounded,
            ),
            const SizedBox(height: 10),
            if (_anomalies.isEmpty)
              _emptyCard('لا شذوذ في الأسعار — كلها ضمن المتوسط.')
            else
              for (final a in _anomalies) _AnomalyCard(anomaly: a),
            const SizedBox(height: 16),

            // الأنماط الموسمية.
            const SectionHeader(
              title: 'الأنماط الموسمية',
              icon: Icons.calendar_month_rounded,
            ),
            const SizedBox(height: 10),
            if (_seasonal.isEmpty)
              _emptyCard('لا بيانات موسمية كافية.')
            else
              _SeasonalCard(seasonal: _seasonal),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _emptyCard(String message) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          message,
          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

class _CustomerRecommendationCard extends StatelessWidget {
  const _CustomerRecommendationCard({required this.rec});
  final CustomerRecommendation rec;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final scoreColor = rec.score >= 0.7
        ? _kMint
        : rec.score >= 0.5
        ? Colors.amber.shade700
        : Colors.red.shade400;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: scoreColor.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: Center(
                child: Text(
                  '${(rec.score * 100).round()}%',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: scoreColor,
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
                    rec.customerName,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    rec.recommendation,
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
                  '${fmtMoney(rec.totalPurchases)}${rec.currencySuffix}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
                Text(
                  '${rec.purchaseFrequency} فاتورة',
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
  }
}

class _PriceSuggestionCard extends StatelessWidget {
  const _PriceSuggestionCard({required this.suggestion});
  final PriceSuggestion suggestion;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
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
                    suggestion.itemName,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    suggestion.reason,
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  fmtMoney(suggestion.suggestedPrice),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    color: _kTeal,
                  ),
                ),
                Text(
                  'آخر: ${fmtMoney(suggestion.lastPrice)}',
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
  }
}

class _AnomalyCard extends StatelessWidget {
  const _AnomalyCard({required this.anomaly});
  final PriceAnomaly anomaly;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = anomaly.isHighAnomaly
        ? Colors.red.shade700
        : Colors.blue.shade700;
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
            Icon(
              anomaly.isHighAnomaly
                  ? Icons.arrow_upward_rounded
                  : Icons.arrow_downward_rounded,
              color: color,
              size: 20,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    anomaly.itemName,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    '${anomaly.docNumber} — الفعلي: ${fmtMoney(anomaly.actualPrice)}${anomaly.currencySuffix}',
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              '${(anomaly.deviation * 100).round()}%',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 14,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SeasonalCard extends StatelessWidget {
  const _SeasonalCard({required this.seasonal});
  final Map<int, double> seasonal;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final maxVal = seasonal.values.fold<double>(0, (a, b) => a > b ? a : b);
    const monthNames = [
      '',
      'يناير',
      'فبراير',
      'مارس',
      'أبريل',
      'مايو',
      'يونيو',
      'يوليو',
      'أغسطس',
      'سبتمبر',
      'أكتوبر',
      'نوفمبر',
      'ديسمبر',
    ];
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            for (var m = 1; m <= 12; m++)
              if (seasonal.containsKey(m))
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 60,
                        child: Text(
                          monthNames[m],
                          style: TextStyle(
                            fontSize: 11,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: maxVal > 0 ? seasonal[m]! / maxVal : 0,
                            backgroundColor: scheme.surfaceContainerHighest,
                            color: _kMint,
                            minHeight: 10,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 60,
                        child: Text(
                          fmtMoney(seasonal[m]!),
                          textAlign: TextAlign.end,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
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
  }
}
