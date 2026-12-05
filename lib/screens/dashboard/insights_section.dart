part of '../dashboard_screen.dart';

/// الإحاطة الذكية والتنبؤ في لوحة القيادة: بطاقة الإحاطة أعلى
/// الشاشة، بطاقة التنبؤ، الرؤى الاستباقية، ومعاينة الرؤى
/// الذكية — منقولة حرفياً من الملف الأصلي.

extension _DashboardInsights on DashboardScreen {
  /// بطاقة إحاطة الذكاء: أعلى رؤية محسوبة تُعرض أول الشاشة
  /// بتأطير متدرج فاخر — التنبيهات الحرجة أولاً ثم التحذيرات
  /// ثم الإنجازات ثم المعلومات، ورسالة إيجابية عند غياب التنبيهات.
  Widget _aiBriefing(BuildContext context, IntelligenceReport? report) {
    final insights = report?.insights ?? const <Insight>[];
    Insight? top;
    const priority = [
      InsightSeverity.critical,
      InsightSeverity.warning,
      InsightSeverity.success,
      InsightSeverity.info,
    ];
    for (final s in priority) {
      for (final i in insights) {
        if (i.severity == s) {
          top = i;
          break;
        }
      }
      if (top != null) break;
    }
    if (top == null) {
      final k = report?.kpis;
      if (k == null || k.invoicesCount == 0) return const SizedBox.shrink();
      return AiBriefingCard(
        title: 'كل شيء تحت السيطرة',
        body:
            'لا توجد تنبيهات حالياً. واصل إصدار فواتيرك وسيعاد تحليل '
            'النشاط فوراً مع كل تحديث.',
        severity: InsightSeverity.success,
        onOpen: _goIntelligence,
      );
    }
    return AiBriefingCard(
      title: top.title,
      body: top.body,
      severity: top.severity,
      onOpen: _goIntelligence,
    );
  }

  Widget _forecastCard(BuildContext context, IntelligenceReport report) {
    final f = report.forecast!;
    final scheme = Theme.of(context).colorScheme;
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: 'تنبؤ ${f.nextPoint.labelWithYear}',
            icon: Icons.auto_graph_rounded,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      fmtMoney(f.forecastValue),
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: scheme.primary,
                      ),
                    ),
                    Text(
                      'النطاق: ${fmtCompact(f.lower)} — ${fmtCompact(f.upper)} • ثقة ${f.confidenceLabel}',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              ForecastMiniBadge(trendPct: f.trendPct),
            ],
          ),
        ],
      ),
    );
  }

  Widget _proactiveCard(BuildContext context, IntelligenceReport report) {
    final insights = report.proactive!.insights.take(2).toList();
    if (insights.isEmpty) return const SizedBox.shrink();
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: 'رؤى استباقية',
            icon: Icons.lightbulb_rounded,
            actionLabel: 'شاشة الذكاء',
            onAction: () => mainTabIndex.value = 4,
          ),
          const SizedBox(height: 8),
          for (final ins in insights)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    margin: const EdgeInsets.only(top: 2),
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: _severityColor(ins.severity),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          ins.title,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12.5,
                          ),
                        ),
                        Text(
                          ins.body,
                          style: TextStyle(
                            fontSize: 11,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                            height: 1.4,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Color _severityColor(InsightSeverity s) {
    switch (s) {
      case InsightSeverity.critical:
        return const Color(0xFFDC2626);
      case InsightSeverity.warning:
        return const Color(0xFFD97706);
      case InsightSeverity.success:
        return const Color(0xFF16A34A);
      case InsightSeverity.info:
        return const Color(0xFF0EA5E9);
    }
  }

  Widget _insightsPreview(BuildContext context, IntelligenceReport report) {
    final top = report.insights.take(2).toList();
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: 'رؤى ذكية',
            icon: Icons.auto_awesome,
            actionLabel: 'الكل',
            onAction: () => mainTabIndex.value = 4,
          ),
          const SizedBox(height: 6),
          for (final ins in top)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Icon(
                    Icons.circle,
                    size: 7,
                    color: _severityColor(ins.severity),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${ins.title} — ${ins.body}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        height: 1.4,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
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
