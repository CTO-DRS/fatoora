import 'package:flutter/material.dart';
import 'einvoice_readiness_screen.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../intelligence/general_shortcuts.dart';
import '../widgets/keyboard_shortcuts_scope.dart';

import '../services/pdf_service.dart' show PdfTemplateOptions;
import '../services/custom_period_pdf_service.dart';
import '../services/smart_report_pdf_service.dart';

import '../accounting/financial_statements.dart';
import '../accounting/trial_balance.dart';
import '../database/db_helper.dart';
import '../intelligence/aging_engine.dart' hide StatementLine;
import '../intelligence/alert_center_engine.dart';
import '../intelligence/intelligence_engine.dart';
import '../intelligence/payment_allocation_engine.dart';
import '../intelligence/payment_matching_engine.dart';
import '../intelligence/profit_dashboard_engine.dart';
import '../intelligence/smart_report_engine.dart';
import '../intelligence/vat_report_engine.dart';
import '../models/invoice.dart';
import '../models/journal.dart';
import '../models/payment.dart';
import '../intelligence/period_engine.dart';
import '../inventory/inventory_models.dart';
import '../services/inventory_provider.dart';
import '../services/invoices_provider.dart';
import '../services/settings_provider.dart';
import '../services/vat_report_export_service.dart';
import '../utils/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import '../widgets/ui_kit.dart';
import 'reports_pdf_screen.dart';
import 'reports/daily_reports_screen.dart';
import 'deferred_customers_screen.dart';
import 'general_ledger_screen.dart';
import 'debts_screen.dart';
import 'loyalty_screen.dart';
import 'open_editor.dart';
import 'purchase_edit_screen.dart';
import 'advanced_bi_screen.dart';
import 'business_intelligence_screen.dart';
import 'sales_peak_screen.dart';
import '../security/access_control.dart';
import '../security/clipboard_guard.dart';
import '../security/access_gate.dart';

part 'reports/state_actions.dart';
part 'reports/keyboard_shortcuts.dart';
part 'reports/aging_profit_sections.dart';
part 'reports/period_sections.dart';
part 'reports/financial_sections.dart';
part 'reports/vat_sections.dart';
part 'reports/custom_period_card.dart';
part 'reports/smart_matching_sheet.dart';
part 'reports/smart_report_sheet.dart';

/// هدف اختيار من ورقة المطابقة الذكية (v0.3.9): إما غلاف فاتورة
/// خفيف يفتح بالمحرر عبر `openEditor`، أو مستند مشتريات كامل من
/// المزود نفسه يفتح بشاشة تحرير المشتريات (المسار الأم نفسه الذي
/// تستخدمه شاشة المخزون) — لا مسار حفظ ثانٍ في الحالتين.
class SmartMatchTarget {
  const SmartMatchTarget.invoice(this.invoiceShell) : purchase = null;

  const SmartMatchTarget.purchase(this.purchase) : invoiceShell = null;

  final InvoiceDoc? invoiceShell;
  final PurchaseDoc? purchase;
}

