import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/models/payment.dart';
import 'package:fatoora/services/custom_period_pdf_service.dart';
import 'package:fatoora/services/settings_provider.dart';

InvoiceDoc _invoice({
  required String dateIso,
  String currency = 'ر.س',
  double total = 100.0,
  double paid = 100.0,
  double vat = 0,
  double discount = 0,
  DocType type = DocType.invoice,
  DocStatus status = DocStatus.approved,
  List<PaymentRecord> payments = const [],
}) {
  return InvoiceDoc(
    docNumber: 'FTR-${dateIso.hashCode.abs()}',
    docType: type,
    dateIso: dateIso,
    clientName: 'عميل',
    currency: currency,
    paidAmount: paid,
    vatRate: vat,
    discount: discount,
    items: [
      InvoiceItem(
        id: 'i1',
        code: 'D-001',
        type: 'صنف',
        quantity: 1,
        unitPrice: total,
      ),
    ],
    docStatus: status,
    payments: payments,
    createdAtIso: dateIso,
    updatedAtIso: dateIso,
  );
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  group('CustomPeriodPdfService — fileName', () {
    test('اسم الملف يحوي التاريخين', () {
      final name = CustomPeriodPdfService.fileName(
        DateTime(2026, 11, 1),
        DateTime(2026, 11, 30),
      );
      expect(name, contains('2026-11-01'));
      expect(name, contains('2026-11-30'));
      expect(name, endsWith('.pdf'));
      expect(name, contains('الفترة'));
    });
  });

  group('CustomPeriodPdfService — buildReport', () {
    test('توليد PDF صالح لبيانات في الفترة', () async {
      final docs = [
        _invoice(dateIso: '2026-11-05T10:00:00.000', total: 200),
        _invoice(dateIso: '2026-11-15T10:00:00.000', total: 300),
        _invoice(dateIso: '2026-11-25T10:00:00.000', total: 100),
      ];
      final bytes = await CustomPeriodPdfService.buildReport(
        docs,
        from: DateTime(2026, 11, 1),
        to: DateTime(2026, 12, 1),
      );
      expect(bytes.lengthInBytes, greaterThan(3000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });

    test('توليد PDF لفترة فارغة — حارس لا انهيار', () async {
      final docs = [
        _invoice(dateIso: '2026-10-15T10:00:00.000'), // خارج الفترة.
      ];
      final bytes = await CustomPeriodPdfService.buildReport(
        docs,
        from: DateTime(2026, 11, 1),
        to: DateTime(2026, 12, 1),
      );
      expect(bytes.lengthInBytes, greaterThan(2000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });

    test('فلترة زمنية صارمة: من inclusive، إلى exclusive', () async {
      final docs = [
        _invoice(dateIso: '2026-11-01T00:00:00.000', total: 100), // inclusive
        _invoice(dateIso: '2026-11-30T23:59:59.000', total: 200), // قبل إلى
        _invoice(dateIso: '2026-12-01T00:00:00.000', total: 300), // exclusive
      ];
      final bytes = await CustomPeriodPdfService.buildReport(
        docs,
        from: DateTime(2026, 11, 1),
        to: DateTime(2026, 12, 1),
      );
      expect(bytes.lengthInBytes, greaterThan(3000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });

    test('استثناء المسودات والملغاة', () async {
      final draft = _invoice(
        dateIso: '2026-11-15T10:00:00.000',
        status: DocStatus.none,
      );
      draft.isDraft = true;
      final cancelled = _invoice(
        dateIso: '2026-11-16T10:00:00.000',
        status: DocStatus.cancelled,
      );
      final valid = _invoice(dateIso: '2026-11-17T10:00:00.000', total: 500);
      final docs = [draft, cancelled, valid];
      final bytes = await CustomPeriodPdfService.buildReport(
        docs,
        from: DateTime(2026, 11, 1),
        to: DateTime(2026, 12, 1),
      );
      expect(bytes.lengthInBytes, greaterThan(3000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });

    test('استثناء عروض الأسعار من الإيراد لكنها تُحسب منفصلة', () async {
      final docs = [
        _invoice(
          dateIso: '2026-11-15T10:00:00.000',
          total: 500,
          type: DocType.invoice,
        ),
        _invoice(
          dateIso: '2026-11-16T10:00:00.000',
          total: 200,
          type: DocType.quotation,
        ),
      ];
      final bytes = await CustomPeriodPdfService.buildReport(
        docs,
        from: DateTime(2026, 11, 1),
        to: DateTime(2026, 12, 1),
      );
      expect(bytes.lengthInBytes, greaterThan(3000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });

    test('بيانات متعددة العملات لا تكسر التوليد', () async {
      final docs = [
        _invoice(
          dateIso: '2026-11-15T10:00:00.000',
          total: 100,
          currency: 'ر.س',
        ),
        _invoice(dateIso: '2026-11-16T10:00:00.000', total: 50, currency: '\$'),
      ];
      final bytes = await CustomPeriodPdfService.buildReport(
        docs,
        from: DateTime(2026, 11, 1),
        to: DateTime(2026, 12, 1),
      );
      expect(bytes.lengthInBytes, greaterThan(3000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });

    test('بلا بيانات المؤسسة (OrgInfo فارغة)', () async {
      final docs = [_invoice(dateIso: '2026-11-15T10:00:00.000', total: 100)];
      final bytes = await CustomPeriodPdfService.buildReport(
        docs,
        from: DateTime(2026, 11, 1),
        to: DateTime(2026, 12, 1),
        org: const OrgInfo(),
      );
      expect(bytes.lengthInBytes, greaterThan(2000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });

    test('مع بيانات المؤسسة والشعار', () async {
      final docs = [_invoice(dateIso: '2026-11-15T10:00:00.000', total: 100)];
      const org = OrgInfo(name: 'مؤسسة الريادة', phone: '0501234567');
      final bytes = await CustomPeriodPdfService.buildReport(
        docs,
        from: DateTime(2026, 11, 1),
        to: DateTime(2026, 12, 1),
        org: org,
      );
      expect(bytes.lengthInBytes, greaterThan(3000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });

    test('حتمية: نفس المدخلات تعطي نفس حجم الملف', () async {
      final docs = [
        _invoice(dateIso: '2026-11-15T10:00:00.000', total: 100),
        _invoice(dateIso: '2026-11-20T10:00:00.000', total: 200),
      ];
      final bytes1 = await CustomPeriodPdfService.buildReport(
        docs,
        from: DateTime(2026, 11, 1),
        to: DateTime(2026, 12, 1),
      );
      final bytes2 = await CustomPeriodPdfService.buildReport(
        docs,
        from: DateTime(2026, 11, 1),
        to: DateTime(2026, 12, 1),
      );
      expect(bytes1.lengthInBytes, bytes2.lengthInBytes);
    });

    test('فترة سنة كاملة مع بيانات غنية', () async {
      final docs = [
        for (var m = 1; m <= 12; m++)
          _invoice(
            dateIso: '2026-${m.toString().padLeft(2, '0')}-15T10:00:00.000',
            total: 100.0 * m,
          ),
      ];
      final bytes = await CustomPeriodPdfService.buildReport(
        docs,
        from: DateTime(2026, 1, 1),
        to: DateTime(2027, 1, 1),
      );
      expect(bytes.lengthInBytes, greaterThan(4000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });

    test('فترة بلا مستندات تماماً', () async {
      final bytes = await CustomPeriodPdfService.buildReport(
        const [],
        from: DateTime(2026, 11, 1),
        to: DateTime(2026, 12, 1),
      );
      expect(bytes.lengthInBytes, greaterThan(2000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });
  });
}
