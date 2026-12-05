part of '../intelligence_screen.dart';

/// تبويب السوق الذكي: التدفق النقدي المتوقع، نقاط العملاء،
/// توصيات التسعير، الأصناف المُشتراة معاً، وتدقيق الترقيم —
/// منقول حرفياً من الملف الأصلي.

// ==================== تبويب السوق الذكي (جديد 2.3) ====================

/// تبويب السوق الذكي: التدفق النقدي المتوقع، نقاط العملاء،
/// توصيات التسعير، الأصناف المُشتراة معاً، وتدقيق الترقيم —
/// كل الأقسام تُحسب محلياً من بيانات المستخدم دون إنترنت.
class _MarketTab extends StatelessWidget {
  const _MarketTab({required this.report});

  final IntelligenceReport report;

  @override
  Widget build(BuildContext context) {
    final hasMarketData =
        report.cashflow != null ||
        report.customers != null ||
        report.pricing != null;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        // 1) التدفق النقدي المتوقع.
        if (report.cashflow != null && !report.cashflow!.isEmpty)
          _CashFlowCard(forecast: report.cashflow!)
        else
          _SectionCard(
            title: 'التدفق النقدي المتوقع',
            child: _emptyNote(context, 'لا توجد مستحقات مفتوحة — التدفق نظيف'),
          ),
        const SizedBox(height: 12),
        // 2) نقاط العملاء.
        if (report.customers != null && !report.customers!.isEmpty)
          _CustomerScoresCard(report: report.customers!),
        const SizedBox(height: 12),
        // 3) توصيات التسعير.
        if (report.pricing != null && !report.pricing!.isEmpty)
          _PricingCard(report: report.pricing!),
        const SizedBox(height: 12),
        // 4) الأصناف المُشتراة معاً.
        if (report.bundles != null && report.bundles!.isNotEmpty)
          _BundlesCard(pairs: report.bundles!),
        const SizedBox(height: 12),
        // 5) تدقيق الترقيم.
        if (report.sequenceIssues != null && report.sequenceIssues!.isNotEmpty)
          _SequenceCard(gaps: report.sequenceIssues!)
        else
          _SectionCard(
            title: 'تدقيق الترقيم',
            child: _emptyNote(context, 'ترقيم مستنداتك متسلسل سليم'),
          ),
        if (!hasMarketData) ...[
          const SizedBox(height: 12),
          InfoBanner(
            message:
                'السوق الذكي يبدأ التحليل تلقائياً مع فواتيرك: توقع '
                'التحصيل، تقييم العملاء، تحليل الأسعار، وأزواج '
                'الأصناف المترابطة.',
            icon: Icons.auto_awesome_rounded,
          ),
        ],
      ],
    );
  }

  Widget _emptyNote(BuildContext context, String text) {
    final scheme = Theme.of(context).colorScheme;
    return Text(
      text,
      style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
    );
  }
}

/// بطاقة التدفق النقدي المتوقع (4 أسابيع، لكل عملة على حدة).
class _CashFlowCard extends StatelessWidget {
  const _CashFlowCard({required this.forecast});

  final CashFlowForecast forecast;

