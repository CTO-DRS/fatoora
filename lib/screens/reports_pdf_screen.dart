import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../intelligence/aging_engine.dart';
import '../intelligence/period_engine.dart';
import '../reports/daily_report.dart';
import '../services/file_service.dart';
import '../services/invoices_provider.dart';
import '../services/pdf_service.dart' show PdfTemplateOptions;
import '../services/daily_report_csv_service.dart';
import '../services/reports_pdf_service.dart';
import '../services/settings_provider.dart';
import '../services/statement_export_service.dart';
import '../utils/share_message.dart';

/// شاشة معاينة PDF للتقارير المحاسبية (أعمار الديون، كشف حساب
/// عميل، ملخص فترة) مع المشاركة والحفظ.
class ReportsPdfScreen extends StatefulWidget {
  const ReportsPdfScreen.aging({super.key})
    : kind = _Kind.aging,
      customerName = '',
      range = null,
      dailyReport = null;

  const ReportsPdfScreen.statement({super.key, required this.customerName})
    : kind = _Kind.statement,
      range = null,
      dailyReport = null;

  const ReportsPdfScreen.period({super.key, required this.range})
    : kind = _Kind.period,
      customerName = '',
      dailyReport = null;

  const ReportsPdfScreen.daily({super.key, required DailyReport report})
    : kind = _Kind.daily,
      customerName = '',
      range = null,
      dailyReport = report;

  final _Kind kind;
  final String customerName;
  final PeriodRange? range;
  final DailyReport? dailyReport;

  @override
  State<ReportsPdfScreen> createState() => _ReportsPdfScreenState();
}

enum _Kind { aging, statement, period, daily }

class _ReportsPdfScreenState extends State<ReportsPdfScreen> {
  Future<Uint8List>? _future;
  Uint8List? _bytes;
  String _fileName = 'تقرير.pdf';
  CustomerStatement? _statement;

  @override
  void initState() {
    super.initState();
    _future = _build();
  }

  String get _title {
    switch (widget.kind) {
      case _Kind.aging:
        return 'تقرير أعمار الديون';
      case _Kind.statement:
        return 'كشف حساب ${widget.customerName}';
      case _Kind.period:
        return 'ملخص الفترة';
      case _Kind.daily:
        return 'سند تقرير يومي';
    }
  }

  Future<Uint8List> _build() async {
    final docs = context.read<InvoicesProvider>().allInvoices;
    final settings = context.read<SettingsProvider>();
    final org = settings.org;
    final options = PdfTemplateOptions(
      template: settings.pdfTemplate,
      paperSize: settings.pdfPaperSize,
      headerColorInt: settings.headerColor,
      secondaryColorInt: settings.secondaryColor,
      a4MarginMm: settings.a4MarginMm,
      thermalMarginMm: settings.thermalMarginMm,
      fontScale: settings.fontScale,
      logoBytes: settings.logoBytes,
    );
    switch (widget.kind) {
      case _Kind.aging:
        final aging = AgingEngine.build(docs);
        _fileName = 'أعمار الديون ${ReportsPdfService.stamp()}.pdf';
        return ReportsPdfService.buildAgingReport(
          aging,
          org: org,
          options: options,
        );
      case _Kind.statement:
        final st = StatementBuilder.build(
          customerName: widget.customerName,
          docs: docs,
        );
        _statement = st;
        _fileName =
            'كشف حساب ${widget.customerName} ${ReportsPdfService.stamp()}.pdf';
        return ReportsPdfService.buildStatement(st, org: org, options: options);
      case _Kind.period:
        final report = PeriodEngine.build(
          docs,
          range: widget.range ?? PeriodRange.thisMonth,
        );
        _fileName = 'ملخص الفترة ${ReportsPdfService.stamp()}.pdf';
        return ReportsPdfService.buildPeriodReport(
          report,
          org: org,
          options: options,
        );
      case _Kind.daily:
        final report = widget.dailyReport;
        if (report == null) throw StateError('لقطة التقرير اليومي مفقودة');
        _fileName = 'سند تقرير يومي ${report.reportDateIso}.pdf';
        return ReportsPdfService.buildDailyReport(
          report,
          org: org,
          options: options,
        );
    }
  }

  void _regenerate() {
    setState(() {
      _bytes = null;
      _future = _build();
    });
  }

