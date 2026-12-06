part of '../dashboard_screen.dart';

/// بطاقات الأرقام في لوحة القيادة: ملخص اليوم مع مشاركة ملخص
/// الأسبوع، بطاقة إيراد الشهر الكبرى، وأسطر المستحقات
/// والمتأخرات — منقولة حرفياً من الملف الأصلي.

extension _DashboardStatCards on DashboardScreen {
  Widget _todayCard(BuildContext context, List<InvoiceDoc> docs) {
    final t = TodaySummary.of(docs);
    final scheme = Theme.of(context).colorScheme;
    Widget cell(String label, String value, Color c) => Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: c,
            ),
          ),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(fontSize: 11)),
        ],
      ),
    );
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(title: 'اليوم'),
          const SizedBox(height: 10),
          Row(
            children: [
              cell('فواتير', fmtInt(t.count), scheme.primary),
              cell(
                'مبيعات ${t.currency}'.trim(),
                fmtMoney(t.total),
                scheme.primary,
              ),
              cell('محصّل', fmtMoney(t.collected), const Color(0xFF059669)),
              cell('آجل', fmtMoney(t.remaining), const Color(0xFFDC2626)),
            ],
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              onPressed: () {
                // تسجيل عرض الملخص الأسبوعي لإعادة ضبط مؤقت التذكير المحلي.
                context.read<SettingsProvider>().recordWeeklySummaryShown();
                SharePlus.instance.share(
                  ShareParams(
                    text: WeeklySummary.of(docs).toText(
                      orgName: context.read<SettingsProvider>().org.name,
                    ),
                    title: 'ملخص الأسبوع',
                  ),
                );
              },
              icon: const Icon(Icons.ios_share_rounded, size: 16),
              label: const Text('مشاركة ملخص الأسبوع'),
            ),
          ),
          if (t.mixedCurrencies)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'عملات متعددة اليوم: الأرقام لعملة الأكثر استخداماً فقط',
                style: TextStyle(fontSize: 10.5),
              ),
            ),
        ],
      ),
    );
  }

  Widget _revenueHero(
    BuildContext context,
    Kpis? kpis,
    List<MonthlyPoint> monthly,
  ) {
    final values = [for (final p in monthly) p.revenue];
    final monthRevenue = kpis?.currentMonthRevenue ?? 0;
    final collected = kpis?.collected ?? 0;
    final billed = kpis?.revenueTotal ?? 0;
    final rate = billed > 0 ? collected / billed : 0.0;
    return HeroKpiCard(
      title: 'إيراد هذا الشهر',
      value: fmtMoney(monthRevenue),
      valueWidget: AnimatedNumber(
        value: monthRevenue,
        format: (v) => fmtMoney(v),
        style: const TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.bold,
          color: Colors.white,
          height: 1.15,
        ),
      ),
      subtitle: kpis == null || kpis.invoicesCount == 0
          ? 'أصدر أول فاتورة وابدأ رحلة التحليل'
          : 'إجمالي الفوترة: ${fmtMoney(billed)} • المحصّل: ${fmtMoney(collected)}',
      icon: Icons.trending_up_rounded,
      trailing: values.length >= 2
          // أبيض صريح: البطاقة بتدرج أخضر داكن — الأبيض هو المقروء هنا
          // في الوضعين الفاتح والداكن معاً.
          ? SparklineChart(
              values: values,
              width: 110,
              height: 34,
              color: Colors.white,
            )
          : null,
      progress: rate,
      progressLabel: 'نسبة التحصيل: ${(rate * 100).round()}%',
    );
  }

  Widget _dueRow(BuildContext context, String label, double value) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
          ),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            fmtMoney(value),
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 14,
              color: Color(0xFFDC2626),
            ),
          ),
        ),
      ],
    );
  }

  Widget _overdueRow(BuildContext context, IntelligenceReport? report) {
    final k = report?.kpis;
    final count = k?.overdueCount ?? 0;
    final amount = k?.overdueAmount ?? 0;
    return Row(
      children: [
        Expanded(
          child: Text(
            'متأخرات +30 يوماً',
            style: TextStyle(
              fontSize: 12.5,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            count == 0
                ? 'لا يوجد'
                : '${fmtInt(count)} فاتورة • ${fmtMoney(amount)}',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 12.5,
              color: count == 0
                  ? statusColor(PaymentStatus.paid)
                  : statusColor(PaymentStatus.unpaid),
            ),
          ),
        ),
      ],
    );
  }
}
