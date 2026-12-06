/// محرك تقارير ZATCA مرحلة 2 (البند 14 — تقارير ضريبية إضافية).
///
/// يبني تقارير XML متوافقة مع متطلبات هيئة الزكاة والضريبة والجمارك
/// للمرحلة الثانية (Reporting/Clearance). يعمل فوق `ZatcaInvoiceBuilder`
/// الموجود — يحول المستندات المختومة إلى صيغة تقرير قابلة للإبلاغ.
///
/// المرحلة الثانية تتطلب:
/// - **تقرير الفواتير المختومة**: قائمة بكل فاتورة مختومة مع بصمتها
///   وحالتها (reported/cleared).
/// - **تقرير الفواتير الملغاة**: الفواتير التي أُلغيت بعد الإبلاغ.
/// - **ملخص ضريبي**: إجمالي الضريبة المجموعة لكل فترة.
/// - **صيغة CSV**: لتصدير البيانات للمحاسب أو النظام المحاسبي.
///
/// نقي بلا Flutter — قابل للاختبار بمعزل عن الواجهة.
library;

import '../models/invoice.dart';

/// حالة فاتورة في نظام ZATCA.
enum ZatcaInvoiceStatus {
  /// مُبلّغ عنها بنجاح (Reporting).
  reported,

  /// مُخلّصة بنجاح (Clearance — للفواتير B2C).
  cleared,

  /// ملغاة بعد الإبلاغ.
  cancelled,

  /// مختومة محلياً لكن لم يُبلّغ عنها بعد.
  stampedLocal,

  /// فشل الإبلاغ.
  failed,
}

extension ZatcaInvoiceStatusX on ZatcaInvoiceStatus {
  String get label => switch (this) {
    ZatcaInvoiceStatus.reported => 'مُبلّغ عنها',
    ZatcaInvoiceStatus.cleared => 'مُخلّصة',
    ZatcaInvoiceStatus.cancelled => 'ملغاة',
    ZatcaInvoiceStatus.stampedLocal => 'مختومة محلياً',
    ZatcaInvoiceStatus.failed => 'فشل الإبلاغ',
  };

  String get xmlTag => switch (this) {
    ZatcaInvoiceStatus.reported => 'REPORTED',
    ZatcaInvoiceStatus.cleared => 'CLEARED',
    ZatcaInvoiceStatus.cancelled => 'CANCELLED',
    ZatcaInvoiceStatus.stampedLocal => 'STAMPED_LOCAL',
    ZatcaInvoiceStatus.failed => 'FAILED',
  };
}

/// صف فاتورة في تقرير ZATCA.
class ZatcaReportRow {
  const ZatcaReportRow({
    required this.docNumber,
    required this.docType,
    required this.dateIso,
    required this.clientName,
    required this.clientVat,
    required this.totalWithVat,
    required this.vatAmount,
    required this.currency,
    required this.status,
    required this.invoiceHash,
    required this.qr,
  });

  final String docNumber;
  final String docType;
  final String dateIso;
  final String clientName;
  final String clientVat;
  final double totalWithVat;
  final double vatAmount;
  final String currency;
  final ZatcaInvoiceStatus status;
  final String invoiceHash;
  final String qr;
}

/// تقرير ZATCA مرحلة 2 كامل.
class ZatcaPhase2Report {
  const ZatcaPhase2Report({
    required this.sellerName,
    required this.sellerVat,
    required this.fromDate,
    required this.toDate,
    required this.rows,
    required this.generatedAt,
  });

  final String sellerName;
  final String sellerVat;
  final String fromDate;
  final String toDate;
  final List<ZatcaReportRow> rows;
  final String generatedAt;

  /// عدد الفواتير المُبلّغ عنها.
  int get reportedCount =>
      rows.where((r) => r.status == ZatcaInvoiceStatus.reported).length;

  /// عدد الفواتير المُخلّصة.
  int get clearedCount =>
      rows.where((r) => r.status == ZatcaInvoiceStatus.cleared).length;