  Future<void> _share() async {
    final bytes = _bytes;
    if (bytes == null) return;
    try {
      await Printing.sharePdf(bytes: bytes, filename: _fileName);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('تعذر مشاركة الملف')));
    }
  }

  Future<void> _save() async {
    final bytes = _bytes;
    if (bytes == null) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final path = await FileService.savePdfBytes(bytes, _fileName);
      messenger.showSnackBar(
        SnackBar(
          content: Text('تم حفظ الملف في: $path'),
          duration: const Duration(seconds: 5),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('تعذر حفظ الملف على الجهاز')),
      );
    }
  }

  /// تصدير كشف الحساب الجاري إلى CSV وحفظه على الجهاز.
  Future<void> _exportStatementCsv() async {
    final st = _statement;
    if (st == null) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final org = context.read<SettingsProvider>().org;
      final path = await StatementExportService.exportStatementCsv(
        st,
        org: org,
      );
      messenger.showSnackBar(
        SnackBar(
          content: Text('تم حفظ كشف الحساب CSV في: $path'),
          duration: const Duration(seconds: 4),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('تعذر تصدير كشف الحساب')),
      );
    }
  }

  /// حفظ لقطة التقرير اليومي أو مشاركتها كملف CSV.
  Future<void> _exportDailyCsv({required bool share}) async {
    final report = widget.dailyReport;
    if (report == null) return;
    final fileName = DailyReportCsvService.fileName(report);
    final bytes = Uint8List.fromList(DailyReportCsvService.bytes(report));
    try {
      if (share) {
        await SharePlus.instance.share(
          ShareParams(
            files: [
              XFile.fromData(bytes, name: fileName, mimeType: 'text/csv'),
            ],
            title: 'سند تقرير يومي CSV ${report.reportDateIso}',
          ),
        );
        return;
      }
      final path = await FileService.saveBytes(
        bytes,
        fileName,
        folder: 'Fatoora_CSV',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تم حفظ التقرير CSV في: $path'),
          duration: const Duration(seconds: 5),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            share ? 'تعذرت مشاركة التقرير CSV' : 'تعذر حفظ التقرير CSV',
          ),
        ),
      );
    }
  }

  /// مشاركة رسالة واتساب نصية تضم ملخص كشف الحساب.
  Future<void> _shareStatementText() async {
    final st = _statement;
    if (st == null) return;
    final org = context.read<SettingsProvider>().org;
    final message = statementShareMessage(st, orgName: org.name);
    try {
      await SharePlus.instance.share(
        ShareParams(text: message, title: 'كشف حساب ${st.customerName}'),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('تعذر مشاركة كشف الحساب')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text('معاينة $_title'),
        actions: [
          if (widget.kind == _Kind.statement || widget.kind == _Kind.daily)
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded),
              tooltip: 'خيارات التصدير',
              onSelected: (v) {
                if (v == 'csv') _exportStatementCsv();
                if (v == 'text') _shareStatementText();
                if (v == 'daily_csv_save') _exportDailyCsv(share: false);
                if (v == 'daily_csv_share') _exportDailyCsv(share: true);
              },
              itemBuilder: (context) => [
                if (widget.kind == _Kind.statement) ...[
                  const PopupMenuItem(
                    value: 'csv',
                    child: Row(
                      children: [
                        Icon(Icons.table_view_rounded),
                        SizedBox(width: 10),
                        Text('تصدير CSV'),
                      ],
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'text',
                    child: Row(
                      children: [
                        Icon(Icons.chat_rounded),
                        SizedBox(width: 10),
                        Text('مشاركة نص واتساب'),
                      ],
                    ),
                  ),
                ],
                if (widget.kind == _Kind.daily) ...[
                  const PopupMenuItem(
                    value: 'daily_csv_save',
                    child: Row(
                      children: [
                        Icon(Icons.save_alt_rounded),
                        SizedBox(width: 10),
                        Text('حفظ التقرير CSV'),
                      ],
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'daily_csv_share',
                    child: Row(
                      children: [
                        Icon(Icons.share_rounded),
                        SizedBox(width: 10),
                        Text('مشاركة التقرير CSV'),
                      ],
                    ),
                  ),
                ],
              ],
            ),
        ],
      ),
      body: FutureBuilder<Uint8List>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('جارٍ تجهيز التقرير...'),
                ],
              ),
            );
          }
          if (snap.hasError || snap.data == null) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.error_outline, size: 40, color: scheme.error),
                  const SizedBox(height: 12),
                  const Text('تعذر إنشاء التقرير'),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: _regenerate,
                    icon: const Icon(Icons.refresh),
                    label: const Text('إعادة المحاولة'),
                  ),
                ],
              ),
            );
          }
          _bytes = snap.data;
          return PdfPreview(build: (format) async => snap.data!);
        },
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          decoration: BoxDecoration(
            color: scheme.surface,
            boxShadow: const [
              BoxShadow(
                color: Color(0x1F000000),
                blurRadius: 8,
                offset: Offset(0, -2),
              ),
            ],
          ),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _bytes == null ? null : _save,
                  icon: const Icon(Icons.save_alt_rounded),
                  label: const Text('حفظ في الجهاز'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _bytes == null ? null : _share,
                  icon: const Icon(Icons.share_rounded),
                  label: const Text('مشاركة'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
