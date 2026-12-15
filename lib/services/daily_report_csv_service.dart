/// تصدير لقطة التقرير اليومي إلى CSV آمن ومتوافق مع Excel.
///
/// يضمّن الملخص والتفاصيل ومصدر كل بند كما حُفظت في السند، ولا يقرأ
/// قاعدة البيانات أو يغيّر أي سجل عمل. تُحمى الخلايا النصية من حقن الصيغ
/// وتُكتب المبالغ المحسوبة كأرقام قابلة للفرز والجمع.
library;

import 'dart:convert';

import '../reports/daily_report.dart';
import 'file_service.dart';

class DailyReportCsvService {
  DailyReportCsvService._();

  static const List<String> headers = [
    'نوع السطر',
    'المتجر',
    'تاريخ التقرير',
    'منطقة التقرير',
    'فرق UTC بالدقائق',
    'الفترة',
    'تاريخ المصدر',
    'نوع المصدر',
    'المرجع',
    'الوصف',
    'مبلغ المصدر',
    'مبلغ السند',
    'العملة',
    'ملاحظة',
  ];

  /// بناء CSV حتمي؛ كل المبالغ بوحدة العملة الرئيسية بلا فواصل آلاف.
  static String build(DailyReport report) {
    report.validate();
    final lines = <String>[_row(headers)];

    _addRow(
      lines,
      report,
      rowType: 'ملخص',
      period: 'إجمالي المبيعات',
      sourceType: 'محسوب من لقطة السند',
      reportAmountMinor: report.salesTotalMinor,
    );
    _addRow(
      lines,
      report,
      rowType: 'ملخص',
      period: 'إجمالي المصروفات',
      sourceType: 'محسوب من لقطة السند',
      reportAmountMinor: report.expensesTotalMinor,
    );
    _addRow(
      lines,
      report,
      rowType: 'ملخص',
      period: report.isDeficit ? 'العجز' : 'المتبقي',
      sourceType: 'محسوب من لقطة السند',
      reportAmountMinor: report.remainingMinor,
    );

    final reportDate = _parseDate(report.reportDateIso);
    final yesterday = _dateIso(reportDate.subtract(const Duration(days: 1)));
    _addSalesRows(
      lines,
      report,
      report.yesterdaySales,
      period: 'مبيعات الأمس',
      periodDate: yesterday,
    );
    _addSalesRows(
      lines,
      report,
      report.todaySales,
      period: 'مبيعات اليوم',
      periodDate: report.reportDateIso,
    );

    for (final expense in report.expenses) {
      final isImported = expense.kind == 'expense';
      final note = expense.isEdited
          ? 'تعديل في السند فقط${expense.sourceDescription.isEmpty ? '' : '؛ الوصف الأصلي: ${expense.sourceDescription}'}'
          : isImported
          ? 'من سجل المصروفات؛ لا يغيّر الأصل'
          : 'إدخال يدوي؛ للسند فقط';
      _addRow(
        lines,
        report,
        rowType: 'تفصيل',
        period: 'مصروفات يوم التقرير',
        sourceDate: isImported ? expense.dateIso : '',
        sourceType: isImported ? 'مصروف مسجل' : 'إدخال يدوي',
        reference: expense.reference,
        description: expense.description,
        sourceAmountMinor: isImported ? expense.sourceAmountMinor : null,
        reportAmountMinor: expense.amountMinor,
        note: note,
      );
    }

    return '${lines.join('\r\n')}\r\n';
  }

  /// UTF-8 مع BOM كي تظهر العربية مباشرة في Excel.
  static List<int> bytes(DailyReport report) => [
    0xEF,
    0xBB,
    0xBF,
    ...utf8.encode(build(report)),
  ];

  /// لا يدخل اسم متجر أو قيمة مستخدم في المسار.
  static String fileName(DailyReport report) {
    report.validate();
    return 'fatoora_daily_report_${report.reportDateIso}.csv';
  }

