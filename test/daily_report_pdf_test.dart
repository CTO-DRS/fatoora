import 'dart:io';

import 'package:fatoora/reports/daily_report.dart';
import 'package:fatoora/services/pdf_service.dart' show PdfTemplateOptions;
import 'package:fatoora/services/reports_pdf_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('generates the requested Arabic daily-report PDF sample', () async {
    final report = DailyReport(
      storeId: 'isolated-pdf-sample',
      storeName: 'متجر تجريبي',
      reportDateIso: '2026-12-14',
      currency: 'ر.س',
      currencyDecimals: 2,
      timezoneOffsetMinutes: 180,
      timezoneLabel: 'التوقيت المحلي للجهاز (UTC+03:00)',
      yesterdaySales: DailyReportSalesSnapshot.manual(83000),
      todaySales: DailyReportSalesSnapshot.manual(58500),
      expenses: const [
        DailyReportSource(
          localKey: 'manual:electricity',
          kind: 'manual',
          description: 'الكهرباء',
          amountMinor: 80000,
          sourceAmountMinor: 80000,
        ),
        DailyReportSource(
          localKey: 'manual:abbas',
          kind: 'manual',
          description: 'عباس',
          amountMinor: 20000,
          sourceAmountMinor: 20000,
        ),
        DailyReportSource(
          localKey: 'manual:calculator',
          kind: 'manual',
          description: 'شراء آلة حاسبة',
          amountMinor: 8500,
          sourceAmountMinor: 8500,
        ),
      ],
      createdAtIso: '',
      updatedAtIso: '',
    );
    report.validate();

    final bytes = await ReportsPdfService.buildDailyReport(
      report,
      options: PdfTemplateOptions.defaults,
    );
    expect(bytes.length, greaterThan(1000));
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');

    const outputPath = String.fromEnvironment('DAILY_REPORT_PREVIEW_PATH');
    if (outputPath.isNotEmpty) {
      await File(outputPath).writeAsBytes(bytes, flush: true);
    }
  });
}
