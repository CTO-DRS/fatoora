/// شاشة الذكاء والتحليلات: أربعة تبويبات —
/// 1) نظرة عامة: مؤشر الصحة، بطاقات المؤشرات، رسوم الإيراد والتنبؤ،
///    حالات السداد، أعلى العملاء والأصناف.
/// 2) الرؤى: بطاقات الرؤى الذكية المولدة من الخوارزميات.
/// 3) التصنيف: تصنيف الأصناف ABC والنمط الأسبوعي وتصدير تقرير الذكاء.
/// 4) المساعد: حوار ذكي يجيب أسئلتك وينفذ أوامرك من بياناتك المحلية.
library;

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../ai/ai_cloud_service.dart';
import '../ai/ai_provider_kind.dart';
import '../ai/ai_settings_repository.dart';
import '../intelligence/assistant_engine.dart';
import '../intelligence/bundle_engine.dart';
import '../intelligence/cashflow_engine.dart';
import '../intelligence/customer_scoring_engine.dart';
import '../intelligence/models.dart';
import '../intelligence/pricing_engine.dart';
import '../intelligence/sequence_anomaly_engine.dart';
import '../models/invoice.dart';
import '../main.dart' show IntelligenceNavigator;
import '../services/intelligence_provider.dart';
import '../security/api_key_vault.dart';
import '../services/pdf_service.dart' show PdfTemplateOptions;
import '../services/report_pdf_service.dart';
import '../services/settings_provider.dart';
import '../utils/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import '../widgets/ui_kit.dart' show InfoBanner, GoldChip;
import '../security/access_control.dart';
import '../security/access_gate.dart';

/// يمرر السؤال إلى المحرك ويستهلك الأمر مرة واحدة حتى تعمل الأسئلة
/// المكتوبة والشرائح السريعة بالطريقة نفسها.
AssistantAction? askAssistantQuestionForUi(
  IntelligenceProvider intelligence,
  String question,
) {
  intelligence.ask(question);
  final action = intelligence.lastAction;
  intelligence.clearLastAction();
  return action;
}

/// ألوان شدة الرؤى (مناسبة للوضعين).
Color severityColor(InsightSeverity s) {
  switch (s) {
    case InsightSeverity.critical:
      return const Color(0xFFDC2626);
    case InsightSeverity.warning:
      return const Color(0xFFD97706);
    case InsightSeverity.success:
      return const Color(0xFF16A34A);
    case InsightSeverity.info:
      return const Color(0xFF2563EB);
  }
}

IconData insightIcon(String key) {
  switch (key) {
    case 'warning':
      return Icons.warning_amber_rounded;
    case 'content_copy':
      return Icons.copy_all_rounded;
    case 'schedule':
      return Icons.schedule_rounded;
    case 'trending_up':
      return Icons.trending_up_rounded;
    case 'trending_down':
      return Icons.trending_down_rounded;
    case 'pie_chart':
      return Icons.pie_chart_rounded;
    case 'request_quote':
      return Icons.request_quote_rounded;
    case 'receipt_long':
      return Icons.receipt_long_rounded;
    case 'verified':
      return Icons.verified_rounded;
    case 'fact_check':
      return Icons.fact_check_rounded;
    case 'sell':
      return Icons.sell_rounded;
    case 'inventory':
      return Icons.inventory_2_rounded;
    case 'donut_large':
      return Icons.donut_large_rounded;
    case 'calendar_today':
      return Icons.calendar_month_rounded;
    default:
      return Icons.auto_awesome_rounded;
  }
}

