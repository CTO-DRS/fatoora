import 'payment_vouchers_screen.dart';
import 'receipt_vouchers_screen.dart';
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

part 'dashboard/header_section.dart';
part 'dashboard/stat_cards.dart';
part 'dashboard/insights_section.dart';
part 'dashboard/lists_section.dart';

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
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1480),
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
                                        color: statusColor(
                                          PaymentStatus.unpaid,
                                        ),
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
                      // شبكة الأرقام السريعة: عمودان للهاتف وأربعة للشاشات العريضة.
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final columns = constraints.maxWidth >= 960 ? 4 : 2;
                          return GridView.count(
                            crossAxisCount: columns,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 10,
                            childAspectRatio: columns == 4 ? 2.3 : 1.75,
                            children: [
                              MiniStatCard(
                                title: 'المستندات',
                                value: fmtInt(invoices.totalCount),
                                icon: Icons.description_rounded,
                              ),
                              MiniStatCard(
                                title: 'الفواتير',
                                value: fmtInt(invoices.invoicesCount),
                                icon: Icons.receipt_rounded,
                                iconColor: const Color(0xFF0EA5E9),
                              ),
                              MiniStatCard(
                                title: 'العملاء',
                                value: fmtInt(
                                  invoices.customerSummaries.length,
                                ),
                                icon: Icons.people_alt_rounded,
                                iconColor: AppTheme.gold,
                              ),
                              MiniStatCard(
                                title: 'أصناف الكتالوج',
                                value: fmtInt(invoices.catalogSummaries.length),
                                icon: Icons.inventory_2_rounded,
                                iconColor: const Color(0xFF8B5CF6),
                              ),
                            ],
                          );
                        },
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
                          final isDesktop = constraints.maxWidth >= 900;
                          final columns = constraints.maxWidth < 340
                              ? 2
                              : constraints.maxWidth >= 1260
                              ? 6
                              : 4;
                          return GridView.count(
                            crossAxisCount: columns,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 10,
                            childAspectRatio: isDesktop
                                ? 1.75
                                : columns == 2
                                ? 1.05
                                : 0.82,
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
                                label: 'سند قبض',
                                icon: Icons.receipt_rounded,
                                color: const Color(0xFF059669),
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        const ReceiptVouchersScreen(),
                                  ),
                                ),
                              ),
                              QuickActionTile(
                                label: 'سند صرف',
                                icon: Icons.payments_rounded,
                                color: const Color(0xFFEA580C),
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        const PaymentVouchersScreen(),
                                  ),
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

  void _goIntelligence() => mainTabIndex.value = 4;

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
