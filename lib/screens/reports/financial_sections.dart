part of '../reports_screen.dart';

/// أقسام التقارير المالية: ميزان المراجعة وقائمة الدخل والميزانية
/// العمومية وأقسامهما وتحذير الحسابات غير المصنفة.
extension _ReportsFinancial on _ReportsScreenState {
  /// بطاقة ميزان المراجعة: صفوف لكل عملة على حدة + مجاميع + حالة التوازن.
  Widget _trialBalanceCard(BuildContext context, TrialBalanceReport report) {
    final scheme = Theme.of(context).colorScheme;
    if (report.rows.isEmpty) {
      return SoftCard(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Center(
            child: Column(
              children: [
                Icon(
                  Icons.receipt_long_rounded,
                  size: 30,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(height: 6),
                Text(
                  'لا حركات دفترية في هذه الفترة — سجل دفعة أو مصروفاً أولاً',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final unbalanced = report.unbalancedCurrencies;
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // بطاقة الحالة العليا: توازن/تحذير.
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color:
                  (unbalanced.isEmpty
                          ? statusColor(PaymentStatus.paid)
                          : statusColor(PaymentStatus.unpaid))
                      .withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(
                  unbalanced.isEmpty
                      ? Icons.verified_rounded
                      : Icons.error_outline_rounded,
                  size: 16,
                  color: unbalanced.isEmpty
                      ? statusColor(PaymentStatus.paid)
                      : statusColor(PaymentStatus.unpaid),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    unbalanced.isEmpty
                        ? 'الميزان متوازن: مجموع المدين يساوي الدائن في كل عملة'
                        : 'تحذير: فرق في العملة ${unbalanced.join('، ')} '
                              '— يرجى مراجعة الحركات المكتوبة ناقصة',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: unbalanced.isEmpty
                          ? statusColor(PaymentStatus.paid)
                          : statusColor(PaymentStatus.unpaid),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // جدول لكل عملة على حدة — العملات لا تُخلط أبداً.
          for (final cur in report.currencies)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _trialBalanceTable(context, report, cur),
            ),
        ],
      ),
    );
  }

  Widget _trialBalanceTable(
    BuildContext context,
    TrialBalanceReport report,
    String cur,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final rows = report.rowsFor(cur);
    final totals = report.totalsFor(cur);
    final suffix = cur.isEmpty ? '' : ' $cur';
    final headStyle = TextStyle(
      fontSize: 10.5,
      fontWeight: FontWeight.bold,
      color: scheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            GoldChip(
              label: cur.isEmpty ? 'بدون عملة' : cur,
              icon: Icons.payments_rounded,
            ),
          ],
        ),
        const SizedBox(height: 8),
        // ترويسة الأعمدة.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Row(
            children: [
              Expanded(flex: 3, child: Text('الحساب', style: headStyle)),
              Expanded(
                flex: 2,
                child: Text(
                  'مدين',
                  style: headStyle,
                  textAlign: TextAlign.left,
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  'دائن',
                  style: headStyle,
                  textAlign: TextAlign.left,
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  'الصافي',
                  style: headStyle,
                  textAlign: TextAlign.left,
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 6),
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Text(
                    r.label,
                    style: TextStyle(fontSize: 12, color: scheme.onSurface),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    r.debitTotal > 0 ? '${fmtMoney(r.debitTotal)}$suffix' : '—',
                    style: TextStyle(fontSize: 11.5, color: scheme.onSurface),
                    textAlign: TextAlign.left,
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    r.creditTotal > 0
                        ? '${fmtMoney(r.creditTotal)}$suffix'
                        : '—',
                    style: TextStyle(fontSize: 11.5, color: scheme.onSurface),
                    textAlign: TextAlign.left,
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    r.netAbs <= 0.005
                        ? '0'
                        : '${fmtMoney(r.netAbs)}${r.net > 0 ? '' : ' (دائن)'}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: r.netAbs <= 0.005
                          ? scheme.onSurfaceVariant
                          : scheme.primary,
                    ),
                    textAlign: TextAlign.left,
                  ),
                ),
              ],
            ),
          ),
        const Divider(height: 8),
        // صف المجاميع + حالة التوازن لهذه العملة.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: Text(
                  'المجموع (${totals.rowsCount} حساب)',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  '${fmtMoney(totals.debitTotal)}$suffix',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.left,
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  '${fmtMoney(totals.creditTotal)}$suffix',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.left,
                ),
              ),
              Expanded(
                flex: 2,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      totals.isBalanced
                          ? Icons.check_circle_outline_rounded
                          : Icons.warning_amber_rounded,
                      size: 13,
                      color: totals.isBalanced
                          ? statusColor(PaymentStatus.paid)
                          : statusColor(PaymentStatus.unpaid),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        totals.isBalanced
                            ? 'متوازن'
                            : 'فرق ${fmtMoney(totals.difference.abs())}$suffix',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                          color: totals.isBalanced
                              ? statusColor(PaymentStatus.paid)
                              : statusColor(PaymentStatus.unpaid),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------- بطاقات قائمة الدخل والميزانية (جديد 2.2.0) ----------

  /// بطاقة قائمة الدخل: إيرادات ومصروفات وصافي الربح لعملة واحدة.
  Widget _incomeStatementCard(
    BuildContext context,
    List<JournalEntry> entries,
    String cur,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final st = buildIncomeStatement(entries, currency: cur, toIso: null);
    if (st.isEmpty) return const SizedBox.shrink();
    final suffix = cur.isEmpty ? '' : ' $cur';
    final profit = st.netProfit;
    final profitColor = profit >= 0
        ? statusColor(PaymentStatus.paid)
        : statusColor(PaymentStatus.unpaid);
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GoldChip(
                label: cur.isEmpty ? 'بدون عملة' : cur,
                icon: Icons.payments_rounded,
              ),
              const SizedBox(width: 8),
              Text(
                'قائمة الدخل',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.bold,
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _statementSection(
            context,
            title: 'الإيرادات',
            lines: st.revenueLines,
            suffix: suffix,
          ),
          if (st.hasUnclassified) ...[
            const SizedBox(height: 6),
            _unclassifiedWarning(context, st.unclassified, suffix),
          ],
          const Divider(height: 14),
          _statementSection(
            context,
            title: 'المصروفات',
            lines: st.expenseLines,
            suffix: suffix,
          ),
          const Divider(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  'صافي الربح (${profit >= 0 ? 'ربح' : 'خسارة'})',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Text(
                '${fmtMoney(profit.abs())}$suffix',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: profitColor,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// بطاقة الميزانية العمومية: أصول والتزامات وحقوق ملكية لعملة واحدة.
  Widget _balanceSheetCard(
    BuildContext context,
    List<JournalEntry> entries,
    String cur,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final bs = buildBalanceSheet(entries, currency: cur, toIso: null);
    if (bs.isEmpty) return const SizedBox.shrink();
    final suffix = cur.isEmpty ? '' : ' $cur';
    final balanced = bs.isBalanced;
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GoldChip(
                label: cur.isEmpty ? 'بدون عملة' : cur,
                icon: Icons.payments_rounded,
              ),
              const SizedBox(width: 8),
              Text(
                'الميزانية العمومية',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.bold,
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _statementSection(
            context,
            title: 'الأصول',
            lines: bs.assetLines,
            suffix: suffix,
          ),
          const Divider(height: 14),
          _statementSection(
            context,
            title: 'الالتزامات',
            lines: bs.liabilityLines,
            suffix: suffix,
          ),
          const Divider(height: 14),
          _statementSection(
            context,
            title: 'حقوق الملكية',
            lines: bs.equityLines,
            suffix: suffix,
          ),
          if (bs.hasUnclassified) ...[
            const SizedBox(height: 6),
            _unclassifiedWarning(context, bs.unclassified, suffix),
          ],
          const Divider(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'ناتج الفترة (ربح/خسارة متراكم)',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                Text(
                  '${fmtMoney(bs.netIncomeToDate.abs())}$suffix'
                  '${bs.netIncomeToDate >= 0 ? '' : ' (خسارة)'}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: bs.netIncomeToDate >= 0
                        ? statusColor(PaymentStatus.paid)
                        : statusColor(PaymentStatus.unpaid),
                  ),
                ),
              ],
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  'إجمالي الالتزامات + حقوق الملكية',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Text(
                '${fmtMoney(bs.totalLiabilitiesAndEquity)}$suffix',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color:
                  (balanced
                          ? statusColor(PaymentStatus.paid)
                          : statusColor(PaymentStatus.unpaid))
                      .withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(
                  balanced
                      ? Icons.verified_rounded
                      : Icons.error_outline_rounded,
                  size: 15,
                  color: balanced
                      ? statusColor(PaymentStatus.paid)
                      : statusColor(PaymentStatus.unpaid),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    balanced
                        ? 'متوازنة: الأصول = الالتزامات + حقوق الملكية '
                              '(${fmtMoney(bs.totalAssets)}$suffix)'
                        : 'فرق توازن ${fmtMoney(bs.balanceDifference.abs())}'
                              '$suffix — مراجعة الحسابات غير المصنفة أو القيود '
                              'الناقصة مطلوبة (لا تسوية صامتة)',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: balanced
                          ? statusColor(PaymentStatus.paid)
                          : statusColor(PaymentStatus.unpaid),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// قسم مصروف/إيراد داخل القائمة: صفوف الحسابات + المجموع.
  Widget _statementSection(
    BuildContext context, {
    required String title,
    required List<StatementLine> lines,
    required String suffix,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final total = lines.fold(0.0, (s, l) => s + l.amount);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.bold,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        if (lines.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 8),
            child: Text(
              'لا بنود في هذه الفترة',
              style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
            ),
          )
        else
          for (final l in lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l.amount < 0 ? '${l.label} (عكس الاتجاه)' : l.label,
                      style: TextStyle(fontSize: 12, color: scheme.onSurface),
                    ),
                  ),
                  Text(
                    '${fmtMoney(l.amount.abs())}$suffix',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: scheme.onSurface,
                      fontWeight: l.amount < 0
                          ? FontWeight.w600
                          : FontWeight.normal,
                    ),
                  ),
                ],
              ),
            ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'المجموع',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              Text(
                '${fmtMoney(total)}$suffix',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.bold,
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// تحذير صريح بالحسابات غير المصنفة — بلا تخمين ولا إخفاء.
  Widget _unclassifiedWarning(
    BuildContext context,
    List<StatementLine> lines,
    String suffix,
  ) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: statusColor(PaymentStatus.partial).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(
            Icons.help_outline_rounded,
            size: 15,
            color: statusColor(PaymentStatus.partial),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'حسابات غير مصنفة في الدليل: '
              '${lines.map((l) => l.label).join('، ')} '
              '— صنّفها من دليل الحسابات لتظهر في موضعها الصحيح',
              style: TextStyle(
                fontSize: 10.5,
                color: statusColor(PaymentStatus.partial),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
