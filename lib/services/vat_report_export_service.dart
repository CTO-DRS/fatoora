/// تصدير تقرير ضريبة القيمة المضافة بصيغة CSV للمحاسب (نقي Dart).
library;

import 'dart:convert';
import 'dart:typed_data';

import '../intelligence/period_engine.dart';
import '../intelligence/vat_report_engine.dart';
import '../utils/formatters.dart';
import 'file_service.dart';

/// يبني محتوى CSV لتقرير ضريبة القيمة المضافة (دالة نقية قابلة للاختبار).
String buildVatReportCsv(VatReport report) {
  final sb = StringBuffer();
  sb.writeln(CsvGuard.row(['تقرير ضريبة القيمة المضافة']));
  sb.writeln(CsvGuard.row(['الفترة', report.range.label]));
  sb.writeln(
    CsvGuard.row([
      'تاريخ الإصدار',
      fmtDate(report.generatedAt.toIso8601String()),
    ]),
  );
  sb.writeln();
  sb.writeln(
    [
      'العملة',
      'صافي المبيعات',
      'ضريبة المخرجات',
      'صافي المشتريات',
      'ضريبة المدخلات',
      'الصافي المستحق',
    ].map(_header).join(','),
  );
  for (final r in report.rows) {
    sb.writeln(
      CsvGuard.row([
        r.currency,
        plainNum(r.salesNet),
        plainNum(r.outputVat),
        plainNum(r.purchasesNet),
        plainNum(r.inputVat),
        plainNum(r.payable),
      ]),
    );
  }
  sb.writeln();
  sb.writeln(
    CsvGuard.row(['الإجمالي ضريبة المخرجات', plainNum(report.totalOutputVat)]),
  );
  sb.writeln(
    CsvGuard.row(['الإجمالي ضريبة المدخلات', plainNum(report.totalInputVat)]),
  );
  sb.writeln(CsvGuard.row(['الصافي المستحق', plainNum(report.totalPayable)]));
  return sb.toString();
}

/// يحفظ تقرير الضريبة كملف CSV (UTF-8 + BOM) ويعيد مساره.
Future<String> exportVatReportCsv(VatReport report) async {
  final content = buildVatReportCsv(report);
  final bytes = Uint8List.fromList(utf8.encode('\uFEFF$content'));
  final d = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  final name = 'ضريبة_${d.year}-${two(d.month)}-${two(d.day)}.csv';
  return FileService.saveBytes(bytes, name, folder: 'Fatoora_CSV');
}

String _header(String v) {
  final safe = CsvGuard.sanitize(v);
  return safe.contains(',') || safe.contains('"') ? '"$safe"' : safe;
}
