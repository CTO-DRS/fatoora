import 'package:flutter/material.dart';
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
import 'deferred_customers_screen.dart';
import 'loyalty_screen.dart';
import 'open_editor.dart';
import 'purchase_edit_screen.dart';
import 'advanced_bi_screen.dart';
import 'business_intelligence_screen.dart';
import 'sales_peak_screen.dart';
import '../security/access_control.dart';
import '../security/clipboard_guard.dart';
import '../security/access_gate.dart';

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
  PeriodRange _range = PeriodRange.thisMonth;
  PeriodRange _vatRange = PeriodRange.thisMonth;
  String? _statementCustomer;

  // ---------- تقرير فترة مخصص (بند 14) ----------
  DateTime _customFrom = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _customTo = DateTime(DateTime.now().year, DateTime.now().month + 1, 1);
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
    final ctrl = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    final intent = GeneralShortcutsEngine.resolve(
      event.logicalKey,
      ctrl,
      shift,
    );
    if (intent == null) return false;
    // تحقق أن القصد متاح لشاشة التقارير.
    final available = GeneralShortcutsEngine.bindingsFor(ShortcutScreen.reports);
    final isAvailable = available.any((b) => b.intent == intent) ||
        intent == GeneralShortcutIntent.back;
    if (!isAvailable) return false;
    WidgetsBinding.instance.addPostFrameCallback((_) => _runShortcut(intent));
    return true;
  }

  void _runShortcut(GeneralShortcutIntent intent) {
    if (!mounted) return;
    switch (intent) {
      case GeneralShortcutIntent.back:
        Navigator.of(context).maybePop();
        break;
      case GeneralShortcutIntent.export:
        // تصدير تقرير الفترة المخصص.
        _exportCustomPeriod();
        break;
      case GeneralShortcutIntent.search:
        // التمرير لأعلى للبحث (لا حقل بحث صريح هنا — نتركه للوحة القيادة).
        break;
      case GeneralShortcutIntent.print:
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('استخدم زر «تصدير PDF» في القسم المطلوب')),
        );
        break;
      default:
        break;
    }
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
          actions: [
            buildShortcutsHelpButton(context, ShortcutScreen.reports),
          ],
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
                MaterialPageRoute(
                    builder: (_) => const AdvancedBIScreen()),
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
                      child: const Icon(Icons.auto_awesome_rounded,
                          color: Color(0xFF0F766E)),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'توصيات استباقية + ربحية + توقعات + تسعير ديناميكي + RFM',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                          Text(
                            'تنبيهات ذكية، ربحية الأصناف، توقعات المبيعات، '
                            'تسعير حسب الطلب والموسم، تحليل سلوك العملاء.',
                            style: TextStyle(
                                fontSize: 11.5,
                                color: scheme.onSurfaceVariant),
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
                    builder: (_) => const BusinessIntelligenceScreen()),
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
                      child: const Icon(Icons.psychology_rounded,
                          color: Color(0xFF0F766E)),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'تسعير ذكي + تنبؤ + شذوذ + توصيات',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 15),
                          ),
                          Text(
                            'خوارزميات ذكاء تجاري: اقتراح أسعار، تنبؤ إعادة طلب، '
                            'كشف شذوذ، توصية عملاء، أنماط موسمية.',
                            style: TextStyle(
                                fontSize: 12,
                                color: scheme.onSurfaceVariant),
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
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'متى تبيع أكثر؟ تحليل ساعات اليوم وأيام الأسبوع '
                            'مع نصائح لجدولة الموظفين والعروض.',
                            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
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
                              color: statusColor(PaymentStatus.unpaid)
                                  .withValues(alpha: 0.08),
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
            SectionHeader(title: 'لوحة الأرباح', icon: Icons.trending_up_rounded),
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
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const LoyaltyScreen()),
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
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'نقاط العملاء وكوبونات الخصم وجداول التقسيط.',
                            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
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
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(emptyMsg)));
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
  }

  // ---------- تقرير فترة مخصص (بند 14) ----------

  Widget _buildCustomPeriodCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.event_note_rounded, color: const Color(0xFF0F766E), size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'حدّد فترة زمنية مخصصة وصدّر تقرير PDF بهوية متجرك',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _dateTile(
                    context,
                    label: 'من تاريخ',
                    date: _customFrom,
                    onTap: () => _pickDate(isFrom: true),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Text('—'),
                ),
                Expanded(
                  child: _dateTile(
                    context,
                    label: 'إلى تاريخ',
                    date: _customTo,
                    onTap: () => _pickDate(isFrom: false),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF0F766E),
                ),
                onPressed: _exportingCustom ? null : _exportCustomPeriod,
                icon: _exportingCustom
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.picture_as_pdf_rounded, size: 18),
                label: const Text('تصدير PDF'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dateTile(
    BuildContext context, {
    required String label,
    required DateTime date,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFF12B886).withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: const Color(0xFF12B886).withValues(alpha: 0.3),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(
                  Icons.calendar_today_rounded,
                  size: 14,
                  color: const Color(0xFF0F766E),
                ),
                const SizedBox(width: 6),
                Text(
                  '${date.year}/${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: Color(0xFF0F2A24),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final initial = isFrom ? _customFrom : _customTo;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() {
      if (isFrom) {
        _customFrom = picked;
        // ضمان أن «من» قبل «إلى».
        if (!_customFrom.isBefore(_customTo)) {
          _customTo = DateTime(_customFrom.year, _customFrom.month, _customFrom.day + 1);
        }
      } else {
        _customTo = picked;
        if (!_customTo.isAfter(_customFrom)) {
          _customFrom = DateTime(_customTo.year, _customTo.month, _customTo.day - 1);
        }
      }
    });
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

  /// بطاقة لوحة الأرباح: الإجماليات + أعلى الأصناف ربحاً + الخاسرة.
  Widget _profitDashboardCard(BuildContext context, ProfitDashboard dashboard) {
    final scheme = Theme.of(context).colorScheme;
    const teal = Color(0xFF0F766E);
    const accent = Color(0xFF12B886);
    if (dashboard.isEmpty) {
      return SoftCard(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Center(
            child: Text(
              'لا توجد مبيعات بالتكلفة المعروفة لعرض الأرباح',
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
          ),
        ),
      );
    }
    return SoftCard(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.trending_up_rounded, color: teal, size: 20),
                const SizedBox(width: 8),
                const Text('الربح الإجمالي', style: TextStyle(fontWeight: FontWeight.bold)),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    'هامش ${(dashboard.totalMargin * 100).toStringAsFixed(1)}%',
                    style: const TextStyle(color: teal, fontWeight: FontWeight.bold, fontSize: 12.5),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _vatRowLine('الإيراد', dashboard.totalRevenue, '', scheme.onSurface),
            _vatRowLine('التكلفة', dashboard.totalCost, '', scheme.onSurfaceVariant),
            _vatRowLine('صافي الربح', dashboard.totalProfit, '', dashboard.totalProfit >= 0 ? accent : scheme.error, bold: true),
            if (dashboard.unknownCostRevenue > 0)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  'إيراد بلا تكلفة معروفة: ${fmtMoney(dashboard.unknownCostRevenue)}',
                  style: TextStyle(fontSize: 11.5, color: scheme.tertiary),
                ),
              ),
            const SizedBox(height: 12),
            Text('الأصناف الأعلى ربحاً', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: scheme.onSurface)),
            const SizedBox(height: 6),
            for (final r in dashboard.rows.take(5))
              _profitRowLine(r, accent),
            if (dashboard.losses.isNotEmpty) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(Icons.trending_down_rounded, size: 16, color: scheme.error),
                  const SizedBox(width: 6),
                  Text('أصناف خاسرة (${dashboard.losses.length})', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: scheme.error)),
                ],
              ),
              const SizedBox(height: 6),
              for (final r in dashboard.losses.take(5))
                _profitRowLine(r, scheme.error),
            ],
          ],
        ),
      ),
    );
  }

  Widget _profitRowLine(ProductProfitRow r, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(r.name, style: const TextStyle(fontSize: 12.5)),
          ),
          Expanded(
            flex: 2,
            child: Text(
              'ربح ${fmtMoney(r.profit)}',
              style: TextStyle(fontSize: 12.5, color: color, fontWeight: FontWeight.bold),
              textAlign: TextAlign.end,
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              'هامش ${(r.margin * 100).toStringAsFixed(0)}%',
              style: TextStyle(fontSize: 12, color: color),
              textAlign: TextAlign.end,
            ),
          ),
        ],
      ),
    );
  }

  /// بطاقة تقرير ضريبة القيمة المضافة: صف لكل عملة + الإجماليات.
  Widget _vatReportCard(BuildContext context, VatReport report) {
    final scheme = Theme.of(context).colorScheme;
    const teal = Color(0xFF0F766E);
    const accent = Color(0xFF12B886);
    if (report.isEmpty) {
      return SoftCard(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Center(
            child: Text(
              'لا توجد حركات خاضعة للضريبة في هذه الفترة',
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
          ),
        ),
      );
    }
    return SoftCard(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.receipt_long_rounded, color: teal, size: 20),
                const SizedBox(width: 8),
                const Text(
                  'ضريبة المخرجات والمدخلات',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: teal.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    'الصافي المستحق: ${fmtMoney(report.totalPayable)}',
                    style: const TextStyle(color: teal, fontWeight: FontWeight.bold, fontSize: 12.5),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            for (final r in report.rows) ...[
              _vatRowLine('صافي المبيعات', r.salesNet, r.currency, scheme.onSurface),
              _vatRowLine('ضريبة المخرجات (+)', r.outputVat, r.currency, accent),
              _vatRowLine('صافي المشتريات', r.purchasesNet, r.currency, scheme.onSurface),
              _vatRowLine('ضريبة المدخلات (−)', r.inputVat, r.currency, scheme.onSurfaceVariant),
              const Divider(height: 14),
              _vatRowLine('المستحق ${r.currency}', r.payable, r.currency, teal, bold: true),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }

  Widget _vatRowLine(String label, double amount, String currency, Color color, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 13, fontWeight: bold ? FontWeight.bold : FontWeight.normal),
            ),
          ),
          Text(
            '${fmtMoney(amount)}${currency.isEmpty ? '' : ' $currency'}',
            style: TextStyle(
              fontSize: 13,
              color: color,
              fontWeight: bold ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _exportVatCsv() async {
    final messenger = ScaffoldMessenger.of(context);
    final docs = context.read<InvoicesProvider>().allInvoices;
    final purchases = context.read<InventoryProvider>().purchases;
    final report = VatReportEngine.build(
      invoices: docs,
      purchases: purchases,
      range: _vatRange,
    );
    if (report.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('لا توجد بيانات ضريبية لتصديرها')),
      );
      return;
    }
    try {
      final path = await exportVatReportCsv(report);
      messenger.showSnackBar(
        SnackBar(
          content: Text('تم حفظ تقرير الضريبة في: $path'),
          duration: const Duration(seconds: 4),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('تعذر تصدير تقرير الضريبة')),
      );
    }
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

/// ورقة المطابقة الذكية للدفعة الواردة (v0.3.8): إدخال المبلغ
/// والعملة والتاريخ والملاحظة، ثم عرض الاقتراحات المرتبة بأسبابها
/// العربية وتحذيرات المحرك — الاختيار يفتح المحرر عبر النقطة
/// المركزية، لا حفظ صامت أبداً.
class _SmartMatchingSheet extends StatefulWidget {
  const _SmartMatchingSheet();

  @override
  State<_SmartMatchingSheet> createState() => _SmartMatchingSheetState();
}

class _SmartMatchingSheetState extends State<_SmartMatchingSheet> {
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  late String _currency;
  MatchSide _side = MatchSide.sales;
  DateTime _date = DateTime.now();
  PaymentMatchingReport? _report;
  PaymentAllocationPlan? _allocation;
  String? _inputError;

  @override
  void initState() {
    super.initState();
    _currency = context.read<SettingsProvider>().defaultCurrency;
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  /// العملات المتاحة من المستندات المفتوحة بجهة المطابقة الحالية
  /// + العملة الافتراضية دائماً.
  List<String> _currencyOptions() {
    final set = <String>{_currency};
    if (_side == MatchSide.purchases) {
      for (final p in context.read<InventoryProvider>().purchases) {
        final c = p.currency.trim();
        if (c.isNotEmpty) set.add(c);
      }
    } else {
      for (final d in context.read<InvoicesProvider>().allInvoices) {
        final c = d.currency.trim();
        if (c.isNotEmpty) set.add(c);
      }
    }
    return set.toList();
  }

  /// المرشحون حسب جهة المطابقة:
  /// - مبيعات: الفواتير وإشعارات المدين غير المسددة — الجرد وعروض
  ///   الأسعار لا تحمل دفعات.
  /// - مشتريات: مستندات المشتريات غير المسددة (المتبقي = الإجمالي
  ///   − المدفوع، محسوباً في النموذج الأم نفسه) — اسم المورد هو
  ///   الطرف، ورقم المستند PUR-XXXX.
  List<OpenDocCandidate> _candidates() {
    if (_side == MatchSide.purchases) {
      final purchases = context.read<InventoryProvider>().purchases;
      return [
        for (final p in purchases)
          if (p.remaining > 0)
            OpenDocCandidate(
              id: p.id,
              docNumber: p.docNumber.isEmpty ? 'مشتريات #${p.id}' : p.docNumber,
              docTypeLabel: 'فاتورة مشتريات',
              clientName: p.supplierName,
              currency: p.currency,
              remaining: p.remaining,
              dateIso: p.dateIso,
              refNumber: p.refNumber,
            ),
      ];
    }
    final docs = context.read<InvoicesProvider>().allInvoices;
    return [
      for (final d in docs)
        if (d.docType == DocType.invoice || d.docType == DocType.debitNote)
          if (d.remaining > 0)
            OpenDocCandidate(
              id: d.id,
              docNumber: d.docNumber,
              docTypeLabel: d.docType.label,
              clientName: d.clientName,
              currency: d.currency,
              remaining: d.remaining,
              dateIso: d.dateIso,
              refNumber: d.refNumber,
            ),
    ];
  }

  void _run() {
    final amount = double.tryParse(_amountCtrl.text.trim().replaceAll(',', ''));
    setState(() {
      _inputError = null;
      _report = null;
      _allocation = null;
    });
    if (amount == null || amount <= 0) {
      setState(() => _inputError = 'أدخل مبلغ الدفعة بأرقام صحيحة موجبة.');
      return;
    }
    final probe = IncomingPaymentProbe(
      amount: amount,
      currency: _currency.trim(),
      dateIso: _date.toIso8601String(),
      note: _noteCtrl.text.trim(),
    );
    final candidates = _candidates();
    setState(() {
      _report = PaymentMatchingEngine.match(probe, candidates, side: _side);
      // خطة التوزيع للمبلغ الذي يتجاوز أكبر متبقي — نفس المرشحين
      // ونفس مدخل الدفعة، لا مسار إدخال ثانٍ.
      _allocation = PaymentAllocationEngine.allocate(probe, candidates);
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _date = picked);
  }

  String _fmtDate(String iso) {
    final s = iso.trim();
    return s.length >= 10 ? s.substring(0, 10) : s;
  }

  String _curSuffix(String currency) {
    final c = currency.trim();
    return c.isEmpty ? '' : ' $c';
  }

  /// فتح المستند المختار في محرره الأم: فاتورة بإعادة غلاف خفيف
  /// بالمعرف فقط وopenEditor يجلبها من قاعدة البيانات نفسها،
  /// ومشتريات بمستند المشتريات الكامل من المزود نفسه — المسار الأم
  /// الوحيد في الحالتين، بلا مسار حفظ ثانٍ.
  void _openSuggestion(PaymentMatchSuggestion s) {
    if (_side == MatchSide.purchases) {
      final purchases = context.read<InventoryProvider>().purchases;
      PurchaseDoc? target;
      for (final p in purchases) {
        if (p.id == s.doc.id) {
          target = p;
          break;
        }
      }
      if (target == null) return; // غياب مفاجئ — لا فتح بلا مستند أم.
      Navigator.of(context).pop(SmartMatchTarget.purchase(target));
      return;
    }
    final shell = InvoiceDoc(
      id: s.doc.id,
      docNumber: s.doc.docNumber,
      docType: DocType.invoice,
      dateIso: s.doc.dateIso,
      clientName: s.doc.clientName,
      currency: s.doc.currency,
    );
    Navigator.of(context).pop(SmartMatchTarget.invoice(shell));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final report = _report;
    final allocation = _allocation;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 12,
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _side == MatchSide.purchases
                    ? 'مطابقة ذكية لدفعة دُفعت لمورد'
                    : 'مطابقة ذكية لدفعة واردة من عميل',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'الاقتراح عرض فقط — التسجيل الفعلي من محرر المستند نفسه.',
                style: TextStyle(
                  fontSize: 10.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
              SegmentedButton<MatchSide>(
                segments: const [
                  ButtonSegment(
                    value: MatchSide.sales,
                    icon: Icon(Icons.receipt_long_rounded, size: 16),
                    label: Text('مبيعات'),
                  ),
                  ButtonSegment(
                    value: MatchSide.purchases,
                    icon: Icon(Icons.local_shipping_rounded, size: 16),
                    label: Text('مشتريات'),
                  ),
                ],
                selected: {_side},
                onSelectionChanged: (sel) {
                  if (sel.isNotEmpty && sel.first != _side) {
                    setState(() {
                      _side = sel.first;
                      _report = null;
                      _allocation = null;
                      _inputError = null;
                    });
                  }
                },
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _amountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'مبلغ الدفعة',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<String>(
                      initialValue: _currency,
                      isDense: true,
                      decoration: const InputDecoration(
                        labelText: 'العملة',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final c in _currencyOptions())
                          DropdownMenuItem(value: c, child: Text(c)),
                      ],
                      onChanged: (v) {
                        if (v != null && v.trim().isNotEmpty) {
                          setState(() => _currency = v);
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(Icons.event_rounded, size: 16, color: scheme.primary),
                  const SizedBox(width: 6),
                  Text(
                    'تاريخ الدفعة: ${_fmtDate(_date.toIso8601String())}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  const Spacer(),
                  TextButton(onPressed: _pickDate, child: const Text('تغيير')),
                ],
              ),
              TextField(
                controller: _noteCtrl,
                decoration: InputDecoration(
                  labelText: _side == MatchSide.purchases
                      ? 'الملاحظة (اختياري — اسم المورد أو رقم مستند المشتريات)'
                      : 'الملاحظة (اختياري — اسم العميل أو رقم الفاتورة)',
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              if (_inputError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _inputError!,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: scheme.error,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _run,
                  icon: const Icon(Icons.search_rounded, size: 18),
                  label: const Text('ابحث عن مستندات مطابقة'),
                ),
              ),
              if (report != null) ...[
                const Divider(height: 22),
                Text(
                  report.suggestions.isEmpty
                      ? 'لا اقتراحات — راجع التحذيرات:'
                      : 'المستندات المرشحة (بترتيب الثقة) — المستندات '
                            'المفحوصة: ${report.scannedCount}:',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                for (final s in report.suggestions)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: InkWell(
                      onTap: () => _openSuggestion(s),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: scheme.primary.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${s.doc.docNumber} — ${s.doc.docTypeLabel}',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                Text(
                                  'الثقة ${(s.confidence * 100).round()}%',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: scheme.primary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${_side.partyLabel}: ${s.doc.clientName} • المتبقي: '
                              '${fmtMoney(s.doc.remaining)}'
                              '${_curSuffix(s.doc.currency)} • '
                              'تاريخ: ${_fmtDate(s.doc.dateIso)}',
                              style: TextStyle(
                                fontSize: 11,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 4),
                            for (final reason in s.reasons)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(
                                      Icons.check_circle_outline_rounded,
                                      size: 12,
                                      color: scheme.primary,
                                    ),
                                    const SizedBox(width: 5),
                                    Expanded(
                                      child: Text(
                                        reason,
                                        style: const TextStyle(fontSize: 10.5),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            const SizedBox(height: 5),
                            Text(
                              'اضغط لفتح المستند في المحرر وتسجيل الدفعة بنفسك',
                              style: TextStyle(
                                fontSize: 10,
                                color: scheme.onSurfaceVariant,
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (allocation != null && allocation.entries.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: scheme.tertiary.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: scheme.tertiary.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.call_split_rounded,
                              size: 15,
                              color: scheme.tertiary,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                allocation.isMultiDoc
                                    ? 'خطة توزيع الدفعة على '
                                          '${allocation.entries.length} مستندات '
                                          '(الأقدم أولاً):'
                                    : 'الدفعة تتجاوز متبقي المستند المفتوح '
                                          'الوحيد:',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        for (final entry in allocation.entries)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              entry.summaryLine,
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                        const SizedBox(height: 5),
                        Text(
                          'الخطة عرض فقط — سجّل كل جزء يدوياً من محرر كل '
                          'مستند، بترتيب الأقدم أولاً وفق اصطلاح توزيع '
                          'الدفعات.',
                          style: TextStyle(
                            fontSize: 10,
                            color: scheme.onSurfaceVariant,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (report.warnings.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  for (final w in report.warnings)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            size: 14,
                            color: scheme.tertiary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              w,
                              style: TextStyle(
                                fontSize: 11,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// ورقة التقرير الذكي الشامل (v0.3.13): تولّد التقرير من المحركات
/// الأم نفسها وتعرضه أقساماً ملونة بالخطورة، مع نسخ ومشاركة النص
/// الكامل — عرض فقط، لا حفظ صامت أبداً.
class _SmartReportSheet extends StatelessWidget {
  const _SmartReportSheet({required this.docs});

  final List<InvoiceDoc> docs;

  /// لون الخطورة — نفس لوحة مركز التنبيهات دون استيراد دائري.
  static Color _severityColor(SmartReportSeverity s) {
    switch (s) {
      case SmartReportSeverity.critical:
        return const Color(0xFFDC2626);
      case SmartReportSeverity.warning:
        return const Color(0xFFD97706);
      case SmartReportSeverity.info:
        return const Color(0xFF2563EB);
      case SmartReportSeverity.ok:
        return const Color(0xFF16A34A);
    }
  }

  /// بطاقة قسم واحدة: ترويسة بعنوانه وخطورة محركه الأم وأسطره.
  Widget _sectionCard(BuildContext context, SmartReportSection s) {
    final scheme = Theme.of(context).colorScheme;
    final color = _severityColor(s.severity);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    s.title,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                Text(
                  s.severity.label,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (final line in s.lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '• ',
                      style: TextStyle(fontSize: 11, height: 1.5, color: color),
                    ),
                    Expanded(
                      child: Text(
                        line,
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.5,
                          color: scheme.onSurfaceVariant,
                        ),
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

  SmartReport _buildReport() {
    // المحرك الأم نفسه الذي تغذيه لوحة القيادة — لا إعادة حساب في
    // مسار ثانٍ، وكل قسم في التقرير مخرج محرك مختبر كما هو.
    final report = IntelligenceEngine.analyze(docs);
    final alerts = AlertCenterEngine.build(docs: docs);
    return SmartReportEngine.build(
      docs: docs,
      kpis: report.kpis,
      alerts: alerts,
      aging: report.aging,
      forecast: report.forecast,
      proactive: report.proactive,
      topClients: report.topClients,
      topItems: report.topItems,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final report = _buildReport();
    final text = report.toPlainText();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.85,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.auto_awesome_rounded,
                      size: 20,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'التقرير الذكي الشامل',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: _severityColor(report.worst)
                            .withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        report.noData
                            ? 'لا بيانات بعد'
                            : 'أسوأ خطورة: ${report.worst.label}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: _severityColor(report.worst),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      if (report.noData)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Text(
                            report.sections.first.lines.first,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        )
                      else
                        ...report.sections
                            .where((s) => !s.isEmpty)
                            .map((s) => _sectionCard(context, s)),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          // R5 (المرحلة 1): التقرير يحوي مبالغاً حساسة —
                          // تُنسخ عبر الحارس وتُمسح تلقائياً بعد المهلة.
                          await ClipboardGuard.instance.copySensitive(text);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'تم نسخ التقرير الكامل إلى الحافظة',
                                ),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        label: const Text('نسخ التقرير'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () async {
                          await SharePlus.instance.share(
                            ShareParams(
                              text: text,
                              title: 'التقرير الذكي الشامل',
                            ),
                          );
                        },
                        icon: const Icon(Icons.ios_share_rounded, size: 18),
                        label: const Text('مشاركة نصية'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // تصدير PDF (v0.3.14): نفس التقرير المعروض إلى ملف
                // بخط Amiri وهوية التطبيق — مسار المشاركة الأم نفسه
                // المستخدم في تقرير الذكاء، لا حفظ صامت أبداً.
                FilledButton.tonalIcon(
                  onPressed: () async {
                    final settings = context.read<SettingsProvider>();
                    final messenger = ScaffoldMessenger.of(context);
                    try {
                      final bytes = await SmartReportPdfService.buildReport(
                        report,
                        org: settings.org,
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
                          filename: SmartReportPdfService.fileName(
                            report.generatedAt,
                          ),
                        );
                      } catch (_) {
                        try {
                          await Printing.layoutPdf(
                            onLayout: (_) async => bytes,
                          );
                        } catch (_) {
                          messenger.showSnackBar(
                            const SnackBar(
                              content: Text('تعذر فتح ملف التقرير'),
                            ),
                          );
                        }
                      }
                    } catch (_) {
                      messenger.showSnackBar(
                        const SnackBar(
                          content: Text('تعذر توليد ملف التقرير'),
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                  label: const Text('تصدير PDF'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