  static void _addSalesRows(
    List<String> lines,
    DailyReport report,
    DailyReportSalesSnapshot snapshot, {
    required String period,
    required String periodDate,
  }) {
    if (snapshot.isManual) {
      _addRow(
        lines,
        report,
        rowType: 'تفصيل',
        period: period,
        sourceDate: periodDate,
        sourceType: 'إدخال يدوي',
        description: 'مبلغ مبيعات مُدخل في السند',
        reportAmountMinor: snapshot.amountMinor,
        note: 'للسند فقط؛ لا ينشئ فاتورة أو قيداً',
      );
      return;
    }
    for (final source in snapshot.sources) {
      final note = source.isEdited
          ? 'تعديل في السند فقط${source.sourceDescription.isEmpty ? '' : '؛ الوصف الأصلي: ${source.sourceDescription}'}'
          : 'مستورد من سجل المبيعات؛ لا يغيّر الأصل';
      _addRow(
        lines,
        report,
        rowType: 'تفصيل',
        period: period,
        sourceDate: source.dateIso,
        sourceType: 'فاتورة',
        reference: source.reference,
        description: source.description,
        sourceAmountMinor: source.sourceAmountMinor,
        reportAmountMinor: source.amountMinor,
        note: note,
      );
    }
  }

  static void _addRow(
    List<String> lines,
    DailyReport report, {
    required String rowType,
    required String period,
    String sourceDate = '',
    String sourceType = '',
    String reference = '',
    String description = '',
    int? sourceAmountMinor,
    int? reportAmountMinor,
    String note = '',
  }) {
    lines.add(
      _row(
        [
          rowType,
          report.storeName,
          report.reportDateIso,
          report.timeZoneId,
          report.timezoneOffsetMinutes,
          period,
          sourceDate,
          sourceType,
          reference,
          description,
          sourceAmountMinor == null
              ? ''
              : _amount(sourceAmountMinor, report.currencyDecimals),
          reportAmountMinor == null
              ? ''
              : _amount(reportAmountMinor, report.currencyDecimals),
          report.currency,
          note,
        ],
        numericColumns: const {4, 10, 11},
      ),
    );
  }

  static String _row(
    List<Object?> cells, {
    Set<int> numericColumns = const {},
  }) {
    return [
      for (var index = 0; index < cells.length; index++)
        _cell(cells[index], numeric: numericColumns.contains(index)),
    ].join(',');
  }

  static String _cell(Object? value, {required bool numeric}) {
    final raw = value?.toString() ?? '';
    if (numeric) {
      if (raw.isEmpty) return '';
      if (!RegExp(r'^-?\d+(?:\.\d+)?$').hasMatch(raw)) {
        throw ArgumentError('قيمة رقمية غير صالحة في CSV');
      }
      // هذه الخلايا مشتقة من أعداد داخل لقطة التقرير، وليست نصاً
      // من المستخدم؛ تمرّ أرقام العجز السالبة كأرقام لا كصيغ.
      return raw;
    }
    var safe = CsvGuard.sanitize(raw);
    final formulaAfterWhitespace = RegExp(
      r'^[\s\u200B-\u200D\u2060\uFEFF]*[=+\-@]',
    ).hasMatch(raw);
    if (formulaAfterWhitespace && !safe.startsWith("'")) {
      safe = "'$safe";
    }
    if (safe.contains(',') ||
        safe.contains('"') ||
        safe.contains('\n') ||
        safe.contains('\r')) {
      return '"$safe"';
    }
    return safe;
  }

  static String _amount(int minor, int decimals) =>
      formatMinorAmount(minor, decimals).replaceAll(',', '');

  static DateTime _parseDate(String value) {
    final parts = value.split('-').map(int.parse).toList(growable: false);
    return DateTime.utc(parts[0], parts[1], parts[2]);
  }

  static String _dateIso(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}
