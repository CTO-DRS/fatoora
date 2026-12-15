import 'dart:io';

import 'package:fatoora/commerce/store_time_zone.dart';
import 'package:fatoora/reports/daily_report.dart';
import 'package:fatoora/services/pdf_service.dart' show PdfTemplateOptions;
import 'package:fatoora/services/reports_pdf_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'generates the Arabic sample PDF using the store calendar and zone',
    () async {
      const timeZoneId = 'America/Los_Angeles';
      // At this instant Los Angeles is still on Dec 14, while UTC is Dec 15.
      final reportDate = StoreTimeZone.today(
        timeZoneId,
        now: DateTime.utc(2026, 12, 15, 5, 30),
      );
      expect(
        [reportDate.year, reportDate.month, reportDate.day],
        [2026, 12, 14],
      );
      expect(
        StoreTimeZone.reportLabel(timeZoneId, reportDate),
        'America/Los_Angeles (UTC-08:00)',
      );

      final report = DailyReport(
        storeId: 'isolated-pdf-sample',
        storeName: 'متجر تجريبي',
        reportDateIso: reportDate.toIso8601String().split('T').first,
        currency: 'ر.س',
        currencyDecimals: 2,
        timezoneOffsetMinutes: StoreTimeZone.offsetMinutes(
          timeZoneId,
          reportDate,
        ),
        // Deliberately stale: the PDF must use the canonical stored IANA zone.
        timezoneLabel: 'توقيت الجهاز (UTC+03:00)',
        timeZoneId: timeZoneId,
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
    },
  );
}
