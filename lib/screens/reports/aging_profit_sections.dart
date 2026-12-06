part of '../reports_screen.dart';

/// أقسام أعمار الديون ولوحة الأرباح: بيانات الرسم وألوان الشرائح
/// وصفوف الأعمار وبطاقة الأرباح وصفوف المنتجات.
extension _ReportsAgingProfit on _ReportsScreenState {
  /// بيانات الرسم: حصص الشرائح بألوانها.
  List<(String, double, Color)> _agingChartData(AgingReport aging) {
    final buckets = AgingBucket.values;
    var maxAmount = 0.0;
    final amounts = <AgingBucket, double>{};
    for (final b in buckets) {
      var sum = 0.0;
      for (final e in aging.entries) {
        if (e.bucket == b) sum += e.amount;
      }
      amounts[b] = sum;
      if (sum > maxAmount) maxAmount = sum;
    }
    return [
      for (final b in buckets)
        (
          b.shortLabel,
          maxAmount > 0 ? (amounts[b] ?? 0) / maxAmount : 0.0,
          _bucketColor(b),
        ),
    ];
  }

  Color _bucketColor(AgingBucket b) {
    switch (b) {
      case AgingBucket.current:
        return const Color(0xFF16A34A);
      case AgingBucket.d30:
        return const Color(0xFF0EA5E9);
      case AgingBucket.d60:
        return const Color(0xFFD97706);
      case AgingBucket.d90:
        return const Color(0xFFEA580C);
      case AgingBucket.d90plus:
        return const Color(0xFFDC2626);
    }
  }

  Widget _agingRow(BuildContext context, AgingEntry e) {
    final scheme = Theme.of(context).colorScheme;
    final suffix = e.currency.isEmpty ? '' : ' ${e.currency}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              color: _bucketColor(e.bucket),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              e.bucket.label,
              style: TextStyle(fontSize: 12, color: scheme.onSurface),
            ),
          ),
          Text(
            '${e.docsCount} فاتورة',
            style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(width: 10),
          Text(
            '${fmtMoney(e.amount)}$suffix',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: _bucketColor(e.bucket),
            ),
          ),
        ],
      ),
    );
  }

  /// بطاقة لوحة الأرباح: الإجماليات + أعلى الأصناف ربحاً + الخاسرة.
  Widget _profitDashboardCard(BuildContext context, ProfitDashboard dashboard) {
    final scheme = Theme.of(context).colorScheme;
    const teal = Color(0xFF0F766E);
    const accent = Color(0xFF12B886);
    if (dashboard.isEmpty) {
      return SoftCard(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Center(
            child: Text(
              'لا توجد مبيعات بالتكلفة المعروفة لعرض الأرباح',
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
          ),
        ),
      );
    }
    return SoftCard(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.trending_up_rounded, color: teal, size: 20),
                const SizedBox(width: 8),
                const Text(
                  'الربح الإجمالي',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    'هامش ${(dashboard.totalMargin * 100).toStringAsFixed(1)}%',
                    style: const TextStyle(
                      color: teal,
                      fontWeight: FontWeight.bold,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _vatRowLine(
              'الإيراد',
              dashboard.totalRevenue,
              '',
              scheme.onSurface,
            ),
            _vatRowLine(
              'التكلفة',
              dashboard.totalCost,
              '',
              scheme.onSurfaceVariant,
            ),
            _vatRowLine(
              'صافي الربح',
              dashboard.totalProfit,
              '',
              dashboard.totalProfit >= 0 ? accent : scheme.error,
              bold: true,
            ),
            if (dashboard.unknownCostRevenue > 0)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  'إيراد بلا تكلفة معروفة: ${fmtMoney(dashboard.unknownCostRevenue)}',
                  style: TextStyle(fontSize: 11.5, color: scheme.tertiary),
                ),
              ),
            const SizedBox(height: 12),
            Text(
              'الأصناف الأعلى ربحاً',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            for (final r in dashboard.rows.take(5)) _profitRowLine(r, accent),
            if (dashboard.losses.isNotEmpty) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(
                    Icons.trending_down_rounded,
                    size: 16,
                    color: scheme.error,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'أصناف خاسرة (${dashboard.losses.length})',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: scheme.error,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              for (final r in dashboard.losses.take(5))
                _profitRowLine(r, scheme.error),
            ],
          ],
        ),
      ),
    );
  }

  Widget _profitRowLine(ProductProfitRow r, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(r.name, style: const TextStyle(fontSize: 12.5)),
          ),
          Expanded(
            flex: 2,
            child: Text(
              'ربح ${fmtMoney(r.profit)}',
              style: TextStyle(
                fontSize: 12.5,
                color: color,
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.end,
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              'هامش ${(r.margin * 100).toStringAsFixed(0)}%',
              style: TextStyle(fontSize: 12, color: color),
              textAlign: TextAlign.end,
            ),
          ),
        ],
      ),
    );
  }
}