/// شاشة الذكاء والتحليلات.
class IntelligenceScreen extends StatelessWidget {
  const IntelligenceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final intel = context.watch<IntelligenceProvider>();
    final report = intel.report;
    if (report == null && intel.analysisError != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('الذكاء والتحليلات')),
        body: EmptyState(
          title: 'تعذر تحليل البيانات',
          message: intel.analysisError!,
          icon: Icons.auto_awesome_rounded,
          actionLabel: 'إعادة المحاولة',
          onAction: intel.retryAnalysis,
          isError: true,
        ),
      );
    }
    if (report == null || report.kpis.docsCount == 0) {
      return Scaffold(
        appBar: AppBar(title: const Text('الذكاء والتحليلات')),
        body: EmptyState(
          title: 'لا توجد بيانات للتحليل بعد',
          message:
              'محرك الذكاء يحلل فواتيرك تلقائياً بمجرد إصدارها: '
              'مؤشرات الأداء، التنبؤ بالشهر القادم، كشف الشذوذ '
              'والتكرار، ومساعد يجيب أسئلتك — كل ذلك داخل جهازك.',
          icon: Icons.auto_awesome_rounded,
          actionLabel: 'العودة للرئيسية',
          onAction: () => Navigator.of(context).maybePop(),
        ),
      );
    }
    return PermissionGate(
      permission: AppPermission.runIntelligence,
      title: 'الذكاء',
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الذكاء والتحليلات'),
          actions: [
            IconButton(
              icon: const Icon(Icons.picture_as_pdf_rounded),
              tooltip: 'تقرير الذكاء الأسبوعي PDF',
              onPressed: () => _exportWeeklyReport(context),
            ),
          ],
        ),
        body: DefaultTabController(
          length: 5,
          child: Column(
            children: [
              TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                labelColor: Theme.of(context).colorScheme.primary,
                unselectedLabelColor: Theme.of(
                  context,
                ).colorScheme.onSurfaceVariant,
                indicatorColor: Theme.of(context).colorScheme.primary,
                tabs: const [
                  Tab(
                    height: 44,
                    icon: Icon(Icons.donut_small_rounded, size: 18),
                    text: 'نظرة عامة',
                  ),
                  Tab(
                    height: 44,
                    icon: Icon(Icons.lightbulb_rounded, size: 18),
                    text: 'الرؤى',
                  ),
                  Tab(
                    height: 44,
                    icon: Icon(Icons.category_rounded, size: 18),
                    text: 'التصنيف',
                  ),
                  Tab(
                    height: 44,
                    icon: Icon(Icons.storefront_rounded, size: 18),
                    text: 'السوق الذكي',
                  ),
                  Tab(
                    height: 44,
                    icon: Icon(Icons.smart_toy_rounded, size: 18),
                    text: 'المساعد',
                  ),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    _OverviewTab(report: report),
                    _InsightsTab(report: report),
                    _ClassificationTab(report: report),
                    _MarketTab(report: report),
                    const _AssistantTab(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ==================== تصدير تقرير الذكاء ====================

/// توليد تقرير الذكاء الأسبوعي PDF ومشاركته (أو فتحه للطباعة).
Future<void> _exportWeeklyReport(BuildContext context) async {
  final intel = context.read<IntelligenceProvider>();
  final report = intel.report;
  if (report == null) return;
  final settings = context.read<SettingsProvider>();
  final org = settings.org;
  final messenger = ScaffoldMessenger.of(context);
  try {
    final bytes = await ReportPdfService.buildReport(
      report,
      org: org,
      options: PdfTemplateOptions(
        headerColorInt: settings.headerColor,
        secondaryColorInt: settings.secondaryColor,
        a4MarginMm: settings.a4MarginMm,
        fontScale: settings.fontScale,
        logoBytes: settings.logoBytes,
      ),
    );
    try {
      await Printing.sharePdf(
        bytes: bytes,
        filename: ReportPdfService.fileName(report.generatedAt),
      );
    } catch (_) {
      try {
        await Printing.layoutPdf(onLayout: (_) async => bytes);
      } catch (_) {
        messenger.showSnackBar(
          const SnackBar(content: Text('تعذر فتح ملف التقرير')),
        );
      }
    }
  } catch (_) {
    messenger.showSnackBar(
      const SnackBar(content: Text('تعذر توليد تقرير الذكاء')),
    );
  }
}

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

/// بطاقة قسم عام (عنوان + محتوى).
class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.child});

  final String title;
  final Widget child;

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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(title: title),
          const SizedBox(height: 10),
          child,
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

// ==================== تبويب الرؤى ====================

class _InsightsTab extends StatelessWidget {
  const _InsightsTab({required this.report});

  final IntelligenceReport report;

  @override
  Widget build(BuildContext context) {
    final insights = report.insights;
    if (insights.isEmpty) {
      return const EmptyState(
        title: 'لا رؤى حالياً',
        message:
            'ستظهر هنا ملاحظات ذكية تلقائية عن نمو نشاطك، '
            'التحصيل، التكرار، والقيم الشاذة.',
        icon: Icons.lightbulb_rounded,
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      itemCount: insights.length,
      itemBuilder: (context, i) => _InsightCard(insight: insights[i]),
    );
  }
}

class _InsightCard extends StatelessWidget {
  const _InsightCard({required this.insight});

  final Insight insight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = severityColor(insight.severity);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(insightIcon(insight.icon), size: 19, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        insight.title,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13.5,
                          color: color,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        insight.severity.label,
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.bold,
                          color: color,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  insight.body,
                  style: TextStyle(
                    fontSize: 12.3,
                    height: 1.45,
                    color: scheme.onSurface,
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

// ==================== تبويب المساعد ====================

class _AssistantTab extends StatefulWidget {
  const _AssistantTab();

  @override
  State<_AssistantTab> createState() => _AssistantTabState();
}

class _AssistantTabState extends State<_AssistantTab> {
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  int _lastCount = 0;
  bool _cloudBusy = false;

  @override
  void dispose() {
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _askAndHandle(String question) {
    final intel = context.read<IntelligenceProvider>();
    final action = askAssistantQuestionForUi(intel, question);
    if (action == null) return;
    // الأوامر التنفيذية للواجهة تنفذ مباشرة بعد رد المساعد.
    if (action.type == AssistantActionType.weeklyReport) {
      _exportWeeklyReport(context);
    } else if (action.type == AssistantActionType.openReports) {
      // فتح مركز التقارير من main.dart.
      // ignore: use_build_context_synchronously
      IntelligenceNavigator.openReports(context);
    } else if (action.type == AssistantActionType.openStatement) {
      // ignore: use_build_context_synchronously
      IntelligenceNavigator.openStatement(context, action.customer);
    }
  }

  void _send() {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty) return;
    _inputCtrl.clear();
    _askAndHandle(text);
  }

  Future<void> _requestCloudExplanation() async {
    final intel = context.read<IntelligenceProvider>();
    final question = intel.lastUserQuestion;
    final localAnswer = intel.lastLocalAnswer;
    if (question.isEmpty || localAnswer.isEmpty) return;

    const vault = AndroidKeystoreApiKeyVault();
    final settings = AiSettingsRepository(vault: vault);
    late final AiProviderKind provider;
    late final String model;
    try {
      provider = await settings.selectedProvider();
      model = await settings.modelFor(provider);
      if (model.trim().isEmpty) {
        _showCloudMessage('أدخل معرّف النموذج من الإعدادات أولاً.');
        return;
      }
      if (!await settings.hasKey(provider)) {
        _showCloudMessage('احفظ مفتاح API لهذا المزود من الإعدادات أولاً.');
        return;
      }
    } catch (_) {
      _showCloudMessage('إعداد المزود غير متاح؛ تحقق من دعم Android Keystore.');
      return;
    }

    final payload = AiCloudService.buildPrompt(
      question: question,
      localAnswer: localAnswer,
    );
    if (payload.length > 6000) {
      _showCloudMessage('النص طويل؛ اختصر السؤال أو الإجابة قبل الإرسال.');
      return;
    }
    final consent = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('إرسال إلى ${provider.label}؟'),
        content: SizedBox(
          width: 520,
          height: 420,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'المزود: ${provider.label} — النموذج: $model\n\n'
                'سيُرسل النص التالي كما هو عبر الإنترنت لشرح الإجابة المحلية. '
                'يتضمن سؤالك والإجابة ومصدرها، وقد تحتوي بياناتك على معلومات '
                'تجارية. لا تُرسل المفتاح ضمن النص، لكنه يُستخدم للتوثيق. '
                'قد يفرض المزود رسوماً.',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(dialogContext).colorScheme.error,
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: Theme.of(dialogContext).colorScheme.outlineVariant,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      payload,
                      textDirection: TextDirection.rtl,
                      style: const TextStyle(fontSize: 11.5, height: 1.4),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('أوافق، أرسل هذا النص'),
          ),
        ],
      ),
    );
    if (consent != true || !mounted) return;

    setState(() => _cloudBusy = true);
    try {
      final explanation = await AiCloudService(vault: vault).explain(
        provider: provider,
        model: model,
        question: question,
        localAnswer: localAnswer,
        userApproved: true,
      );
      if (!mounted) return;
      intel.appendSupplementaryExplanation(provider.label, explanation);
    } on AiProviderException catch (error) {
      _showCloudMessage(error.message);
    } catch (_) {
      _showCloudMessage('تعذر طلب الشرح التكميلي.');
    } finally {
      if (mounted) setState(() => _cloudBusy = false);
    }
  }

  void _showCloudMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtrl.hasClients) return;
      _scrollCtrl.animateTo(
        _scrollCtrl.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final intel = context.watch<IntelligenceProvider>();
    final messages = intel.messages;
    if (messages.length != _lastCount) {
      _lastCount = messages.length;
      _scrollToBottom();
    }
    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            controller: _scrollCtrl,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            itemCount: messages.length,
            itemBuilder: (context, i) => _MessageBubble(message: messages[i]),
          ),
        ),
        // أسئلة سريعة جاهزة.
        SizedBox(
          height: 42,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              for (final q in AssistantEngine.quickQuestions)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: ActionChip(
                    label: Text(q, style: const TextStyle(fontSize: 11.5)),
                    onPressed: () => _askAndHandle(q),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: OutlinedButton.icon(
              onPressed:
                  _cloudBusy ||
                      intel.lastUserQuestion.isEmpty ||
                      intel.lastLocalAnswer.isEmpty
                  ? null
                  : _requestCloudExplanation,
              icon: _cloudBusy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.cloud_outlined, size: 18),
              label: const Text('شرح تكميلي سحابي'),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _inputCtrl,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: AppTheme.fieldOf(
                      context,
                      'اسأل عن مبيعاتك أو التحصيل أو التنبؤ...',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _send,
                  icon: const Icon(Icons.send_rounded),
                  tooltip: 'إرسال السؤال',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message});

  final AssistantMessage message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isUser = message.isUser;
    return Align(
      alignment: isUser
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.82,
        ),
        decoration: BoxDecoration(
          color: isUser ? scheme.primary : scheme.surface,
          borderRadius: BorderRadiusDirectional.only(
            topStart: Radius.circular(isUser ? 16 : 4),
            topEnd: Radius.circular(isUser ? 4 : 16),
            bottomStart: const Radius.circular(16),
            bottomEnd: const Radius.circular(16),
          ),
          border: isUser ? null : Border.all(color: scheme.outlineVariant),
        ),
        child: SelectableText(
          message.text,
          style: TextStyle(
            fontSize: 12.8,
            height: 1.45,
            color: isUser ? Colors.white : scheme.onSurface,
          ),
        ),
      ),
    );
  }
}
