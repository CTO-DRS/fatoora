import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../intelligence/models.dart';
import '../models/invoice.dart';
import '../services/intelligence_provider.dart';
import '../services/invoices_provider.dart';
import '../services/settings_provider.dart';
import '../services/theme_provider.dart';
import '../services/widget_update_service.dart';
import '../utils/app_theme.dart';
import '../utils/formatters.dart';
import '../utils/today_summary.dart';
import '../utils/weekly_summary.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import '../widgets/ui_kit.dart';
import 'main_shell.dart' show mainTabIndex;
import 'open_editor.dart';
import 'command_center_screen.dart';
import 'alerts_center_screen.dart';
import 'data_health_screen.dart';
import 'expenses_screen.dart';
import 'reports_screen.dart';
import 'scan_screen.dart';
import 'settings_screen.dart';

/// لوحة القيادة 2.0 — الصفحة الرئيسية الذكية:
/// ترويسة ترحيبية بتدرج زمردي، بطاقة الإيراد الكبرى، حلقة الصحة،
/// شبكة إجراءات سريعة، تنبؤ ورؤى استباقية، وآخر المستندات.
///
/// منذ بند 14 (دفعة 35): يحدّث ودجت Android بملخص اليوم عند تغير البيانات.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final invoices = context.watch<InvoicesProvider>();
    // تحديث ودجت Android عند تغير البيانات (بند 14).
    _syncWidget(invoices);
    final intelligence = context.watch<IntelligenceProvider>();
    final org = context.watch<SettingsProvider>().org;
    final report = intelligence.report;
    final kpis = report?.kpis;
    final health = report?.health;
    final monthly = report?.monthly ?? const <MonthlyPoint>[];

    if (invoices.loading && invoices.totalCount == 0) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final greeting = _greetingLabel();
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () async => invoices.load(),
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            _header(context, greeting, org.name),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: _aiBriefing(context, report),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _todayCard(context, invoices.allInvoices),
                  const SizedBox(height: 14),
                  // بطاقة الإيراد الكبرى + خط مصغر.
                  _revenueHero(context, kpis, monthly),
                  const SizedBox(height: 14),
                  // الصحة + المستحقات.
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 2,
                        child: SoftCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SectionHeader(title: 'صحة النشاط'),
                              const SizedBox(height: 8),
                              Center(
                                child: HealthRingChart(
                                  score: health?.score ?? 0,
                                  label: health?.label ?? '—',
                                  size: 86,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 3,
                        child: SoftCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SectionHeader(title: 'المستحقات'),
                              const SizedBox(height: 10),
                              _dueRow(
                                context,
                                'إجمالي المتبقي',
                                invoices.totalRemainingAll,
                              ),
                              const Divider(height: 18),
                              _overdueRow(context, report),
                              const SizedBox(height: 8),
                              if (report?.aging != null &&
                                  report!.aging!.docs.isNotEmpty)
                                Text(
                                  'أقدم فاتورة غير مسددة: ${report.aging!.docs.first.doc.docNumber} '
                                  '(${report.aging!.docs.first.ageDays} يوماً)',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: statusColor(PaymentStatus.unpaid),
                                    fontWeight: FontWeight.bold,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  // شبكة الأرقام السريعة.
                  Row(
                    children: [
                      Expanded(
                        child: MiniStatCard(
                          title: 'المستندات',
                          value: fmtInt(invoices.totalCount),
                          icon: Icons.description_rounded,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: MiniStatCard(
                          title: 'الفواتير',
                          value: fmtInt(invoices.invoicesCount),
                          icon: Icons.receipt_rounded,
                          iconColor: const Color(0xFF0EA5E9),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: MiniStatCard(
                          title: 'العملاء',
                          value: fmtInt(invoices.customerSummaries.length),
                          icon: Icons.people_alt_rounded,
                          iconColor: AppTheme.gold,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: MiniStatCard(
                          title: 'أصناف الكتالوج',
                          value: fmtInt(invoices.catalogSummaries.length),
                          icon: Icons.inventory_2_rounded,
                          iconColor: const Color(0xFF8B5CF6),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  // بطاقة صحة البيانات: محرك الفحص الشامل الجديد —
                  // الدرجة والملخص هنا، والتفاصيل في الشاشة المخصصة.
                  const DataHealthCard(),
                  const SizedBox(height: 14),
                  // بطاقة مركز التنبيهات الذكية: تجميع كل التنبيهات
                  // التشغيلية من المحركات القائمة — العدّادات وأشد
                  // تنبيه هنا، والتفاصيل وأزرار المتابعة في الشاشة.
                  const AlertsCenterCard(),
                  const SizedBox(height: 16),
                  // الإجراءات السريعة.
                  SectionHeader(
                    title: 'إجراءات سريعة',
                    icon: Icons.bolt_rounded,
                  ),
                  const SizedBox(height: 10),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = constraints.maxWidth < 340 ? 2 : 4;
                      return GridView.count(
                        crossAxisCount: columns,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        childAspectRatio: columns == 2 ? 1.05 : 0.82,
                        children: [
                          QuickActionTile(
                            label: 'فاتورة',
                            icon: Icons.add_circle_outline_rounded,
                            onTap: () => openEditor(
                              context,
                              type: DocType.invoice,
                              presetCurrency: context
                                  .read<SettingsProvider>()
                                  .defaultCurrency,
                            ),
                          ),
                          QuickActionTile(
                            label: 'عرض سعر',
                            icon: Icons.request_quote_rounded,
                            color: const Color(0xFF0EA5E9),
                            onTap: () => openEditor(
                              context,
                              type: DocType.quotation,
                              presetCurrency: context
                                  .read<SettingsProvider>()
                                  .defaultCurrency,
                            ),
                          ),
                          QuickActionTile(
                            label: 'جرد',
                            icon: Icons.inventory_rounded,
                            color: AppTheme.gold,
                            onTap: () => openEditor(
                              context,
                              type: DocType.inventory,
                              presetCurrency: context
                                  .read<SettingsProvider>()
                                  .defaultCurrency,
                            ),
                          ),
                          QuickActionTile(
                            label: 'التقارير',
                            icon: Icons.assessment_rounded,
                            color: const Color(0xFF8B5CF6),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const ReportsScreen(),
                              ),
                            ),
                          ),
                          QuickActionTile(
                            label: 'المصروفات',
                            icon: Icons.payments_outlined,
                            color: const Color(0xFFDC2626),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const ExpensesScreen(),
                              ),
                            ),
                          ),
                          QuickActionTile(
                            label: 'مركز الأوامر',
                            icon: Icons.terminal_rounded,
                            color: const Color(0xFF059669),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const CommandCenterScreen(),
                              ),
                            ),
                          ),
                          QuickActionTile(
                            label: 'مسح فاتورة',
                            icon: Icons.document_scanner_outlined,
                            color: const Color(0xFF2563EB),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) =>
                                    const ScanScreen(mode: 'invoice'),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  // التنبؤ + الرؤى الاستباقية.
                  if (report?.forecast != null) ...[
                    _forecastCard(context, report!),
                    const SizedBox(height: 14),
                  ],
                  if (report?.proactive?.insights.isNotEmpty ?? false)
                    _proactiveCard(context, report!),
                  if ((report?.insights.isNotEmpty ?? false)) ...[
                    const SizedBox(height: 14),
                    _insightsPreview(context, report!),
                  ],
                  const SizedBox(height: 16),
                  // آخر المستندات.
                  if (invoices.invoices.isNotEmpty) ...[
                    SectionHeader(
                      title: 'آخر المستندات',
                      icon: Icons.history_rounded,
                      actionLabel: 'عرض الكل',
                      onAction: _goDocuments,
                    ),
                    const SizedBox(height: 8),
                    for (final doc in invoices.invoices.take(3))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: DashboardDocTile(
                          doc: doc,
                          onTap: () => openEditor(context, existing: doc),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showNewDocSheet(context),
        icon: const Icon(Icons.add),
        label: const Text('مستند جديد'),
      ),
    );
  }

  void _goDocuments() => mainTabIndex.value = 1;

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

  void _goIntelligence() => mainTabIndex.value = 4;

  String _greetingLabel() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'صباح الخير';
    if (hour < 17) return 'نهارك سعيد';
    return 'مساء الخير';
  }

  Widget _header(BuildContext context, String greeting, String orgName) {
    final dateLabel = fmtDate(nowIso());
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 52, 20, 24),
      decoration: BoxDecoration(
        gradient: AppTheme.primaryGradient,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
        boxShadow: AppTheme.softShadow(alpha: 0.25),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _headerAction(
                context,
                icon: Icons.storefront_outlined,
                tooltip: 'الملف الشخصي والنشاط التجاري',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const SettingsScreen(
                      initialSection: SettingsSection.business,
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  _headerAction(
                    context,
                    icon: Icons.settings_outlined,
                    tooltip: 'الإعدادات',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const SettingsScreen()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _headerAction(
                    context,
                    icon: Theme.of(context).brightness == Brightness.dark
                        ? Icons.light_mode_outlined
                        : Icons.dark_mode_outlined,
                    tooltip: Theme.of(context).brightness == Brightness.dark
                        ? 'الوضع النهاري'
                        : 'الوضع الليلي',
                    onTap: () => context.read<ThemeProvider>().toggle(),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  greeting,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  orgName.trim().isEmpty ? 'نشاطك التجاري' : orgName.trim(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Icon(
                Icons.calendar_today_rounded,
                size: 13,
                color: Colors.white.withValues(alpha: 0.7),
              ),
              const SizedBox(width: 6),
              Text(
                dateLabel,
                style: TextStyle(color: Colors.white, fontSize: 11.5),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _headerAction(
    BuildContext context, {
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(icon, size: 20, color: Colors.white),
          ),
        ),
      ),
    );
  }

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
              cell('مبيعات ${t.currency}'.trim(), fmtMoney(t.total), scheme.primary),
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

  /// يحدّث ودجت Android بملخص اليوم + الأسبوع + أعلى صنف (بند 14).
  /// يستخدم addPostFrameCallback لتفادي التحديث أثناء البناء.
  static int? _lastSyncedCount;
  static void _syncWidget(InvoicesProvider invoices) {
    final docs = invoices.allInvoices;
    final today = TodaySummary.of(docs);
    // تحديث فقط عند تغير عدد الفواتير اليوم (تجنّب التحديث الزائد).
    if (_lastSyncedCount == today.count) return;
    _lastSyncedCount = today.count;
    // حساب بيانات الأسبوع + أعلى صنف.
    final week = WeeklySummary.of(docs);
    final topItem = week.topItems.isNotEmpty ? week.topItems.first.key : '--';
    SchedulerBinding.instance.addPostFrameCallback((_) {
      WidgetUpdateService.updateFullSummary(
        todayCount: today.count,
        todaySales: today.total.toStringAsFixed(0),
        weekSales: week.total.toStringAsFixed(0),
        topItem: topItem,
      );
    });
  }
}

/// شارة اتجاه التنبؤ المصغرة.
class ForecastMiniBadge extends StatelessWidget {
  const ForecastMiniBadge({super.key, this.trendPct});

  final double? trendPct;

  @override
  Widget build(BuildContext context) {
    final t = trendPct;
    final up = (t ?? 0) >= 0;
    final color = t == null
        ? const Color(0xFF64748B)
        : up
        ? const Color(0xFF16A34A)
        : const Color(0xFFDC2626);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            t == null
                ? Icons.remove
                : up
                ? Icons.trending_up
                : Icons.trending_down,
            size: 14,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(
            t == null ? '—' : '${t.abs().round()}%',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// بلاطة مستند مصغرة في لوحة القيادة (آخر المستندات).
class DashboardDocTile extends StatelessWidget {
  const DashboardDocTile({super.key, required this.doc, required this.onTap});

  final InvoiceDoc doc;
  final VoidCallback onTap;

  IconData get _icon {
    switch (doc.docType) {
      case DocType.invoice:
        return Icons.receipt_long_rounded;
      case DocType.quotation:
        return Icons.request_quote_rounded;
      case DocType.inventory:
        return Icons.inventory_2_rounded;
      case DocType.creditNote:
        return Icons.undo_rounded;
      case DocType.debitNote:
        return Icons.add_card_rounded;
    }
  }

  Color get _color {
    switch (doc.docType) {
      case DocType.invoice:
        return const Color(0xFF059669);
      case DocType.quotation:
        return const Color(0xFF0EA5E9);
      case DocType.inventory:
        return const Color(0xFFB7791F);
      case DocType.creditNote:
        return const Color(0xFFDC2626);
      case DocType.debitNote:
        return const Color(0xFF7C3AED);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SoftCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          IconBadge(icon: _icon, color: _color, size: 42),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  doc.clientName.trim().isEmpty
                      ? doc.docNumber
                      : doc.clientName,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13.5,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Text(
                  '${doc.docType.label} • ${doc.docNumber} • ${fmtDate(doc.dateIso)}',
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 5),
                PaymentProgressBar(progress: doc.paymentProgress, height: 4),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              MoneyText(
                amount: doc.grandTotal,
                currency: doc.currency,
                fontSize: 13,
                color: scheme.primary,
              ),
              const SizedBox(height: 4),
              StatusBadge(status: doc.paymentStatus, compact: true),
            ],
          ),
        ],
      ),
    );
  }
}

/// تنسيق مختصر داخلي.
String fmtCompact(double v) => fmtMoney(v);
