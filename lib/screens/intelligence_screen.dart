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

part 'intelligence/common_cards.dart';
part 'intelligence/kpis_section.dart';
part 'intelligence/insights_section.dart';
part 'intelligence/classification_section.dart';
part 'intelligence/market_section.dart';
part 'intelligence/assistant_section.dart';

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
