part of '../intelligence_screen.dart';

/// تبويب التصنيف: تصنيف الأصناف ABC وسرعة الدوران والنمط
/// الأسبوعي مع دالتي ألوان الفئة والسرعة — منقول حرفياً.

// ==================== تبويب التصنيف (جديد في 1.4) ====================

/// لون فئة ABC.
Color abcColor(ItemAbcClass c) {
  switch (c) {
    case ItemAbcClass.a:
      return const Color(0xFF0F766E);
    case ItemAbcClass.b:
      return const Color(0xFFD97706);
    case ItemAbcClass.c:
      return const Color(0xFF64748B);
  }
}

/// لون سرعة الدوران.
Color speedColor(TurnoverSpeed s) {
  switch (s) {
    case TurnoverSpeed.fast:
      return const Color(0xFF16A34A);
    case TurnoverSpeed.medium:
      return const Color(0xFF0F766E);
    case TurnoverSpeed.slow:
      return const Color(0xFFD97706);
    case TurnoverSpeed.dead:
      return const Color(0xFFDC2626);
  }
}

/// تبويب التصنيف: تصنيف الأصناف ABC + النمط الأسبوعي + زر التقرير.
class _ClassificationTab extends StatelessWidget {
  const _ClassificationTab({required this.report});

  final IntelligenceReport report;

  @override
  Widget build(BuildContext context) {
    final classes = report.classification;
    final weekday = report.weekday;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (classes != null && !classes.isEmpty) ...[
            _AbcSummaryCard(classes: classes),
            const SizedBox(height: 12),
            _ClassifiedItemsCard(classes: classes, report: report),
            const SizedBox(height: 12),
          ] else
            _SectionCard(
              title: 'تصنيف الأصناف ABC',
              child: Text(
                'تصنيف الأصناف يبدأ تلقائياً مع أول فاتورة تحتوي '
                'أصنافاً: يقسم أصنافك ثلاث فئات حسب مبدأ باريتو '
                '(A تصنع معظم الإيراد، B متوسطة، C هامشية)، ويقيس '
                'سرعة دوران كل صنف ويكشف الراكد.',
                style: TextStyle(
                  fontSize: 12.3,
                  height: 1.5,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          const SizedBox(height: 12),
          if (weekday != null)
            _WeekdayCard(weekday: weekday)
          else
            _SectionCard(
              title: 'النمط الأسبوعي',
              child: Text(
                'النمط الأسبوعي يحتاج فواتير في آخر 12 أسبوعاً — '
                'يصدر ثم يظهر توزيع نشاطك على أيام الأسبوع '
                'واليوم الأنشط تلقائياً.',
                style: TextStyle(
                  fontSize: 12.3,
                  height: 1.5,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// بطاقة ملخص الفئات الثلاث (A/B/C) مع حصصها من الإيراد.
class _AbcSummaryCard extends StatelessWidget {
  const _AbcSummaryCard({required this.classes});

  final ItemClassReport classes;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget chip(String cls, int count, double share, Color color) {
      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color.withValues(alpha: 0.45)),
          ),
          child: Column(
            children: [
              Text(
                'فئة $cls',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: color,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '$count صنف',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
              Text(
                '${(share * 100).round()}% من الإيراد',
                style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );
    }

    return Row(
      children: [
        chip('A', classes.countA, classes.shareA, abcColor(ItemAbcClass.a)),
        const SizedBox(width: 8),
        chip('B', classes.countB, classes.shareB, abcColor(ItemAbcClass.b)),
        const SizedBox(width: 8),
        chip('C', classes.countC, classes.shareC, abcColor(ItemAbcClass.c)),
      ],
    );
  }
}

/// بطاقة قائمة الأصناف المصنفة: الفئة، سرعة الدوران، الإيراد، آخر بيع.
class _ClassifiedItemsCard extends StatelessWidget {
  const _ClassifiedItemsCard({required this.classes, required this.report});

  final ItemClassReport classes;
  final IntelligenceReport report;

  String _lastSoldText(DateTime? lastSold) {
    if (lastSold == null) return '—';
    final days = report.generatedAt.difference(lastSold).inDays;
    if (days <= 0) return 'اليوم';
    if (days == 1) return 'أمس';
    if (days < 60) return 'قبل $days يوماً';
    return 'قبل ${(days / 30).round()} شهراً';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shown = classes.items.length > 12
        ? classes.items.sublist(0, 12)
        : classes.items;
    return _SectionCard(
      title: 'الأصناف حسب الإيراد والفئة',
      child: Column(
        children: [
          for (final e in shown)
            Container(
              margin: const EdgeInsets.only(bottom: 7),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: abcColor(e.abc).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: abcColor(e.abc).withValues(alpha: 0.5),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      e.abcLabel,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: abcColor(e.abc),
                      ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          e.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 12.5,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: speedColor(
                                  e.speed,
                                ).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                e.speedLabel,
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w600,
                                  color: speedColor(e.speed),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '${(e.revenueShare * 100).round()}% • '
                              'آخر بيع: ${_lastSoldText(e.lastSold)}',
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
                  const SizedBox(width: 6),
                  Text(
                    fmtMoney(e.revenue),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          if (classes.items.length > 12)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '+ ${classes.items.length - 12} صنفاً آخر ضمن التصنيف',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            ),
          if (classes.deadLabels.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: const Color(0xFFDC2626).withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: const Color(0xFFDC2626).withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.inventory_2_rounded,
                    size: 16,
                    color: Color(0xFFDC2626),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'أصناف راكدة (45 يوماً بلا بيع): '
                      '${classes.deadLabels.join('، ')}',
                      style: const TextStyle(fontSize: 11.5, height: 1.4),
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

/// بطاقة النمط الأسبوعي: أعمدة الأيام السبعة + الجملة التلخيصية.
class _WeekdayCard extends StatelessWidget {
  const _WeekdayCard({required this.weekday});

  final WeekdayPattern weekday;

  Color get _strengthColor => weekday.strengthLabel == 'واضح'
      ? const Color(0xFF16A34A)
      : (weekday.strengthLabel == 'متوسط'
            ? const Color(0xFF0F766E)
            : const Color(0xFF64748B));

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final maxRev = weekday.days.fold<double>(
      0.000001,
      (m, d) => d.revenue > m ? d.revenue : m,
    );
    return _SectionCard(
      title: 'النمط الأسبوعي — آخر ${weekday.windowDays} يوماً',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'قوة النمط: ${weekday.strengthLabel}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: _strengthColor,
                ),
              ),
              const Spacer(),
              Text(
                '${weekday.invoicesCount} فاتورة في النافذة',
                style: TextStyle(
                  fontSize: 10.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 96,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < weekday.days.length; i++) ...[
                  if (i > 0) const SizedBox(width: 5),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          '${(weekday.days[i].share * 100).round()}%',
                          style: TextStyle(
                            fontSize: 8.5,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Container(
                          height: 6 + 52 * (weekday.days[i].revenue / maxRev),
                          decoration: BoxDecoration(
                            color: weekday.days[i].revenue > 0
                                ? Theme.of(context).colorScheme.primary
                                : scheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          weekday.days[i].label,
                          style: TextStyle(
                            fontSize: 8.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              weekday.summary,
              style: const TextStyle(fontSize: 11.8, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}