/// مركز التقارير المحاسبية 2.0: أعمار الديون برسمها، ملخص الفترة
/// بنطاقات جاهزة، وكشوف حساب العملاء — كلها قابلة للتصدير PDF.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  /// غلاف [setState] لاستدعائه من امتدادات الحالة في ملفات part —
  /// الامتدادات ليست أعضاء صنف فرعي من State فلا يُسمح لها بـ setState مباشرة.
  void _setState(VoidCallback fn) => setState(fn);

  PeriodRange _range = PeriodRange.thisMonth;
  PeriodRange _vatRange = PeriodRange.thisMonth;
  String? _statementCustomer;

  // ---------- تقرير فترة مخصص (بند 14) ----------
  DateTime _customFrom = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _customTo = DateTime(
    DateTime.now().year,
    DateTime.now().month + 1,
    1,
  );
  bool _exportingCustom = false;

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
    HardwareKeyboard.instance.addHandler(_handleShortcut);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleShortcut);
    super.dispose();
  }

  /// معالج اختصارات لوحة المفاتيح لشاشة التقارير (بند 14).
  bool _handleShortcut(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    final ctrl =
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    final intent = GeneralShortcutsEngine.resolve(
      event.logicalKey,
      ctrl,
      shift,
    );
    if (intent == null) return false;
    // تحقق أن القصد متاح لشاشة التقارير.
    final available = GeneralShortcutsEngine.bindingsFor(
      ShortcutScreen.reports,
    );
    final isAvailable =
        available.any((b) => b.intent == intent) ||
        intent == GeneralShortcutIntent.back;
    if (!isAvailable) return false;
    WidgetsBinding.instance.addPostFrameCallback((_) => _runShortcut(intent));
    return true;
  }

  /// فتح ورقة المطابقة الذكية، وفتح المستند المختار في محرره الأم:
  /// فاتورة عبر نقطة التفتيش المركزية `openEditor`، ومشتريات عبر
  /// شاشة تحرير المشتريات نفسها التي تفتحها شاشة المخزون — لا حفظ صامت.
  Future<void> _openSmartMatching() async {
    final picked = await showModalBottomSheet<SmartMatchTarget>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (_) => const _SmartMatchingSheet(),
    );
    if (picked == null || !mounted) return;
    final shell = picked.invoiceShell;
    final purchase = picked.purchase;
    if (shell != null) {
      await openEditor(context, existing: shell);
    } else if (purchase != null) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PurchaseEditScreen(existing: purchase),
        ),
      );
    }
  }

  /// التقرير الذكي الشامل (جديد v0.3.13): توليد وعرض ورقة نصية
  /// قابلة للنسخ والمشاركة — بلا حفظ صامت أبداً.
  Future<void> _openSmartReport() async {
    final docs = context.read<InvoicesProvider>().allInvoices;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (_) => _SmartReportSheet(docs: docs),
    );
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
    final purchases = context.read<InventoryProvider>().purchases;
    final vatReport = VatReportEngine.build(
      invoices: docs,
      purchases: purchases,
      range: _vatRange,
    );
    final catalog = context.read<InvoicesProvider>().catalogRecords;
    final profitDashboard = ProfitDashboardEngine.build(
      invoices: docs,
      costResolver: ProfitDashboardEngine.catalogResolver(catalog),
    );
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
          actions: [buildShortcutsHelpButton(context, ShortcutScreen.reports)],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            // ---------- الذكاء التجاري المتقدم (بند 14) ----------
            SectionHeader(
              title: 'الذكاء التجاري المتقدم',
              icon: Icons.auto_awesome_rounded,
            ),
            const SizedBox(height: 10),
            SoftCard(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AdvancedBIScreen()),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF12B886).withValues(alpha: 0.16),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.auto_awesome_rounded,
                        color: Color(0xFF0F766E),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'توصيات استباقية + ربحية + توقعات + تسعير ديناميكي + RFM',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                          Text(
                            'تنبيهات ذكية، ربحية الأصناف، توقعات المبيعات، '
                            'تسعير حسب الطلب والموسم، تحليل سلوك العملاء.',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_left_rounded),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            // ---------- الذكاء التجاري الأساسي (بند 14 — دفعة 56) ----------
            SectionHeader(
              title: 'الذكاء التجاري',
              icon: Icons.psychology_rounded,
            ),
            const SizedBox(height: 10),
            SoftCard(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const BusinessIntelligenceScreen(),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF12B886).withValues(alpha: 0.16),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.psychology_rounded,
                        color: Color(0xFF0F766E),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'تسعير ذكي + تنبؤ + شذوذ + توصيات',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                          Text(
                            'خوارزميات ذكاء تجاري: اقتراح أسعار، تنبؤ إعادة طلب، '
                            'كشف شذوذ، توصية عملاء، أنماط موسمية.',
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_left_rounded),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            // ---------- تحليل ذروة المبيعات (جديد بند 14) ----------
            SectionHeader(
              title: 'تحليل ذروة المبيعات',
              icon: Icons.insights_rounded,
            ),
            const SizedBox(height: 10),
            SoftCard(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SalesPeakScreen()),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF12B886).withValues(alpha: 0.16),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.bar_chart_rounded,
                        color: Color(0xFF0F766E),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'ساعات وأيام الذروة',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'متى تبيع أكثر؟ تحليل ساعات اليوم وأيام الأسبوع '
                            'مع نصائح لجدولة الموظفين والعروض.',
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_left_rounded),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),

            // ---------- سندات التقارير اليومية ----------
            SectionHeader(title: 'التقارير اليومية', icon: Icons.today_rounded),
            const SizedBox(height: 10),
            SoftCard(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const DailyReportsScreen()),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF12B886).withValues(alpha: 0.16),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.receipt_long_rounded,
                        color: Color(0xFF0F766E),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'سند مبيعات ومصروفات اليوم',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                          Text(
                            'إنشاء لقطة محفوظة، معاينتها وتصديرها PDF من الأرشيف.',
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_left_rounded),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),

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

            // ---------- التقرير الذكي الشامل (جديد v0.3.13) ----------
            SectionHeader(
              title: 'التقرير الذكي الشامل',
              icon: Icons.auto_awesome_rounded,
            ),
            const SizedBox(height: 10),
            SoftCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'لقطة أعمال كاملة بضغطة واحدة: ملخص تنفيذي، وضع مالي، '
                    'أعمار ديون، اتجاه وتنبؤ، أعلى العملاء والأصناف، '
                    'تنبيهات، متابعة استباقية، وتوصيات مرقمة — مُجمّعة من '
                    'محركات المشروع نفسها دون إعادة حساب، بعملاتها ولا '
                    'تجمع عبرها — نسخ ومشاركة نصية فورية.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FilledButton.tonalIcon(
                      onPressed: _openSmartReport,
                      icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                      label: const Text('توليد التقرير الذكي الشامل'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // ---------- مطابقة الدفعات الواردة (جديد v0.3.8) ----------
            SectionHeader(
              title: 'مطابقة الدفعات الواردة',
              icon: Icons.fact_check_rounded,
            ),
            const SizedBox(height: 10),
            SoftCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'وصلتك دفعة ولا تعرف أي مستند مفتوح تقابلها؟ سواء دفعة '
                    'واردة من عميل أو مبلغ دفعته لمورد — أدخل المبلغ والملاحظة '
                    'واختر الجهة، ويرتّب لك المحرك المستندات المفتوحة (الفواتير '
                    'أو المشتريات) حسب قوة المطابقة — والفتح للمحرر لتسجيل '
                    'الدفعة بنفسك، لا حفظ تلقائي.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FilledButton.tonalIcon(
                      onPressed: _openSmartMatching,
                      icon: const Icon(Icons.manage_search_rounded, size: 18),
                      label: const Text('مطابقة ذكية (مبيعات ومشتريات)'),
                    ),
                  ),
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

            // ---------- تقرير فترة مخصص (بند 14) ----------
            SectionHeader(
              title: 'تقرير فترة مخصص',
              icon: Icons.date_range_rounded,
            ),
            const SizedBox(height: 10),
            _buildCustomPeriodCard(context),
            const SizedBox(height: 8),

            // ---------- تقرير ضريبة القيمة المضافة (تصدير للمحاسب) ----------
            SectionHeader(
              title: 'تقرير ضريبة القيمة المضافة',
              icon: Icons.receipt_long_rounded,
              actionLabel: 'تصدير CSV',
              onAction: () => _exportVatCsv(),
            ),
            const SizedBox(height: 10),
            FilterPills<PeriodRange>(
              selected: _vatRange,
              onSelect: (v) => setState(() => _vatRange = v),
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
                  'ربع سنوي',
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
            const SizedBox(height: 10),
            _vatReportCard(context, vatReport),
            const SizedBox(height: 20),

            // ---------- لوحة الأرباح ----------
            SectionHeader(
              title: 'لوحة الأرباح',
              icon: Icons.trending_up_rounded,
            ),
            const SizedBox(height: 10),
            _profitDashboardCard(context, profitDashboard),
            const SizedBox(height: 8),

            // ---------- الولاء والكوبونات والتقسيط ----------
            SectionHeader(
              title: 'الولاء والكوبونات والتقسيط',
              icon: Icons.card_giftcard_rounded,
            ),
            const SizedBox(height: 10),
            SoftCard(
              onTap: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const LoyaltyScreen())),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF12B886).withValues(alpha: 0.16),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.card_giftcard_rounded,
                        color: Color(0xFF0F766E),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'برامج الولاء والكوبونات والتقسيط',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'نقاط العملاء وكوبونات الخصم وجداول التقسيط.',
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_left_rounded),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),

            SoftCard(
              key: const Key('open_einvoice_readiness'),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const EInvoiceReadinessScreen(),
                ),
              ),
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Icon(Icons.verified_user_rounded),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'جاهزية الفوترة الإلكترونية (فحص المنشأة والمستندات)',
                      ),
                    ),
                    Icon(Icons.chevron_left_rounded),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            SoftCard(
              key: const Key('open_debts'),
              onTap: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const DebtsScreen())),
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Icon(Icons.handshake_rounded),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text('الديون (لي وعليّ، أعمار، تذكير، كشف حساب)'),
                    ),
                    Icon(Icons.chevron_left_rounded),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            SoftCard(
              key: const Key('open_general_ledger'),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const GeneralLedgerScreen()),
              ),
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Icon(Icons.menu_book_rounded),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text('دفتر الأستاذ (حركات حساب برصيد جارٍ)'),
                    ),
                    Icon(Icons.chevron_left_rounded),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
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

            // ---------- العملاء الآجلون ----------
            SectionHeader(
              title: 'العملاء الآجلون',
              icon: Icons.schedule_send_rounded,
            ),
            const SizedBox(height: 10),
            SoftCard(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const DeferredCustomersScreen(),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF12B886).withValues(alpha: 0.16),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.schedule_send_rounded,
                        color: Color(0xFF0F766E),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'كشف حساب العملاء الآجلين',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'قائمة العملاء ذوي الأرصدة المستحقة مع كشف PDF '
                            'وتصدير CSV ومشاركة واتساب لكل عميل.',
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_left_rounded),
                  ],
                ),
              ),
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

  Future<void> _exportCustomPeriod() async {
    setState(() => _exportingCustom = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final docs = context.read<InvoicesProvider>().allInvoices;
      final settings = context.read<SettingsProvider>();
      final org = settings.org;
      final options = PdfTemplateOptions(
        logoBytes: settings.logoBytes,
        headerColorInt: 0xFF0F766E,
      );
      final bytes = await CustomPeriodPdfService.buildReport(
        docs,
        from: _customFrom,
        to: _customTo,
        org: org,
        options: options,
      );
      final fileName = CustomPeriodPdfService.fileName(_customFrom, _customTo);
      await Printing.sharePdf(bytes: bytes, filename: fileName);
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('تعذر تصدير PDF — حاول مجدداً')),
      );
    } finally {
      if (mounted) setState(() => _exportingCustom = false);
    }
  }
}
