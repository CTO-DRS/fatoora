part of '../reports_screen.dart';

/// أقسام ملخص الفترة: بطاقة أرقام الفترة لكل عملة وصفوف
/// المفاتيح والقيم.
extension _ReportsPeriod on _ReportsScreenState {
  Widget _periodCard(BuildContext context, PeriodStats s, String cur) {
    final scheme = Theme.of(context).colorScheme;
    final suffix = cur.isEmpty ? '' : ' $cur';
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SectionHeader(title: 'أرقام الفترة'),
              const Spacer(),
              GoldChip(
                label: cur.isEmpty ? 'بدون عملة' : cur,
                icon: Icons.payments_rounded,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _bigStat(
                  context,
                  'الإيراد',
                  '${fmtMoney(s.revenue)}$suffix',
                  scheme.primary,
                ),
              ),
              Expanded(
                child: _bigStat(
                  context,
                  'المحصّل',
                  '${fmtMoney(s.collected)}$suffix',
                  statusColor(PaymentStatus.paid),
                ),
              ),
              Expanded(
                child: _bigStat(
                  context,
                  'المتبقي',
                  '${fmtMoney(s.outstanding)}$suffix',
                  statusColor(PaymentStatus.unpaid),
                ),
              ),
            ],
          ),
          const Divider(height: 18),
          _kvRow(context, 'عدد الفواتير', '${s.invoicesCount}'),
          _kvRow(context, 'متوسط الفاتورة', '${fmtMoney(s.avgInvoice)}$suffix'),
          _kvRow(
            context,
            'ضريبة القيمة المضافة',
            '${fmtMoney(s.vatCollected)}$suffix',
          ),
          if (s.discounts > 0)
            _kvRow(context, 'الخصومات', '${fmtMoney(s.discounts)}$suffix'),
          if (s.quotationsCount > 0)
            _kvRow(
              context,
              'عروض الأسعار',
              '${s.quotationsCount} • ${fmtMoney(s.quotationsValue)}$suffix',
            ),
          if (s.paymentsByMethod.isNotEmpty)
            for (final entry in s.paymentsByMethod.entries)
              _kvRow(
                context,
                'تحصيل ${entry.key.label}',
                '${fmtMoney(entry.value)}$suffix',
              ),
        ],
      ),
    );
  }

  Widget _bigStat(
    BuildContext context,
    String label,
    String value,
    Color color,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ),
      ],
    );
  }

  Widget _kvRow(BuildContext context, String k, String v) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              k,
              style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
            ),
          ),
          Text(
            v,
            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }
}
