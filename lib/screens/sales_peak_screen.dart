/// شاشة تحليل ذروة المبيعات بالساعة واليوم (البند 14).
///
/// تعرض تقرير [SalesPeakEngine] بيانياً:
/// - شريط ساعات اليوم (24 ساعة) بأعمدة نعناعية.
/// - شريط أيام الأسبوع (7 أيام) بأعمدة تيلية.
/// - بطاقات ملخص: ساعة الذروة، اليوم الأهدأ، متوسط الفاتورة.
/// - قائمة النصائح الذكية.
///
/// تأخذ البيانات من مزود الفواتير مباشرة، بلا قاعدة بيانات إضافية.
/// ألوان النعناعي #12B886 والتيل #0F766E بلا ذهبي.
library;

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../intelligence/sales_peak_engine.dart';
import '../services/invoices_provider.dart';
import '../services/pdf_service.dart' show PdfTemplateOptions;
import '../services/sales_peak_pdf_service.dart';
import '../services/settings_provider.dart';
import '../utils/formatters.dart';
import '../widgets/ui_kit.dart';

const Color _kMint = Color(0xFF12B886);
const Color _kTeal = Color(0xFF0F766E);

class SalesPeakScreen extends StatefulWidget {
  const SalesPeakScreen({super.key});

  @override
  State<SalesPeakScreen> createState() => _SalesPeakScreenState();
}

