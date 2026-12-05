part of '../intelligence_screen.dart';

/// تبويب نظرة عامة: بطاقة صحة النشاط، شبكة بطاقات المؤشرات،
/// بطاقة التنبؤ، حالات السداد، وأعلى العملاء والأصناف —
/// منقول حرفياً من الملف الأصلي.

// ==================== تبويب نظرة عامة ====================

class _OverviewTab extends StatelessWidget {
  const _OverviewTab({required this.report});

  final IntelligenceReport report;

  @override
  Widget build(BuildContext context) {
    final kpis = report.kpis;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (report.health != null) _HealthCard(health: report.health!),
          const SizedBox(height: 12),
          _KpiGrid(kpis: kpis),
          const SizedBox(height: 12),
          _SectionCard(
            title: 'الإيراد الشهري — آخر 6 أشهر',
            child: MonthlyBarsChart(points: report.monthly),
          ),
          const SizedBox(height: 12),
          if (report.forecast != null)
            _ForecastCard(forecast: report.forecast!),
          const SizedBox(height: 12),
          _SectionCard(
            title: 'حالات السداد',
            child: Row(
              children: [
                _PaymentPill(
                  label: 'مسددة',
                  count: kpis.paidCount,
                  color: statusColor(PaymentStatus.paid),
                ),
                const SizedBox(width: 8),
                _PaymentPill(
                  label: 'جزئية',
                  count: kpis.partialCount,
                  color: statusColor(PaymentStatus.partial),
                ),
                const SizedBox(width: 8),
                _PaymentPill(
                  label: 'غير مسددة',
                  count: kpis.unpaidCount,
                  color: statusColor(PaymentStatus.unpaid),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _TopClientsCard(clients: report.topClients, total: kpis.revenueTotal),
          const SizedBox(height: 12),
          _TopItemsCard(items: report.topItems),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              'القيم بالعملة المدخلة في المستندات. التحليل يُحسب '
              'محلياً على جهازك لحظة تحديث البيانات.',
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// بطاقة مؤشر الصحة: دائرة الدرجة + مكوناتها الأربعة.
class _HealthCard extends StatelessWidget {
  const _HealthCard({required this.health});

  final HealthScore health;

  Color get _color {
    if (health.score >= 85) return const Color(0xFF16A34A);
    if (health.score >= 70) return const Color(0xFF0F766E);
    if (health.score >= 50) return const Color(0xFFD97706);
    return const Color(0xFFDC2626);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 92,
            height: 92,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 92,
                  height: 92,
                  child: CircularProgressIndicator(
                    value: health.score / 100,
                    strokeWidth: 9,
                    strokeCap: StrokeCap.round,
                    backgroundColor: scheme.outlineVariant,
                    color: _color,
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${health.score}',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: _color,
                      ),
                    ),
                    Text(
                      'من 100',
                      style: TextStyle(
                        fontSize: 9.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.auto_awesome_rounded, size: 16, color: _color),
                    const SizedBox(width: 6),
                    Text(
                      'صحة النشاط: ${health.label}',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14.5,
                        color: _color,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _HealthBar(label: 'التحصيل', value: health.collectionPart),
                _HealthBar(label: 'النمو', value: health.growthPart),
                _HealthBar(label: 'النشاط', value: health.activityPart),
                _HealthBar(label: 'اكتمال البيانات', value: health.qualityPart),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HealthBar extends StatelessWidget {
  const _HealthBar({required this.label, required this.value});

  final String label;
  final double value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        children: [
          SizedBox(
            width: 92,
            child: Text(
              label,
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: value,
                minHeight: 6,
                backgroundColor: scheme.outlineVariant,
                color: scheme.primary,
              ),
            ),
          ),
          SizedBox(
            width: 36,
            child: Text(
              '${(value * 100).round()}%',
              textAlign: TextAlign.left,
              style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

/// شبكة بطاقات المؤشرات الرئيسية.
class _KpiGrid extends StatelessWidget {
  const _KpiGrid({required this.kpis});

  final Kpis kpis;

  @override
  Widget build(BuildContext context) {
    final growth = kpis.momGrowthPct;
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 1.75,
      children: [
        _KpiCard(
          label: 'إيراد الفواتير',
          value: fmtMoney(kpis.revenueTotal),
          icon: Icons.payments_rounded,
        ),
        _KpiCard(
          label: 'المحصّل',
          value: fmtMoney(kpis.collected),
          icon: Icons.savings_rounded,
          valueColor: statusColor(PaymentStatus.paid),
        ),
        _KpiCard(
          label: 'المتبقي المستحق',
          value: fmtMoney(kpis.outstanding),
          icon: Icons.hourglass_bottom_rounded,
          valueColor: kpis.outstanding > 0
              ? statusColor(PaymentStatus.unpaid)
              : statusColor(PaymentStatus.paid),
        ),
        _KpiCard(
          label: 'متوسط الفاتورة',
          value: fmtMoney(kpis.avgInvoiceValue),
          icon: Icons.receipt_long_rounded,
        ),
        _KpiCard(
          label: 'إيراد هذا الشهر',
          value: fmtMoney(kpis.currentMonthRevenue),
          icon: Icons.calendar_month_rounded,
          hint: growth == null
              ? 'لا مقارنة بعد'
              : growth >= 0
              ? 'نمو ${growth.round()}%'
              : 'تراجع ${growth.abs().round()}%',
          hintColor: growth == null
              ? null
              : growth >= 0
              ? const Color(0xFF16A34A)
              : const Color(0xFFDC2626),
        ),
        _KpiCard(
          label: 'ضريبة مسجلة',
          value: fmtMoney(kpis.vatTotal),
          icon: Icons.receipt_rounded,
        ),
      ],
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.label,
    required this.value,
    required this.icon,
    this.valueColor,
    this.hint,
    this.hintColor,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color? valueColor;
  final String? hint;
  final Color? hintColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: valueColor ?? scheme.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: valueColor ?? scheme.onSurface,
              ),
            ),
          ),
          if (hint != null)
            Text(
              hint!,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: hintColor ?? scheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

class _PaymentPill extends StatelessWidget {
  const _PaymentPill({
    required this.label,
    required this.count,
    required this.color,
  });

  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Column(
          children: [
            Text(
              '$count',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ForecastCard extends StatelessWidget {
  const _ForecastCard({required this.forecast});

  final ForecastResult forecast;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final trend = forecast.trendPct;
    return _SectionCard(
      title: 'التنبؤ الذكي — ${forecast.nextPoint.labelWithYear}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ForecastLineChart(history: forecast.history, forecast: forecast),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  'المتوقع: ${fmtMoney(forecast.forecastValue)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  'الثقة: ${forecast.confidenceLabel}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: scheme.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'النطاق المرجح: ${fmtMoney(forecast.lower)} - '
            '${fmtMoney(forecast.upper)}'
            '${trend == null
                ? ''
                : trend >= 0
                ? ' • الاتجاه صاعد ${trend.round()}%'
                : ' • الاتجاه هابط ${trend.abs().round()}%'}',
            style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
          ),
          Text(
            'الطريقة: ${forecast.methodNote}.',
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _TopClientsCard extends StatelessWidget {
  const _TopClientsCard({required this.clients, required this.total});

  final List<TopClientStats> clients;
  final double total;

  @override
  Widget build(BuildContext context) {
    if (clients.isEmpty) {
      return const SizedBox.shrink();
    }
    return _SectionCard(
      title: 'أعلى العملاء حسب الإيراد',
      child: Column(
        children: [
          for (var i = 0; i < clients.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '${i + 1}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          clients[i].name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          '${clients[i].docsCount} فاتورة'
                          '${total > 0 ? ' • ${(clients[i].total / total * 100).round()}% من الإيراد' : ''}',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    fmtMoney(clients[i].total),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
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

class _TopItemsCard extends StatelessWidget {
  const _TopItemsCard({required this.items});

  final List<TopItemStats> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const SizedBox.shrink();
    }
    return _SectionCard(
      title: 'أعلى الأصناف حسب الإيراد',
      child: Column(
        children: [
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Icon(
                    Icons.inventory_2_rounded,
                    size: 16,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          '${fmtQty(item.quantity)} قطعة'
                          '${item.docsCount > 0 ? ' • في ${item.docsCount} سطر' : ''}',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    fmtMoney(item.revenue),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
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
