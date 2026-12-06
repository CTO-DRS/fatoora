import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/zatca/zatca_phase2_report.dart';

InvoiceDoc _invoice({
  String number = 'FTR-0001',
  String date = '2026-12-01T10:00:00.000',
  String client = 'عميل',
  String currency = 'ر.س',
  double total = 115.0,
  double vat = 15.0,
}) {
  return InvoiceDoc(
    docNumber: number,
    docType: DocType.invoice,
    dateIso: date,
    clientName: client,
    currency: currency,
    paidAmount: total,
    vatRate: 15,
    items: [
      InvoiceItem(
        id: 'i1',
        code: 'D-001',
        type: 'صنف',
        quantity: 1,
        unitPrice: total - vat,
      ),
    ],
    createdAtIso: date,
    updatedAtIso: date,
  );
}

void main() {
  group('ZatcaInvoiceStatus — labels', () {
    test('كل حالة لها label عربي', () {
      for (final s in ZatcaInvoiceStatus.values) {
        expect(s.label, isNotEmpty, reason: 'label فارغ: $s');
      }
    });

    test('كل حالة لها xmlTag', () {
      for (final s in ZatcaInvoiceStatus.values) {
        expect(s.xmlTag, isNotEmpty);
        expect(s.xmlTag, s.xmlTag.toUpperCase());
      }
    });

    test('الحالات المتوقعة', () {
      expect(ZatcaInvoiceStatus.values.length, 5);
      expect(ZatcaInvoiceStatus.values, contains(ZatcaInvoiceStatus.reported));
      expect(ZatcaInvoiceStatus.values, contains(ZatcaInvoiceStatus.cleared));
      expect(ZatcaInvoiceStatus.values, contains(ZatcaInvoiceStatus.cancelled));
    });
  });

  group('ZatcaPhase2ReportEngine — buildRow', () {
    test('يبني صف من مستند', () {
      final doc = _invoice();
      final row = ZatcaPhase2ReportEngine.buildRow(doc);
      expect(row.docNumber, 'FTR-0001');
      expect(row.docType, 'فاتورة');
      expect(row.clientName, 'عميل');
      expect(row.totalWithVat, 115.0);
      expect(row.vatAmount, 15.0);
      expect(row.currency, 'ر.س');
      expect(row.status, ZatcaInvoiceStatus.stampedLocal);
    });

    test('حالة مخصصة', () {
      final doc = _invoice();
      final row = ZatcaPhase2ReportEngine.buildRow(
        doc,
        status: ZatcaInvoiceStatus.reported,
        invoiceHash: 'abc123',
        qr: 'qr-data',
      );
      expect(row.status, ZatcaInvoiceStatus.reported);
      expect(row.invoiceHash, 'abc123');
      expect(row.qr, 'qr-data');
    });
  });

  group('ZatcaPhase2ReportEngine — build', () {
    test('يبني تقرير صحيح', () {
      final rows = [
        ZatcaPhase2ReportEngine.buildRow(
          _invoice(number: 'FTR-0001'),
          status: ZatcaInvoiceStatus.reported,
        ),
        ZatcaPhase2ReportEngine.buildRow(
          _invoice(number: 'FTR-0002'),
          status: ZatcaInvoiceStatus.cleared,
        ),
        ZatcaPhase2ReportEngine.buildRow(
          _invoice(number: 'FTR-0003'),
          status: ZatcaInvoiceStatus.cancelled,
        ),
      ];
      final report = ZatcaPhase2ReportEngine.build(
        sellerName: 'متجري',
        sellerVat: '300000000000003',
        fromDate: '2026-12-01',
        toDate: '2026-12-31',
        rows: rows,
      );
      expect(report.sellerName, 'متجري');
      expect(report.sellerVat, '300000000000003');
      expect(report.rows.length, 3);
      expect(report.reportedCount, 1);
      expect(report.clearedCount, 1);
      expect(report.cancelledCount, 1);
    });

    test('ملخص: totalVatCollected يستثني الملغاة', () {
      final rows = [
        ZatcaPhase2ReportEngine.buildRow(
          _invoice(vat: 15),
          status: ZatcaInvoiceStatus.reported,
        ),
        ZatcaPhase2ReportEngine.buildRow(
          _invoice(vat: 20),
          status: ZatcaInvoiceStatus.cancelled,
        ),
      ];
      final report = ZatcaPhase2ReportEngine.build(
        sellerName: 'x',
        sellerVat: 'v',
        fromDate: '',
        toDate: '',
        rows: rows,
      );
      // فقط الفاتورة المُبلّغ عنها (15) — الملغاة (20) لا تُحسب.
      expect(report.totalVatCollected, 15.0);
    });

    test('ملخص: totalSales يستثني الملغاة', () {
      final rows = [
        ZatcaPhase2ReportEngine.buildRow(
          _invoice(total: 100),
          status: ZatcaInvoiceStatus.reported,
        ),
        ZatcaPhase2ReportEngine.buildRow(
          _invoice(total: 200),
          status: ZatcaInvoiceStatus.cancelled,
        ),
      ];
      final report = ZatcaPhase2ReportEngine.build(
        sellerName: 'x',
        sellerVat: 'v',
        fromDate: '',
        toDate: '',
        rows: rows,
      );
      // totalSales = grandTotal للفاتورة المُبلّغ عنها فقط (الملغاة مستثناة).
      // grandTotal = (total - vat) * 1.15 = (100 - 15) * 1.15 = 97.75.
      expect(report.totalSales, closeTo(97.75, 0.01));
      // والفاتورة الملغاة (total=200) لا تُحسب.
      expect(report.totalSales, lessThan(200));
    });

    test('isEmpty لقائمة فارغة', () {
      final report = ZatcaPhase2ReportEngine.build(
        sellerName: 'x',
        sellerVat: 'v',
        fromDate: '',
        toDate: '',
        rows: const [],
      );
      expect(report.isEmpty, isTrue);
    });
  });

  group('ZatcaPhase2ReportEngine — toXml', () {
    test('XML صالح يحوي البيانات', () {
      final rows = [
        ZatcaPhase2ReportEngine.buildRow(
          _invoice(number: 'FTR-0001'),
          status: ZatcaInvoiceStatus.reported,
          invoiceHash: 'hash1',
        ),
      ];
      final report = ZatcaPhase2ReportEngine.build(
        sellerName: 'متجري',
        sellerVat: '300000000000003',
        fromDate: '2026-12-01',
        toDate: '2026-12-31',
        rows: rows,
      );
      final xml = ZatcaPhase2ReportEngine.toXml(report);
      expect(xml, contains('<?xml'));
      expect(xml, contains('<ZatcaPhase2Report>'));
      expect(xml, contains('متجري'));
      expect(xml, contains('300000000000003'));
      expect(xml, contains('FTR-0001'));
      expect(xml, contains('REPORTED'));
      expect(xml, contains('hash1'));
      expect(xml, contains('</ZatcaPhase2Report>'));
    });

    test('XML يهرب المحارف الخاصة', () {
      final rows = [
        ZatcaPhase2ReportEngine.buildRow(
          _invoice(client: 'عميل <خاصة> & "اقتباس"'),
        ),
      ];
      final report = ZatcaPhase2ReportEngine.build(
        sellerName: 'متجر & شركاه',
        sellerVat: 'v',
        fromDate: '',
        toDate: '',
        rows: rows,
      );
      final xml = ZatcaPhase2ReportEngine.toXml(report);
      expect(xml, contains('متجر &amp; شركاه'));
      expect(xml, contains('&lt;خاصة&gt;'));
      expect(xml, contains('&amp;'));
    });

    test('XML لقائمة فارغة', () {
      final report = ZatcaPhase2ReportEngine.build(
        sellerName: 'x',
        sellerVat: 'v',
        fromDate: '',
        toDate: '',
        rows: const [],
      );
      final xml = ZatcaPhase2ReportEngine.toXml(report);
      expect(xml, contains('<TotalInvoices>0</TotalInvoices>'));
      expect(xml, contains('<Invoices>'));
      expect(xml, contains('</Invoices>'));
    });
  });

  group('ZatcaPhase2ReportEngine — toCsv', () {
    test('CSV يحوي الترويسة والبيانات', () {
      final rows = [
        ZatcaPhase2ReportEngine.buildRow(
          _invoice(number: 'FTR-0001'),
          status: ZatcaInvoiceStatus.reported,
        ),
      ];
      final report = ZatcaPhase2ReportEngine.build(
        sellerName: 'x',
        sellerVat: 'v',
        fromDate: '',
        toDate: '',
        rows: rows,
      );
      final csv = ZatcaPhase2ReportEngine.toCsv(report);
      expect(csv, contains('رقم المستند'));
      expect(csv, contains('FTR-0001'));
      expect(csv, contains('مُبلّغ عنها'));
    });

    test('CSV يهرب الفواصل والاقتباسات', () {
      final rows = [
        ZatcaPhase2ReportEngine.buildRow(_invoice(client: 'عميل, بخاطمة')),
      ];
      final report = ZatcaPhase2ReportEngine.build(
        sellerName: 'x',
        sellerVat: 'v',
        fromDate: '',
        toDate: '',
        rows: rows,
      );
      final csv = ZatcaPhase2ReportEngine.toCsv(report);
      expect(csv, contains('"عميل, بخاطمة"'));
    });
  });

  group('ZatcaPhase2ReportEngine — toTextReport', () {
    test('تقرير نصي يحوي الملخص', () {
      final rows = [
        ZatcaPhase2ReportEngine.buildRow(
          _invoice(number: 'FTR-0001'),
          status: ZatcaInvoiceStatus.reported,
        ),
        ZatcaPhase2ReportEngine.buildRow(
          _invoice(number: 'FTR-0002'),
          status: ZatcaInvoiceStatus.cleared,
        ),
      ];
      final report = ZatcaPhase2ReportEngine.build(
        sellerName: 'متجري',
        sellerVat: '300000000000003',
        fromDate: '2026-12-01',
        toDate: '2026-12-31',
        rows: rows,
      );
      final text = ZatcaPhase2ReportEngine.toTextReport(report);
      expect(text, contains('تقرير ZATCA مرحلة 2'));
      expect(text, contains('متجري'));
      expect(text, contains('300000000000003'));
      expect(text, contains('مُبلّغ عنها: 1'));
      expect(text, contains('مُخلّصة: 1'));
      expect(text, contains('FTR-0001'));
      expect(text, contains('FTR-0002'));
    });

    test('تقرير نصي لقائمة فارغة', () {
      final report = ZatcaPhase2ReportEngine.build(
        sellerName: 'x',
        sellerVat: 'v',
        fromDate: '',
        toDate: '',
        rows: const [],
      );
      final text = ZatcaPhase2ReportEngine.toTextReport(report);
      expect(text, contains('إجمالي الفواتير: 0'));
      expect(text, isNot(contains('تفاصيل الفواتير')));
    });
  });

  group('ZatcaPhase2Report — حتمية', () {
    test('نفس المدخلات = نفس النتائج', () {
      final rows1 = [
        ZatcaPhase2ReportEngine.buildRow(
          _invoice(),
          status: ZatcaInvoiceStatus.reported,
        ),
      ];
      final rows2 = [
        ZatcaPhase2ReportEngine.buildRow(
          _invoice(),
          status: ZatcaInvoiceStatus.reported,
        ),
      ];
      final r1 = ZatcaPhase2ReportEngine.build(
        sellerName: 'x',
        sellerVat: 'v',
        fromDate: '',
        toDate: '',
        rows: rows1,
        generatedAt: '2026-12-03T10:00:00.000',
      );
      final r2 = ZatcaPhase2ReportEngine.build(
        sellerName: 'x',
        sellerVat: 'v',
        fromDate: '',
        toDate: '',
        rows: rows2,
        generatedAt: '2026-12-03T10:00:00.000',
      );
      expect(r1.reportedCount, r2.reportedCount);
      expect(r1.totalVatCollected, r2.totalVatCollected);
      expect(
        ZatcaPhase2ReportEngine.toXml(r1),
        ZatcaPhase2ReportEngine.toXml(r2),
      );
    });
  });
}