class _SalesPeakScreenState extends State<SalesPeakScreen> {
  SalesPeakReport? _report;
  bool _loading = true;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _loadReport();
  }

  void _loadReport() {
    final docs = context.read<InvoicesProvider>().allInvoices;
    final report = SalesPeakEngine.analyze(docs);
    if (mounted) {
      setState(() {
        _report = report;
        _loading = false;
      });
    }
  }

  Future<void> _exportPdf() async {
    final report = _report;
    if (report == null) return;
    setState(() => _exporting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final settings = context.read<SettingsProvider>();
      final org = settings.org;
      // خيارات القالب مع الشعار إن وُجد (بدون copyWith — نبنيها مباشرة).
      final options = PdfTemplateOptions(
        logoBytes: settings.logoBytes,
        headerColorInt: 0xFF0F766E, // تيل بدل الافتراضي الزمردي.
      );
      final bytes = await SalesPeakPdfService.buildReport(
        report,
        org: org,
        options: options,
      );
      final fileName = SalesPeakPdfService.fileName(DateTime.now());
      await Printing.sharePdf(bytes: bytes, filename: fileName);
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('تعذر تصدير PDF — حاول مجدداً')),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    final report = _report;
    if (report == null || report.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('تحليل ذروة المبيعات')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.bar_chart_rounded,
                  size: 64,
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.4),
                ),
                const SizedBox(height: 16),
                const Text(
                  'لا توجد فواتير كافية للتحليل بعد',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14),
                ),
                const SizedBox(height: 8),
                Text(
                  'بعد إضافة بضعة فواتير سيظهر هنا تحليل ساعات وأيام الذروة.',
                  textAlign: TextAlign.center,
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

    return Scaffold(
      appBar: AppBar(
        title: const Text('تحليل ذروة المبيعات'),
        actions: [
          IconButton(
            tooltip: 'تصدير PDF',
            icon: _exporting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.picture_as_pdf_rounded),
            onPressed: _exporting ? null : _exportPdf,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => _loadReport(),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _SummaryCard(report: report),
            const SizedBox(height: 14),
            const SectionHeader(
              title: 'المبيعات بالساعة',
              icon: Icons.schedule_rounded,
            ),
            const SizedBox(height: 10),
            _HourlyChart(report: report),
            const SizedBox(height: 14),
            const SectionHeader(
              title: 'المبيعات باليوم',
              icon: Icons.calendar_view_week_rounded,
            ),
            const SizedBox(height: 10),
            _DailyChart(report: report),
            const SizedBox(height: 14),
            const SectionHeader(
              title: 'نصائح ذكية',
              icon: Icons.lightbulb_outline_rounded,
            ),
            const SizedBox(height: 10),
            _InsightsCard(report: report),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.report});
  final SalesPeakReport report;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.insights_rounded, color: _kTeal, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'ملخص المبيعات',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _StatTile(
                    label: 'الفواتير',
                    value: '${report.totalCount}',
                    icon: Icons.receipt_long_rounded,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _StatTile(
                    label: 'الإجمالي',
                    value: fmtMoney(report.totalSales),
                    subtitle: report.currency,
                    icon: Icons.payments_rounded,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _StatTile(
                    label: 'المحصّل',
                    value: fmtMoney(report.totalCollected),
                    subtitle: report.currency,
                    icon: Icons.savings_rounded,
                  ),
                ),
              ],
            ),
            if (report.mixedCurrencies) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      size: 18,
                      color: Colors.amber,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'توجد عملات متعددة — التحليل للعملة الأكثر '
                        'استخداماً (${report.currency}) فقط.',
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
            const SizedBox(height: 12),
            if (report.dateRangeStart.isNotEmpty) ...[
              Text(
                'الفترة: ${_shortDate(report.dateRangeStart)} — '
                '${_shortDate(report.dateRangeEnd)}',
                style: TextStyle(
                  fontSize: 11,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _shortDate(String iso) {
    if (iso.length < 10) return iso;
    return iso.substring(0, 10);
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    this.subtitle,
    required this.icon,
  });
  final String label;
  final String value;
  final String? subtitle;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: _kMint.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: _kTeal),
          const SizedBox(height: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 14,
              color: scheme.onSurface,
            ),
          ),
          if (subtitle != null && subtitle!.isNotEmpty) ...[
            const SizedBox(height: 1),
            Text(
              subtitle!,
              style: TextStyle(
                fontSize: 9.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _HourlyChart extends StatelessWidget {
  const _HourlyChart({required this.report});
  final SalesPeakReport report;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final maxTotal = report.hourly.fold<double>(
      0,
      (m, b) => b.total > m ? b.total : m,
    );
    final peakHour = report.peakHour;
    final quietHour = report.quietHour;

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
            if (peakHour != null) ...[
              Row(
                children: [
                  Icon(Icons.arrow_upward_rounded, color: _kMint, size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'ساعة الذروة: ${_hourLabel(peakHour.hour)} '
                      '(${peakHour.count} فاتورة، ${fmtMoney(peakHour.total)} ${report.currency})',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
            ],
            if (quietHour != null && peakHour != quietHour) ...[
              Row(
                children: [
                  Icon(Icons.arrow_downward_rounded,
                      color: scheme.onSurfaceVariant, size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'الأهدأ: ${_hourLabel(quietHour.hour)} '
                      '(${quietHour.count} فاتورة)',
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ] else ...[
              const SizedBox(height: 8),
            ],
            SizedBox(
              height: 120,
              child: LayoutBuilder(
                builder: (context, c) {
                  final barWidth = (c.maxWidth / 24).clamp(6.0, 28.0);
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var h = 0; h < 24; h++)
                        Expanded(
                          child: _HourBar(
                            hour: h,
                            total: report.hourly[h].total,
                            maxTotal: maxTotal,
                            isPeak: peakHour?.hour == h,
                            isQuiet: quietHour?.hour == h && peakHour != quietHour,
                            barWidth: barWidth,
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: const [
                Text('0', style: TextStyle(fontSize: 9)),
                Text('6', style: TextStyle(fontSize: 9)),
                Text('12', style: TextStyle(fontSize: 9)),
                Text('18', style: TextStyle(fontSize: 9)),
                Text('23', style: TextStyle(fontSize: 9)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _hourLabel(int hour) {
    if (hour == 0) return '12 منتصف الليل';
    if (hour < 12) return '$hour صباحاً';
    if (hour == 12) return '12 ظهراً';
    return '${hour - 12} مساءً';
  }
}

class _HourBar extends StatelessWidget {
  const _HourBar({
    required this.hour,
    required this.total,
    required this.maxTotal,
    required this.isPeak,
    required this.isQuiet,
    required this.barWidth,
  });
  final int hour;
  final double total;
  final double maxTotal;
  final bool isPeak;
  final bool isQuiet;
  final double barWidth;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final heightPct = maxTotal > 0 ? (total / maxTotal).clamp(0.0, 1.0) : 0.0;
    final color = isPeak
        ? _kMint
        : isQuiet
            ? scheme.onSurfaceVariant.withValues(alpha: 0.3)
            : _kTeal.withValues(alpha: 0.6);
    return Tooltip(
      message: '$hour:00 — ${total > 0 ? total.toStringAsFixed(0) : '0'}',
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Container(
            width: barWidth * 0.7,
            height: (heightPct * 90).clamp(2.0, 90.0),
            decoration: BoxDecoration(
              color: color,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(2),
                topRight: Radius.circular(2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DailyChart extends StatelessWidget {
  const _DailyChart({required this.report});
  final SalesPeakReport report;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final maxTotal = report.daily.fold<double>(
      0,
      (m, b) => b.total > m ? b.total : m,
    );
    final peakDay = report.peakDay;
    final quietDay = report.quietDay;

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
            if (peakDay != null) ...[
              Row(
                children: [
                  Icon(Icons.star_rounded, color: _kMint, size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'يوم الذروة: ${peakDay.label} '
                      '(${peakDay.count} فاتورة، ${fmtMoney(peakDay.total)} ${report.currency})',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            SizedBox(
              height: 120,
              child: LayoutBuilder(
                builder: (context, c) {
                  final barWidth = (c.maxWidth / 7).clamp(20.0, 60.0);
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      for (final b in report.daily)
                        _DayBar(
                          day: b,
                          maxTotal: maxTotal,
                          isPeak: peakDay?.weekday == b.weekday,
                          isQuiet: quietDay?.weekday == b.weekday && peakDay != quietDay,
                          barWidth: barWidth * 0.7,
                        ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                for (final b in report.daily)
                  Expanded(
                    child: Text(
                      b.label.replaceAll('ال', ''),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 9,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DayBar extends StatelessWidget {
  const _DayBar({
    required this.day,
    required this.maxTotal,
    required this.isPeak,
    required this.isQuiet,
    required this.barWidth,
  });
  final DayBin day;
  final double maxTotal;
  final bool isPeak;
  final bool isQuiet;
  final double barWidth;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final heightPct = maxTotal > 0 ? (day.total / maxTotal).clamp(0.0, 1.0) : 0.0;
    final color = isPeak
        ? _kMint
        : isQuiet
            ? scheme.onSurfaceVariant.withValues(alpha: 0.3)
            : _kTeal.withValues(alpha: 0.6);
    return Tooltip(
      message: '${day.label} — ${day.total > 0 ? day.total.toStringAsFixed(0) : '0'}',
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Container(
            width: barWidth,
            height: (heightPct * 90).clamp(2.0, 90.0),
            decoration: BoxDecoration(
              color: color,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(3),
                topRight: Radius.circular(3),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InsightsCard extends StatelessWidget {
  const _InsightsCard({required this.report});
  final SalesPeakReport report;

  @override
  Widget build(BuildContext context) {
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
            for (var i = 0; i < report.insights.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    margin: const EdgeInsets.only(top: 2),
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: _kMint.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: Text(
                        '${i + 1}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: _kTeal,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      report.insights[i],
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.5,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