  Color _probColor() => const Color(0xFF2563EB);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final currencies = forecast.currenciesSorted;
    return _SectionCard(
      title: 'التدفق النقدي المتوقع (4 أسابيع)',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'محسوب من ${forecast.openCount} مستند مفتوح باحتمالات '
            'حسب عمر كل دين: 85% حتى 30 يوماً، 70% حتى 60، 50% حتى 90، '
            'وثم 30% — لا يُجمع مبلغ من عملتين مختلفتين أبداً.',
            style: TextStyle(
              fontSize: 11,
              height: 1.5,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          for (final w in forecast.weeks)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Container(
                    width: 92,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: _probColor().withValues(alpha: 0.09),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      w.label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: _probColor(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: w.expectedByCurrency.isEmpty
                        ? Text(
                            '—',
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          )
                        : Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              for (final e in w.expectedByCurrency.entries)
                                Text(
                                  '${fmtMoney(e.value)} '
                                  '${CashFlowForecast.labelOf(e.key)}',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.bold,
                                    color: scheme.onSurface,
                                  ),
                                ),
                            ],
                          ),
                  ),
                  if (w.docsByCurrency.isNotEmpty)
                    Text(
                      '${w.docsByCurrency.values.fold<int>(0, (a, b) => a + b)} '
                      'مستند',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          const Divider(height: 18),
          for (final c in currencies) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    'إجمالي المتوقع (${CashFlowForecast.labelOf(c)})',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Text(
                  fmtMoney(forecast.expectedByCurrency[c] ?? 0),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: scheme.primary,
                  ),
                ),
              ],
            ),
            if ((forecast.atRiskByCurrency[c] ?? 0) > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'عالق فوق 90 يوماً (خارج التوقع)',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: statusColor(PaymentStatus.unpaid),
                        ),
                      ),
                    ),
                    Text(
                      fmtMoney(forecast.atRiskByCurrency[c]!),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: statusColor(PaymentStatus.unpaid),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// بطاقة نقاط العملاء.
class _CustomerScoresCard extends StatelessWidget {
  const _CustomerScoresCard({required this.report});

  final CustomerScoringReport report;

  Color _tierColor(String key) {
    switch (key) {
      case 'gold':
        return AppTheme.gold;
      case 'green':
        return const Color(0xFF16A34A);
      case 'blue':
        return const Color(0xFF2563EB);
      case 'red':
        return const Color(0xFFDC2626);
      case 'purple':
        return const Color(0xFF8B5CF6);
      default:
        return const Color(0xFF64748B);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shown = report.customers.take(6).toList();
    return _SectionCard(
      title: 'نقاط العملاء الذكية (RFM + الانضباط)',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _TierPill(
                label: 'مميز: ${report.countVip}',
                color: _tierColor('gold'),
              ),
              const SizedBox(width: 8),
              _TierPill(
                label: 'مخاطر: ${report.countAtRisk}',
                color: _tierColor('red'),
              ),
              const SizedBox(width: 8),
              _TierPill(
                label: 'خامل: ${report.countDormant}',
                color: _tierColor('gray'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (final c in shown)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  SizedBox(
                    width: 40,
                    height: 40,
                    child: Stack(
                      children: [
                        Center(
                          child: Container(
                            width: 36,
                            height: 36,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _tierColor(
                                c.tier.colorKey,
                              ).withValues(alpha: 0.13),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              c.name.isNotEmpty ? c.name[0] : '؟',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: _tierColor(c.tier.colorKey),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                c.name,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: scheme.onSurface,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: _tierColor(
                                  c.tier.colorKey,
                                ).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                c.tier.label,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.bold,
                                  color: _tierColor(c.tier.colorKey),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${c.frequency} فاتورة • سداد '
                          '${(c.paidRatio * 100).round()}% • '
                          '${c.tier.recommendedAction}',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: scheme.onSurfaceVariant,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    children: [
                      Text(
                        '${c.score}',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: _tierColor(c.tier.colorKey),
                        ),
                      ),
                      Text(
                        '/100',
                        style: TextStyle(
                          fontSize: 9,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// حبوب فئة العميل.
class _TierPill extends StatelessWidget {
  const _TierPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.bold,
          color: color,
        ),
      ),
    );
  }
}

/// بطاقة توصيات التسعير.
class _PricingCard extends StatelessWidget {
  const _PricingCard({required this.report});

  final PricingReport report;

  Color _colorFor(String severityKey) {
    switch (severityKey) {
      case 'warning':
        return const Color(0xFFD97706);
      case 'info':
        return const Color(0xFF2563EB);
      default:
        return const Color(0xFF16A34A);
    }
  }

  IconData _iconFor(PriceAction action) {
    switch (action) {
      case PriceAction.underPriced:
        return Icons.trending_down_rounded;
      case PriceAction.driftingDown:
        return Icons.south_east_rounded;
      case PriceAction.driftingUp:
        return Icons.north_east_rounded;
      case PriceAction.psychRounding:
        return Icons.psychology_rounded;
      case PriceAction.volatile:
        return Icons.shuffle_rounded;
      case PriceAction.stable:
        return Icons.check_circle_outline_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // الأهم أولاً: غير المستقر فقط حتى 6 توصيات.
    final alerts = [
      for (final p in report.items)
        if (p.action != PriceAction.stable) p,
    ].take(6).toList();
    return _SectionCard(
      title: 'توصيات التسعير الذكية',
      child: alerts.isEmpty
          ? Text(
              'كل أسعارك المباعة مستقرة حول متوسطاتها التاريخية.',
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final p in alerts)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          _iconFor(p.action),
                          size: 18,
                          color: _colorFor(p.action.severityKey),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${p.label} — ${p.action.label}',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.bold,
                                        color: scheme.onSurface,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (p.action == PriceAction.psychRounding)
                                    GoldChip(
                                      label: fmtMoney(p.suggestedPrice),
                                      compact: true,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                p.hint,
                                style: TextStyle(
                                  fontSize: 11,
                                  height: 1.45,
                                  color: scheme.onSurfaceVariant,
                                ),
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
}

/// بطاقة الأصناف المُشتراة معاً.
class _BundlesCard extends StatelessWidget {
  const _BundlesCard({required this.pairs});

  final List<BundlePair> pairs;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _SectionCard(
      title: 'أصناف تُشترى معاً (البيع المتقاطع)',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final p in pairs.take(5))
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Icon(Icons.link_rounded, size: 18, color: scheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${p.labelA} + ${p.labelB}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                            color: scheme.onSurface,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          '${p.togetherCount} فواتير مشتركة • ثقة '
                          '${p.confidencePct.round()}% • رفع '
                          '${p.lift.toStringAsFixed(1)}×',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          Text(
            'اقترح الصنف الثاني تلقائياً عند إضافة الأول، أو أطلق حزمة '
            'بسعر خاص — الارتباط فوق 1 يعني أقوى من الصدفة.',
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// بطاقة تدقيق الترقيم.
class _SequenceCard extends StatelessWidget {
  const _SequenceCard({required this.gaps});

  final List<SequenceGap> gaps;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _SectionCard(
      title: 'تدقيق تسلسل الترقيم',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final g in gaps.take(4))
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        g.duplicates.isNotEmpty
                            ? Icons.copy_all_rounded
                            : Icons.fact_check_rounded,
                        size: 17,
                        color: g.duplicates.isNotEmpty
                            ? const Color(0xFFDC2626)
                            : const Color(0xFFD97706),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          g.hint,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (g.missing.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3, right: 25),
                      child: Text(
                        'مفقود: ${g.missing.take(8).join('، ')}',
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  if (g.duplicates.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3, right: 25),
                      child: Text(
                        'مكرر: ${g.duplicates.take(8).join('، ')}',
                        style: TextStyle(
                          fontSize: 11,
                          color: const Color(0xFFDC2626),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          Text(
            'الفجوة قد تعني مستنداً محذوفاً يدوياً — إن لم تكن متعمدة '
            'فراجع النسخ الاحتياطية قبل الاعتماد.',
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
