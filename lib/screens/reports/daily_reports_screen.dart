import 'package:flutter/material.dart';

import '../../database/db_helper.dart';
import '../../reports/daily_report.dart';
import '../reports_pdf_screen.dart';
import 'daily_report_editor_screen.dart';

/// أرشيف لقطات التقارير اليومية الخاصة بالمتجر النشط.
class DailyReportsScreen extends StatefulWidget {
  const DailyReportsScreen({super.key});

  @override
  State<DailyReportsScreen> createState() => _DailyReportsScreenState();
}

class _DailyReportsScreenState extends State<DailyReportsScreen> {
  List<DailyReport> _reports = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final reports = await DbHelper.instance.getDailyReports();
      if (!mounted) return;
      setState(() {
        _reports = reports;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'تعذر تحميل سجل التقارير اليومية.';
        _loading = false;
      });
    }
  }

  Future<void> _create() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const DailyReportEditorScreen()),
    );
    if (saved == true && mounted) await _reload();
  }

  Future<void> _edit(DailyReport report) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => DailyReportEditorScreen(existing: report),
      ),
    );
    if (saved == true && mounted) await _reload();
  }

  Future<void> _preview(DailyReport report) => Navigator.of(context).push<void>(
    MaterialPageRoute(builder: (_) => ReportsPdfScreen.daily(report: report)),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('التقارير اليومية'),
        actions: [
          IconButton(
            tooltip: 'إنشاء سند يومي',
            onPressed: _create,
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _create,
        icon: const Icon(Icons.add_rounded),
        label: const Text('سند جديد'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _MessageState(
              icon: Icons.cloud_off_rounded,
              text: _error!,
              action: FilledButton.tonalIcon(
                onPressed: _reload,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('إعادة المحاولة'),
              ),
            )
          : _reports.isEmpty
          ? _MessageState(
              icon: Icons.receipt_long_outlined,
              text: 'لا توجد تقارير محفوظة لهذا المتجر بعد.',
              action: FilledButton.icon(
                onPressed: _create,
                icon: const Icon(Icons.add_rounded),
                label: const Text('إنشاء أول سند'),
              ),
            )
          : RefreshIndicator(
              onRefresh: _reload,
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                itemCount: _reports.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final report = _reports[index];
                  final remainingColor = report.isDeficit
                      ? scheme.error
                      : scheme.primary;
                  return Card(
                    clipBehavior: Clip.antiAlias,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              CircleAvatar(
                                backgroundColor: scheme.primaryContainer,
                                foregroundColor: scheme.onPrimaryContainer,
                                child: const Icon(Icons.today_rounded),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'تقرير ${report.reportDateIso}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '${report.storeName} • ${report.currency}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: scheme.onSurfaceVariant,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'تعديل نسخة السند',
                                onPressed: () => _edit(report),
                                icon: const Icon(Icons.edit_outlined),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 16,
                            runSpacing: 8,
                            children: [
                              _SummaryText(
                                label: 'المبيعات',
                                value: _money(report.salesTotalMinor, report),
                              ),
                              _SummaryText(
                                label: 'المصروفات',
                                value: _money(
                                  report.expensesTotalMinor,
                                  report,
                                ),
                              ),
                              _SummaryText(
                                label: report.isDeficit ? 'العجز' : 'المتبقي',
                                value: _money(report.remainingMinor, report),
                                color: remainingColor,
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.tonalIcon(
                              onPressed: () => _preview(report),
                              icon: const Icon(Icons.picture_as_pdf_rounded),
                              label: const Text('فتح المعاينة / تصدير PDF'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }

  String _money(int minor, DailyReport report) =>
      '${formatMinorAmount(minor, report.currencyDecimals)} ${report.currency}';
}

class _SummaryText extends StatelessWidget {
  const _SummaryText({required this.label, required this.value, this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: color ?? scheme.onSurface,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _MessageState extends StatelessWidget {
  const _MessageState({required this.icon, required this.text, this.action});

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 42, color: scheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}
