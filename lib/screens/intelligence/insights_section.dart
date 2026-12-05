part of '../intelligence_screen.dart';

/// تبويب الرؤى: بطاقات الرؤى الذكية [_InsightCard] مع دالتي لون
/// الشدة وأيقونتها — منقول حرفياً من الملف الأصلي.

/// ألوان شدة الرؤى (مناسبة للوضعين).
Color severityColor(InsightSeverity s) {
  switch (s) {
    case InsightSeverity.critical:
      return const Color(0xFFDC2626);
    case InsightSeverity.warning:
      return const Color(0xFFD97706);
    case InsightSeverity.success:
      return const Color(0xFF16A34A);
    case InsightSeverity.info:
      return const Color(0xFF2563EB);
  }
}

IconData insightIcon(String key) {
  switch (key) {
    case 'warning':
      return Icons.warning_amber_rounded;
    case 'content_copy':
      return Icons.copy_all_rounded;
    case 'schedule':
      return Icons.schedule_rounded;
    case 'trending_up':
      return Icons.trending_up_rounded;
    case 'trending_down':
      return Icons.trending_down_rounded;
    case 'pie_chart':
      return Icons.pie_chart_rounded;
    case 'request_quote':
      return Icons.request_quote_rounded;
    case 'receipt_long':
      return Icons.receipt_long_rounded;
    case 'verified':
      return Icons.verified_rounded;
    case 'fact_check':
      return Icons.fact_check_rounded;
    case 'sell':
      return Icons.sell_rounded;
    case 'inventory':
      return Icons.inventory_2_rounded;
    case 'donut_large':
      return Icons.donut_large_rounded;
    case 'calendar_today':
      return Icons.calendar_month_rounded;
    default:
      return Icons.auto_awesome_rounded;
  }
}

// ==================== تبويب الرؤى ====================

class _InsightsTab extends StatelessWidget {
  const _InsightsTab({required this.report});

  final IntelligenceReport report;

  @override
  Widget build(BuildContext context) {
    final insights = report.insights;
    if (insights.isEmpty) {
      return const EmptyState(
        title: 'لا رؤى حالياً',
        message:
            'ستظهر هنا ملاحظات ذكية تلقائية عن نمو نشاطك، '
            'التحصيل، التكرار، والقيم الشاذة.',
        icon: Icons.lightbulb_rounded,
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      itemCount: insights.length,
      itemBuilder: (context, i) => _InsightCard(insight: insights[i]),
    );
  }
}

class _InsightCard extends StatelessWidget {
  const _InsightCard({required this.insight});

  final Insight insight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = severityColor(insight.severity);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(insightIcon(insight.icon), size: 19, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        insight.title,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13.5,
                          color: color,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        insight.severity.label,
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.bold,
                          color: color,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  insight.body,
                  style: TextStyle(
                    fontSize: 12.3,
                    height: 1.45,
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
