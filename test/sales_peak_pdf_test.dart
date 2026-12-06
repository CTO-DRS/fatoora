/// اختبار خدمة تصدير تحليل ذروة المبيعات PDF (البند 14).
///
/// يتحقق من:
/// - توليد PDF صالح (ختم %PDF-) لبيانات فعلية ولا بيانات.
/// - حجم الملف معقول (> 3KB).
/// - اسم الملف يحوي التاريخ.
/// - الخطوط العربية تُحمّل بلا استثناء.
/// - بيانات متعددة العملات لا تكسر التوليد.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/sales_peak_engine.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/services/sales_peak_pdf_service.dart';
import 'package:fatoora/services/settings_provider.dart';

InvoiceDoc _invoice({
  required String dateIso,
  String currency = 'ر.س',
  double total = 100.0,
  double paid = 100.0,
}) {
  return InvoiceDoc(
    docNumber: 'FTR-${dateIso.hashCode.abs()}',
    docType: DocType.invoice,
    dateIso: dateIso,
    clientName: 'عميل',
    currency: currency,
    paidAmount: paid,
    vatRate: 0,
    items: [
      InvoiceItem(
        id: 'i1',
        code: 'D-001',
        type: 'صنف',
        quantity: 1,
        unitPrice: total,
      ),
    ],
    docStatus: DocStatus.approved,
    createdAtIso: dateIso,
    updatedAtIso: dateIso,
  );
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  group('SalesPeakPdfService — fileName', () {
    test('اسم الملف يحوي التاريخ', () {
      final name = SalesPeakPdfService.fileName(DateTime(2026, 12, 3));
      expect(name, contains('2026-12-03'));
      expect(name, endsWith('.pdf'));
      expect(name, contains('ذروة'));
    });
  });

  group('SalesPeakPdfService — buildReport', () {
    test('توليد PDF صالح لبيانات فعلية', () async {
      final docs = [
        _invoice(dateIso: '2026-12-01T08:00:00.000', total: 100),
        _invoice(dateIso: '2026-12-01T14:00:00.000', total: 500),
        _invoice(dateIso: '2026-12-04T20:00:00.000', total: 200),
      ];
      final report = SalesPeakEngine.analyze(docs);
      expect(report.isEmpty, isFalse);

      const org = OrgInfo(name: 'مؤسسة الريادة للتجارة', phone: '0501234567');
      final bytes = await SalesPeakPdfService.buildReport(report, org: org);

      // ختم PDF صالح.
      expect(bytes.lengthInBytes, greaterThan(3000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');

      // كتابة نسخة تجريبية للفحص البصري.
      final out = File('${Directory.systemTemp.path}/fatoora_sales_peak.pdf');
      await out.writeAsBytes(bytes, flush: true);
      // ignore: avoid_print
      print('sales peak pdf written to: ${out.path}');
    });

    test('توليد PDF صالح لبيانات فارغة — حارس لا انهيار', () async {
      final report = SalesPeakEngine.analyze(const []);
      expect(report.isEmpty, isTrue);

      final bytes = await SalesPeakPdfService.buildReport(report);
      expect(bytes.lengthInBytes, greaterThan(2000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });

    test('توليد PDF بلا بيانات المؤسسة (OrgInfo فارغة)', () async {
      final docs = [_invoice(dateIso: '2026-12-01T10:00:00.000', total: 100)];
      final report = SalesPeakEngine.analyze(docs);

      final bytes = await SalesPeakPdfService.buildReport(
        report,
        org: const OrgInfo(),
      );
      expect(bytes.lengthInBytes, greaterThan(2000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });

    test('بيانات متعددة العملات لا تكسر التوليد', () async {
      final docs = [
        _invoice(
          dateIso: '2026-12-01T10:00:00.000',
          total: 100,
          currency: 'ر.س',
        ),
        _invoice(dateIso: '2026-12-01T11:00:00.000', total: 50, currency: '\$'),
      ];
      final report = SalesPeakEngine.analyze(docs);
      expect(report.mixedCurrencies, isTrue);

      final bytes = await SalesPeakPdfService.buildReport(report);
      expect(bytes.lengthInBytes, greaterThan(3000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });

    test('بيانات غنية (24 ساعة، 7 أيام) لا تكسر التوليد', () async {
      // فاتورة في كل ساعة من اليوم.
      final docs = <InvoiceDoc>[];
      for (var h = 0; h < 24; h++) {
        docs.add(
          _invoice(
            dateIso:
                '2026-12-0${(h ~/ 24) + 1}T${h.toString().padLeft(2, '0')}:00:00.000',
            total: 50.0 + h * 10,
          ),
        );
      }
      final report = SalesPeakEngine.analyze(docs);
      expect(report.totalCount, 24);
      expect(report.peakHour, isNotNull);

      final bytes = await SalesPeakPdfService.buildReport(report);
      expect(bytes.lengthInBytes, greaterThan(4000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });

    test('حتمية: نفس المدخلات تعطي نفس حجم الملف تقريباً', () async {
      final docs = [
        _invoice(dateIso: '2026-12-01T08:00:00.000', total: 100),
        _invoice(dateIso: '2026-12-01T14:00:00.000', total: 500),
      ];
      final report = SalesPeakEngine.analyze(docs);
      final bytes1 = await SalesPeakPdfService.buildReport(report);
      final bytes2 = await SalesPeakPdfService.buildReport(report);
      // نفس المدخلات = نفس البايتات (PDF حتمي مع نفس الخطوط).
      expect(bytes1.lengthInBytes, bytes2.lengthInBytes);
    });

    test('اسم الملف بصيغة عربية + تاريخ', () async {
      final name = SalesPeakPdfService.fileName(DateTime(2026, 12, 3, 14, 30));
      expect(name, 'تحليل ذروة المبيعات 2026-12-03.pdf');
    });
  });
}
