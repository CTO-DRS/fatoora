import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../accounting/financial_statements.dart';
import '../accounting/trial_balance.dart';
import '../database/db_helper.dart';
import '../intelligence/aging_engine.dart' hide StatementLine;
import '../models/invoice.dart';
import '../models/journal.dart';
import '../models/payment.dart';
import '../intelligence/period_engine.dart';
import '../services/invoices_provider.dart';
import '../utils/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import '../widgets/ui_kit.dart';
import 'reports_pdf_screen.dart';
import '../security/access_control.dart';
import '../security/access_gate.dart';

/// مركز التقارير المحاسبية 2.0: أعمار الديون برسمها، ملخص الفترة
/// بنطاقات جاهزة، وكشوف حساب العملاء — كلها قابلة للتصدير PDF.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  PeriodRange _range = PeriodRange.thisMonth;
  String? _statementCustomer;

  // ---------- ميزان المراجعة (جديد 2.1.1) ----------
  PeriodRange _tbRange = PeriodRange.all;
  Future<List<JournalEntry>>? _tbFuture;
  String _tbKey = '';

  // ---------- القوائم المالية (جديد 2.2.0) ----------
  PeriodRange _fsRange = PeriodRange.all;
  Future<List<JournalEntry>>? _fsFuture;
  String _fsKey = '';

  @override
  void initState() {
    super.initState();
    _refreshTrialBalance(PeriodRange.all);
    _refreshStatements(PeriodRange.all);
  }

  /// تحميل حركات الدفتر للقوائم المالية — نفس فاصل النطاق الشامل (من، إلى].
  void _refreshStatements(PeriodRange range) {
    final (from, to) = range.bounds(DateTime.now());
    final isAll = range == PeriodRange.all;
    _fsFuture = DbHelper.instance.getJournal(
      fromIso: isAll ? null : from.toIso8601String(),
      toIso: isAll ? null : to.toIso8601String(),
      limit: 50000,
    );
  }

  /// تحميل حركات الدفتر للفترة المختارة — فاصل شامل للنطاق (من، إلى].
  void _refreshTrialBalance(PeriodRange range) {
    final (from, to) = range.bounds(DateTime.now());
    final isAll = range == PeriodRange.all;
    _tbFuture = DbHelper.instance.getJournal(
      fromIso: isAll ? null : from.toIso8601String(),
      toIso: isAll ? null : to.toIso8601String(),
      limit: 50000,
    );
  }

  /// مفاتيح إعادة التحميل: تغير النطاق أو تغير البيانات (دفعات جديدة…).
  String _tbDataKey(List<dynamic> docs) {
    var newest = '';
    for (final d in docs) {
      final u = (d.updatedAtIso ?? '') as String;
      if (u.compareTo(newest) > 0) newest = u;
    }
    return '$_tbRange|$newest';
  }

  List<String> _customerNames(List<dynamic> docs) {
    final out = <String>[];
    for (final d in docs) {
      final n = d.clientName as String;
      if (n.trim().isNotEmpty && !out.contains(n.trim())) out.add(n.trim());
    }
    out.sort();
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<InvoicesProvider>();
    final scheme = Theme.of(context).colorScheme;
    final docs = provider.allInvoices;
    // ميزان المراجعة: إعادة تحميل صامتة عند تغير البيانات أو النطاق.
    final tbKey = _tbDataKey(docs);
    if (_tbKey != tbKey) {
      _tbKey = tbKey;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() => _refreshTrialBalance(_tbRange));
        }
      });
    }
    final fsKey = _tbDataKey(docs);
    if (_fsKey != fsKey) {
      _fsKey = fsKey;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() => _refreshStatements(_fsRange));
        }
      });
    }
    final aging = AgingEngine.build(docs);
    final period = PeriodEngine.build(docs, range: _range);
    final customers = _customerNames(docs);
    if (_statementCustomer == null && customers.isNotEmpty) {
      _statementCustomer = customers.first;
    }

    return PermissionGate(
      permission: AppPermission.viewReports,
      title: 'التقارير',
      child: Scaffold(
        appBar: AppBar(
          title: const Text('التقارير المحاسبية'),
          backgroundColor: scheme.surface,
          foregroundColor: scheme.onSurface,
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            // ---------- أعمار الديون ----------
            SectionHeader(
              title: 'أعمار الديون',
              icon: Icons.hourglass_top_rounded,
              actionLabel: 'تصدير PDF',
              onAction: () => _openPdf(
                ReportsPdfScreen.aging(),
                errorIf: aging.isEmpty,
                emptyMsg: 'لا توجد مستحقات متأخرة لتقريرها',
              ),
            ),
            const SizedBox(height: 10),
            SoftCard(
              child: aging.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Center(
                        child: Column(
                          children: [
                            Icon(
                              Icons.verified_rounded,
                              color: statusColor(PaymentStatus.paid),
                              size: 30,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'كل الفواتير مسددة — لا ديون متأخرة',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.bold,
                                color: statusColor(PaymentStatus.paid),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AgingBarsChart(
                          data: _agingChartData(aging),
                          height: 120,
                        ),
                        const Divider(height: 20),
                        for (final e in aging.entries.take(8))
                          _agingRow(context, e),
                        if (aging.docs.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: statusColor(
                                PaymentStatus.unpaid,
                              ).withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.warning_amber_rounded,
                                  size: 16,
                                  color: statusColor(PaymentStatus.unpaid),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'أقدم فاتورة: ${aging.docs.first.doc.docNumber} '
                                    '(${aging.docs.first.ageDays} يوماً) — '
                                    '${fmtMoney(aging.docs.first.remaining)}${aging.docs.first.doc.currencySuffix}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: statusColor(PaymentStatus.unpaid),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
            const SizedBox(height: 20),

            // ---------- ملخص الفترة ----------
            SectionHeader(
              title: 'ملخص الفترة',
              icon: Icons.assessment_rounded,
              actionLabel: 'تصدير PDF',
              onAction: () => _openPdf(
                ReportsPdfScreen.period(range: _range),
                errorIf: period.isEmpty,
                emptyMsg: 'لا توجد بيانات في هذه الفترة',
              ),
            ),
            const SizedBox(height: 10),
            FilterPills<PeriodRange>(
              selected: _range,
              onSelect: (v) => setState(() => _range = v),
              items: const [
                (
                  PeriodRange.thisMonth,
                  'هذا الشهر',
                  Icons.calendar_view_month_rounded,
                ),
                (
                  PeriodRange.lastMonth,
                  'الشهر الماضي',
                  Icons.calendar_today_rounded,
                ),
                (PeriodRange.last30, '30 يوم', Icons.date_range_rounded),
                (
                  PeriodRange.last90,
                  '90 يوم',
                  Icons.calendar_view_week_rounded,
                ),
                (
                  PeriodRange.thisYear,
                  'هذه السنة',
                  Icons.calendar_view_day_rounded,
                ),
                (PeriodRange.all, 'الكل', Icons.all_inclusive_rounded),
              ],
            ),
            const SizedBox(height: 12),
            if (period.isEmpty)
              SoftCard(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: Text(
                      'لا توجد حركات في هذه الفترة',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              )
            else
              for (final cur in period.currencies)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _periodCard(
                    context,
                    period.statsByCurrency[cur]!,
                    cur,
                  ),
                ),
            const SizedBox(height: 8),

            // ---------- ميزان المراجعة (جديد 2.1.1) ----------
            SectionHeader(title: 'ميزان المراجعة', icon: Icons.balance_rounded),
            const SizedBox(height: 10),
            FilterPills<PeriodRange>(
              selected: _tbRange,
              onSelect: (v) {
                setState(() {
                  _tbRange = v;
                  _refreshTrialBalance(v);
                });
              },
              items: const [
                (
                  PeriodRange.thisMonth,
                  'هذا الشهر',
                  Icons.calendar_view_month_rounded,
                ),
                (PeriodRange.last30, '30 يوم', Icons.date_range_rounded),
                (
                  PeriodRange.last90,
                  '90 يوم',
                  Icons.calendar_view_week_rounded,
                ),
                (
                  PeriodRange.thisYear,
                  'هذه السنة',
                  Icons.calendar_view_day_rounded,
                ),
                (PeriodRange.all, 'الكل', Icons.all_inclusive_rounded),
              ],
            ),
            const SizedBox(height: 12),
            FutureBuilder<List<JournalEntry>>(
              future: _tbFuture,
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const SoftCard(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 22),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  );
                }
                final entries = snap.data ?? const [];
                final report = buildTrialBalance(entries);
                return _trialBalanceCard(context, report);
              },
            ),
            const SizedBox(height: 20),

            // ---------- قائمة الدخل والميزانية (جديد 2.2.0) ----------
            SectionHeader(
              title: 'قائمة الدخل والميزانية',
              icon: Icons.receipt_long_rounded,
            ),
            const SizedBox(height: 10),
            FilterPills<PeriodRange>(
              selected: _fsRange,
              onSelect: (v) {
                setState(() {
                  _fsRange = v;
                  _refreshStatements(v);
                });
              },
              items: const [
                (
                  PeriodRange.thisMonth,
                  'هذا الشهر',
                  Icons.calendar_view_month_rounded,
                ),
                (PeriodRange.last30, '30 يوم', Icons.date_range_rounded),
                (
                  PeriodRange.last90,
                  '90 يوم',
                  Icons.calendar_view_week_rounded,
                ),
                (
                  PeriodRange.thisYear,
                  'هذه السنة',
                  Icons.calendar_view_day_rounded,
                ),
                (PeriodRange.all, 'الكل', Icons.all_inclusive_rounded),
              ],
            ),
            const SizedBox(height: 12),
            FutureBuilder<List<JournalEntry>>(
              future: _fsFuture,
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const SoftCard(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 22),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  );
                }
                final entries = snap.data ?? const [];
                final currencies = currenciesIn(entries);
                if (currencies.isEmpty) {
                  return SoftCard(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      child: Center(
                        child: Text(
                          'لا حركات دفترية في هذه الفترة — القوائم تُبنى من '
                          'قيود المبيعات والمشتريات والمصروفات تلقائياً',
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  );
                }
                return Column(
                  children: [
                    for (final cur in currencies) ...[
                      _incomeStatementCard(context, entries, cur),
                      const SizedBox(height: 14),
                      _balanceSheetCard(context, entries, cur),
                      const SizedBox(height: 14),
                    ],
                  ],
                );
              },
            ),
            const SizedBox(height: 20),

            // ---------- كشف حساب عميل ----------
            SectionHeader(
              title: 'كشف حساب عميل',
              icon: Icons.assignment_rounded,
            ),
            const SizedBox(height: 10),
            SoftCard(
              child: customers.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Center(
                        child: Text(
                          'أصدر فاتورة باسم عميل أولاً ليظهر كشفه هنا',
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    )
                  : Column(
                      children: [
                        DropdownButtonFormField<String>(
                          value: _statementCustomer,
                          decoration: AppTheme.fieldOf(
                            context,
                            'اختر العميل',
                            icon: Icons.person_search_rounded,
                          ),
                          items: [
                            for (final c in customers)
                              DropdownMenuItem(value: c, child: Text(c)),
                          ],
                          onChanged: (v) =>
                              setState(() => _statementCustomer = v),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _statementCustomer == null
                                ? null
                                : () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          ReportsPdfScreen.statement(
                                            customerName: _statementCustomer!,
                                          ),
                                    ),
                                  ),
                            icon: const Icon(Icons.picture_as_pdf_rounded),
                            label: const Text('عرض وإنشاء كشف الحساب PDF'),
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

  Future<void> _openPdf(
    Widget screen, {
    required bool errorIf,
    required String emptyMsg,
  }) async {
    if (errorIf) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(emptyMsg)));
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
  }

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
