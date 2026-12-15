import 'dart:convert';

import 'package:fatoora/commerce/store_time_zone.dart';
import 'package:fatoora/reports/daily_report.dart';
import 'package:fatoora/services/daily_report_csv_service.dart';
import 'package:flutter_test/flutter_test.dart';

DailyReport _report({
  String storeName = 'فرع الرياض',
  String reportDateIso = '2026-12-14',
  DailyReportSalesSnapshot? yesterdaySales,
  DailyReportSalesSnapshot? todaySales,
  List<DailyReportSource> expenses = const [],
}) => DailyReport(
  storeId: 'store-1',
  storeName: storeName,
  reportDateIso: reportDateIso,
  currency: 'SAR',
  currencyDecimals: 2,
  timezoneOffsetMinutes: 180,
  timezoneLabel: 'UTC+03:00',
  timeZoneId: StoreTimeZone.normalize('Asia/Riyadh'),
  yesterdaySales: yesterdaySales ?? DailyReportSalesSnapshot.manual(0),
  todaySales: todaySales ?? DailyReportSalesSnapshot.manual(0),
  expenses: expenses,
  createdAtIso: '2026-12-14T18:00:00Z',
  updatedAtIso: '2026-12-14T18:00:00Z',
);

DailyReportSource _manualExpense(String key, String description, int amount) =>
    DailyReportSource(
      localKey: key,
      kind: 'manual',
      description: description,
      amountMinor: amount,
      sourceAmountMinor: amount,
    );

List<List<String>> _parseCsv(String content) {
  final rows = <List<String>>[];
  var row = <String>[];
  var field = StringBuffer();
  var inQuotes = false;
  for (var i = 0; i < content.length; i++) {
    final char = content[i];
    if (inQuotes) {
      if (char == '"') {
        if (i + 1 < content.length && content[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        field.write(char);
      }
    } else if (char == '"') {
      inQuotes = true;
    } else if (char == ',') {
      row.add(field.toString());
      field = StringBuffer();
    } else if (char == '\r' || char == '\n') {
      if (char == '\r' && i + 1 < content.length && content[i + 1] == '\n') {
        i++;
      }
      row.add(field.toString());
      rows.add(row);
      row = <String>[];
      field = StringBuffer();
    } else {
      field.write(char);
    }
  }
  if (field.isNotEmpty || row.isNotEmpty) {
    row.add(field.toString());
    rows.add(row);
  }
  return rows;
}

void main() {
  group('DailyReportCsvService', () {
    test('exports totals, source rows, manual entries and preserved edits', () {
      const invoice = DailyReportSource(
        localKey: 'invoice:1',
        kind: 'invoice',
        sourceId: 1,
        reference: 'INV-001',
        dateIso: '2026-12-13T22:30:00Z',
        description: 'وصف معدل',
        sourceDescription: 'وصف أصلي',
        amountMinor: 12000,
        sourceAmountMinor: 10000,
      );
      const importedExpense = DailyReportSource(
        localKey: 'expense:40',
        kind: 'expense',
        sourceId: 40,
        reference: 'EXP-040',
        dateIso: '2026-12-14T10:00:00+03:00',
        description: 'رسوم توصيل',
        sourceDescription: 'رسوم شحن',
        amountMinor: 1500,
        sourceAmountMinor: 2000,
      );
      final report = _report(
        yesterdaySales: DailyReportSalesSnapshot.fromRecords([invoice]),
        todaySales: DailyReportSalesSnapshot.manual(8000),
        expenses: [
          importedExpense,
          _manualExpense('manual:1', 'مشتريات يدوية', 1000),
        ],
      );

      final rows = _parseCsv(DailyReportCsvService.build(report));
      expect(rows.first, DailyReportCsvService.headers);
      expect(rows.every((row) => row.length == 14), isTrue);

      List<String> summary(String label) =>
          rows.singleWhere((row) => row[0] == 'ملخص' && row[5] == label);
      expect(summary('إجمالي المبيعات')[11], '200.00');
      expect(summary('إجمالي المصروفات')[11], '25.00');
      expect(summary('المتبقي')[11], '175.00');

      final invoiceRow = rows.singleWhere((row) => row[8] == 'INV-001');
      expect(invoiceRow[6], '2026-12-13T22:30:00Z');
      expect(invoiceRow[10], '100.00');
      expect(invoiceRow[11], '120.00');
      expect(invoiceRow[13], contains('الوصف الأصلي: وصف أصلي'));

      final importedRow = rows.singleWhere((row) => row[8] == 'EXP-040');
      expect(importedRow[10], '20.00');
      expect(importedRow[11], '15.00');
      expect(importedRow[13], contains('الوصف الأصلي: رسوم شحن'));

      final manualExpenseRow = rows.singleWhere(
        (row) => row[9] == 'مشتريات يدوية',
      );
      expect(manualExpenseRow[7], 'إدخال يدوي');
      expect(manualExpenseRow[10], isEmpty);
      expect(manualExpenseRow[11], '10.00');
      expect(manualExpenseRow[6], isEmpty);

      final manualSaleRow = rows.singleWhere(
        (row) => row[5] == 'مبيعات اليوم' && row[0] == 'تفصيل',
      );
      expect(manualSaleRow[7], 'إدخال يدوي');
      expect(manualSaleRow[11], '80.00');
    });

    test(
      'protects formula text and correctly quotes commas, quotes and newlines',
      () {
        final description = '=HYPERLINK("x"),\nوصف بسطر ثانٍ';
        final report = _report(
          storeName: '  =SUM(A1:A2)',
          expenses: [_manualExpense('manual:danger', description, 500)],
        );

        final rows = _parseCsv(DailyReportCsvService.build(report));
        expect(rows[1][1], "'  =SUM(A1:A2)");
        final expense = rows.singleWhere(
          (row) => row[7] == 'إدخال يدوي' && row[9].contains('HYPERLINK'),
        );
        expect(expense[9], "'=HYPERLINK(\"x\"),\nوصف بسطر ثانٍ");
        expect(expense[1], "'  =SUM(A1:A2)");
      },
    );

    test('writes UTF-8 BOM and a safe deterministic file name', () {
      final report = _report(storeName: '../../متجر');
      final bytes = DailyReportCsvService.bytes(report);
      expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
      expect(
        utf8.decode(bytes.skip(3).toList()),
        DailyReportCsvService.build(report),
      );
      expect(
        DailyReportCsvService.fileName(report),
        'fatoora_daily_report_2026-12-14.csv',
      );
    });

    test('keeps a deficit as a negative numeric amount, not formula text', () {
      final report = _report(
        yesterdaySales: DailyReportSalesSnapshot.manual(1000),
        expenses: [_manualExpense('manual:1', 'مصروف', 1350)],
      );
      final rows = _parseCsv(DailyReportCsvService.build(report));
      final deficit = rows.singleWhere(
        (row) => row[0] == 'ملخص' && row[5] == 'العجز',
      );
      expect(deficit[11], '-3.50');
      expect(deficit[11], isNot(startsWith("'")));
    });

    test('rejects impossible calendar dates before deriving yesterday', () {
      final report = _report(reportDateIso: '2026-02-30');
      expect(() => DailyReportCsvService.build(report), throwsArgumentError);
    });
  });
}