  /// عدد الفواتير الملغاة.
  int get cancelledCount =>
      rows.where((r) => r.status == ZatcaInvoiceStatus.cancelled).length;

  /// إجمالي الضريبة المجموعة (للفواتير غير الملغاة).
  double get totalVatCollected => rows
      .where((r) => r.status != ZatcaInvoiceStatus.cancelled)
      .fold(0.0, (s, r) => s + r.vatAmount);

  /// إجمالي المبيعات شاملة الضريبة (للفواتير غير الملغاة).
  double get totalSales => rows
      .where((r) => r.status != ZatcaInvoiceStatus.cancelled)
      .fold(0.0, (s, r) => s + r.totalWithVat);

  bool get isEmpty => rows.isEmpty;
}

/// محرك تقارير ZATCA مرحلة 2 (نقي، قابل للاختبار).
class ZatcaPhase2ReportEngine {
  ZatcaPhase2ReportEngine._();

  /// يبني صف تقرير من مستند.
  ///
  /// [doc] المستند المختوم. [status] حالته في نظام ZATCA.
  /// [invoiceHash] بصمة XML (Base64). [qr] رمز QR (Base64).
  static ZatcaReportRow buildRow(
    InvoiceDoc doc, {
    ZatcaInvoiceStatus status = ZatcaInvoiceStatus.stampedLocal,
    String invoiceHash = '',
    String qr = '',
  }) {
    return ZatcaReportRow(
      docNumber: doc.docNumber,
      docType: doc.docType.label,
      dateIso: doc.dateIso,
      clientName: doc.clientName,
      clientVat: '', // يُستخرج من بيانات العميل إن وُجدت.
      totalWithVat: doc.grandTotal,
      vatAmount: doc.vatAmount,
      currency: doc.currency,
      status: status,
      invoiceHash: invoiceHash,
      qr: qr,
    );
  }

  /// يبني تقرير ZATCA مرحلة 2 من قائمة صفوف.
  static ZatcaPhase2Report build({
    required String sellerName,
    required String sellerVat,
    required String fromDate,
    required String toDate,
    required List<ZatcaReportRow> rows,
    String? generatedAt,
  }) {
    return ZatcaPhase2Report(
      sellerName: sellerName,
      sellerVat: sellerVat,
      fromDate: fromDate,
      toDate: toDate,
      rows: rows,
      generatedAt: generatedAt ?? DateTime.now().toIso8601String(),
    );
  }

  /// يحول التقرير لـ XML متوافق مع متطلبات ZATCA.
  static String toXml(ZatcaPhase2Report report) {
    final b = StringBuffer();
    b.writeln('<?xml version="1.0" encoding="UTF-8"?>');
    b.writeln('<ZatcaPhase2Report>');
    b.writeln('  <Seller>');
    b.writeln('    <Name>${_escape(report.sellerName)}</Name>');
    b.writeln('    <VATNumber>${_escape(report.sellerVat)}</VATNumber>');
    b.writeln('  </Seller>');
    b.writeln('  <Period>');
    b.writeln('    <From>${_escape(report.fromDate)}</From>');
    b.writeln('    <To>${_escape(report.toDate)}</To>');
    b.writeln('  </Period>');
    b.writeln('  <GeneratedAt>${_escape(report.generatedAt)}</GeneratedAt>');
    b.writeln('  <Summary>');
    b.writeln('    <TotalInvoices>${report.rows.length}</TotalInvoices>');
    b.writeln('    <ReportedCount>${report.reportedCount}</ReportedCount>');
    b.writeln('    <ClearedCount>${report.clearedCount}</ClearedCount>');
    b.writeln('    <CancelledCount>${report.cancelledCount}</CancelledCount>');
    b.writeln(
      '    <TotalVatCollected>${report.totalVatCollected.toStringAsFixed(2)}</TotalVatCollected>',
    );
    b.writeln(
      '    <TotalSales>${report.totalSales.toStringAsFixed(2)}</TotalSales>',
    );
    b.writeln('  </Summary>');
    b.writeln('  <Invoices>');
    for (final row in report.rows) {
      b.writeln('    <Invoice>');
      b.writeln('      <DocNumber>${_escape(row.docNumber)}</DocNumber>');
      b.writeln('      <DocType>${_escape(row.docType)}</DocType>');
      b.writeln('      <Date>${_escape(row.dateIso)}</Date>');
      b.writeln('      <ClientName>${_escape(row.clientName)}</ClientName>');
      b.writeln('      <ClientVAT>${_escape(row.clientVat)}</ClientVAT>');
      b.writeln(
        '      <TotalWithVat>${row.totalWithVat.toStringAsFixed(2)}</TotalWithVat>',
      );
      b.writeln(
        '      <VatAmount>${row.vatAmount.toStringAsFixed(2)}</VatAmount>',
      );
      b.writeln('      <Currency>${_escape(row.currency)}</Currency>');
      b.writeln('      <Status>${row.status.xmlTag}</Status>');
      b.writeln('      <InvoiceHash>${_escape(row.invoiceHash)}</InvoiceHash>');
      b.writeln('      <QR>${_escape(row.qr)}</QR>');
      b.writeln('    </Invoice>');
    }
    b.writeln('  </Invoices>');
    b.writeln('</ZatcaPhase2Report>');
    return b.toString();
  }

