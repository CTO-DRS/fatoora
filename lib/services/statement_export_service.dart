import 'dart:convert';
import 'dart:typed_data';

import '../intelligence/aging_engine.dart';
import '../utils/formatters.dart';
import 'file_service.dart';
import 'settings_provider.dart';

/// تصدير كشف حساب عميل بصيغة CSV (Excel) ومشاركته نصياً.
///
/// يعتمد على [CustomerStatement] المُبنى من [StatementBuilder]، ويخرّج
/// جداول الحركات (التاريخ/البيان/مدين/دائن/الرصيد) مع سطور الملخص،
/// بترميز UTF-8 + BOM لعرض العربية في Excel، وبحماية [CsvGuard] من
/// حقن الصيغ.
class StatementExportService {
  StatementExportService._();

  /// ترويسة جدول حركات كشف الحساب.
  static const List<String> csvHeaders = [
    'التاريخ',
    'البيان',
    'مدين',
    'دائن',
    'الرصيد',
  ];

  /// بناء محتوى CSV كامل لكشف الحساب (دالة نقية قابلة للاختبار).
  ///
  /// يبدأ بسطر الترويسة، ثم سطر لكل حركة، ثم سطر فارغ فسطور الملخص
  /// (إجمالي الفواتير، إجمالي الدفعات، الرصيد الختامي). الأرقام خام
  /// بدون فواصل آلاف حتى يقرأها Excel كأرقام قابلة للجمع.
  static String buildStatementCsv(CustomerStatement st, {OrgInfo? org}) {
    final sb = StringBuffer();
    // سطر التعريف: اسم المؤسسة (إن وُجد) ثم اسم العميل والعملة.
    if (org != null && org.name.trim().isNotEmpty) {
      sb.writeln(CsvGuard.row(['المؤسسة', org.name.trim()]));
    }
    sb.writeln(CsvGuard.row(['العميل', st.customerName]));
    if (st.currency.isNotEmpty) {
      sb.writeln(CsvGuard.row(['العملة', st.currency]));
    }
    sb.writeln(
      CsvGuard.row([
        'تاريخ الإصدار',
        fmtDate(st.generatedAt.toIso8601String()),
      ]),
    );
    sb.writeln();
    sb.writeln(csvHeaders.map(_headerCell).join(','));
    for (final line in st.lines) {
      final label = _lineLabel(line);
      sb.writeln(
        CsvGuard.row([
          fmtDate(line.doc.dateIso),
          label,
          line.isDebit ? plainNum(line.amount) : '',
          line.isDebit ? '' : plainNum(line.amount),
          plainNum(line.balanceAfter),
        ]),
      );
    }
    sb.writeln();
    sb.writeln(CsvGuard.row(['إجمالي الفواتير', plainNum(st.totalBilled)]));
    sb.writeln(CsvGuard.row(['إجمالي الدفعات', plainNum(st.totalPaid)]));
    sb.writeln(CsvGuard.row(['الرصيد الختامي', plainNum(st.closingBalance)]));
    return sb.toString();
  }

  /// تصدير كشف الحساب إلى ملف CSV (UTF-8 + BOM) وإرجاع مساره.
  static Future<String> exportStatementCsv(
    CustomerStatement st, {
    OrgInfo? org,
  }) async {
    final content = buildStatementCsv(st, org: org);
    final bytes = Uint8List.fromList(utf8.encode('\uFEFF$content'));
    final name =
        'كشف حساب ${_sanitizeFileName(st.customerName)} ${_stamp()}.csv';
    return FileService.saveBytes(bytes, name, folder: 'Fatoora_CSV');
  }

  static String _stamp() {
    final d = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}';
  }

  /// تنظيف اسم الملف: استبدال المحارف غير الصالحة بأسماء الملفات
  /// (Windows/Android/iOS) بشرطة سفلية، وقص ما يتجاوز 60 محرفاً.
  static String _sanitizeFileName(String name) {
    final cleaned = name.replaceAll(RegExp(r'[\\/:*?"<>|\n\r\t]'), '_').trim();
    return cleaned.isEmpty
        ? 'عميل'
        : (cleaned.length > 60 ? cleaned.substring(0, 60) : cleaned);
  }

  static String _headerCell(String v) {
    final safe = CsvGuard.sanitize(v);
    return safe.contains(',') || safe.contains('"') ? '"$safe"' : safe;
  }

  /// وصف حركة كشف الحساب: فاتورة برقمها، أو دفعة بتاريخها.
  static String _lineLabel(StatementLine line) {
    if (line.isDebit) {
      return 'فاتورة ${line.doc.docNumber}';
    }
    final pay = line.payment;
    if (pay != null) {
      return 'دفعة ${fmtDate(pay.dateIso)}';
    }
    return 'دفعة';
  }
}