  /// يحول التقرير لـ CSV لتصدير للمحاسب.
  static String toCsv(ZatcaPhase2Report report) {
    final b = StringBuffer();
    b.writeln(
      'رقم المستند,النوع,التاريخ,العميل,الرقم الضريبي,الإجمالي شامل الضريبة,الضريبة,العملة,الحالة,البصمة',
    );
    for (final row in report.rows) {
      b.writeln(
        [
          _csvField(row.docNumber),
          _csvField(row.docType),
          _csvField(row.dateIso),
          _csvField(row.clientName),
          _csvField(row.clientVat),
          row.totalWithVat.toStringAsFixed(2),
          row.vatAmount.toStringAsFixed(2),
          _csvField(row.currency),
          _csvField(row.status.label),
          _csvField(row.invoiceHash),
        ].join(','),
      );
    }
    return b.toString();
  }

  /// يبني تقرير نصي عربي للعرض.
  static String toTextReport(ZatcaPhase2Report report) {
    final b = StringBuffer();
    b.writeln('تقرير ZATCA مرحلة 2');
    b.writeln('=' * 40);
    b.writeln('البائع: ${report.sellerName}');
    b.writeln('الرقم الضريبي: ${report.sellerVat}');
    b.writeln('الفترة: ${report.fromDate} — ${report.toDate}');
    b.writeln('تاريخ التوليد: ${report.generatedAt}');
    b.writeln();
    b.writeln('الملخص:');
    b.writeln('  إجمالي الفواتير: ${report.rows.length}');
    b.writeln('  مُبلّغ عنها: ${report.reportedCount}');
    b.writeln('  مُخلّصة: ${report.clearedCount}');
    b.writeln('  ملغاة: ${report.cancelledCount}');
    b.writeln(
      '  إجمالي الضريبة: ${report.totalVatCollected.toStringAsFixed(2)}',
    );
    b.writeln('  إجمالي المبيعات: ${report.totalSales.toStringAsFixed(2)}');
    b.writeln();
    if (report.rows.isNotEmpty) {
      b.writeln('تفاصيل الفواتير:');
      for (var i = 0; i < report.rows.length; i++) {
        final row = report.rows[i];
        b.writeln(
          '  ${i + 1}. ${row.docNumber} (${row.status.label}) — '
          '${row.clientName} — ${row.totalWithVat.toStringAsFixed(2)} ${row.currency}',
        );
      }
    }
    return b.toString();
  }

  static String _escape(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  static String _csvField(String s) {
    if (s.contains(',') || s.contains('"') || s.contains('\n')) {
      return '"${s.replaceAll('"', '""')}"';
    }
    return s;
  }
}
