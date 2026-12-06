import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/aging_engine.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/models/payment.dart';
import 'package:fatoora/services/customer_statements_pdf_service.dart';
import 'package:fatoora/services/settings_provider.dart';

InvoiceDoc _invoice({
  required String number,
  required String dateIso,
  required String client,
  String currency = 'ر.س',
  double total = 100.0,
  double paid = 0,
  List<PaymentRecord> payments = const [],
}) {
  return InvoiceDoc(
    docNumber: number,
    docType: DocType.invoice,
    dateIso: dateIso,
    clientName: client,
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
    payments: payments,
    createdAtIso: dateIso,
    updatedAtIso: dateIso,
  );
}

CustomerStatement _statement(
  String client, {
  double billed = 100,
  double paid = 0,
}) {
  final docs = [
    _invoice(
      number: 'FTR-0001',
      dateIso: '2026-11-15T10:00:00.000',
      client: client,
      total: billed,
      paid: paid,
      payments: paid > 0
          ? [
              PaymentRecord(
                amount: paid,
                dateIso: '2026-11-20T10:00:00.000',
                method: PaymentMethod.cash,
              ),
            ]
          : const [],
    ),
  ];
  return StatementBuilder.build(
    customerName: client,
    docs: docs,
    currency: 'ر.س',
  );
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  group('CustomerStatementsPdfService — fileName', () {
    test('اسم الملف يحوي عدد العملاء والتاريخ', () {
      final name = CustomerStatementsPdfService.fileName(
        5,
        DateTime(2026, 12, 3),
      );
      expect(name, contains('5'));
      expect(name, contains('2026-12-03'));
      expect(name, endsWith('.pdf'));
      expect(name, contains('كشوف'));
    });

    test('عميل واحد', () {
      final name = CustomerStatementsPdfService.fileName(
        1,
        DateTime(2026, 12, 3),
      );
      expect(name, contains('1'));
    });
  });

  group('CustomerStatementsPdfService — buildReport', () {
    test('توليد PDF صالح لكشف واحد', () async {
      final stmt = _statement('مؤسسة النخيل', billed: 500);
      final bytes = await CustomerStatementsPdfService.buildReport([stmt]);
      expect(bytes.lengthInBytes, greaterThan(3000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });

    test('توليد PDF لكشوف متعددة', () async {
      final stmts = [
        _statement('عميل 1', billed: 100),
        _statement('عميل 2', billed: 200, paid: 50),
        _statement('عميل 3', billed: 300, paid: 300),
      ];
      final bytes = await CustomerStatementsPdfService.buildReport(stmts);
      expect(bytes.lengthInBytes, greaterThan(5000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });

    test('قائمة فارغة — حارس لا انهيار', () async {
      final bytes = await CustomerStatementsPdfService.buildReport(const []);
      expect(bytes.lengthInBytes, greaterThan(2000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });

    test('كشف بلا حركات (عميل جديد)', () async {
      final stmt = StatementBuilder.build(
        customerName: 'عميل جديد',
        docs: const [],
        currency: 'ر.س',
      );
      expect(stmt.isEmpty, isTrue);
      final bytes = await CustomerStatementsPdfService.buildReport([stmt]);
      expect(bytes.lengthInBytes, greaterThan(2500));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });

    test('مع بيانات المؤسسة', () async {
      const org = OrgInfo(name: 'مؤسسة الريادة', phone: '0501234567');
      final stmt = _statement('عميل', billed: 100);
      final bytes = await CustomerStatementsPdfService.buildReport([
        stmt,
      ], org: org);
      expect(bytes.lengthInBytes, greaterThan(3000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });

    test('بلا بيانات المؤسسة', () async {
      final stmt = _statement('عميل', billed: 100);
      final bytes = await CustomerStatementsPdfService.buildReport([
        stmt,
      ], org: const OrgInfo());
      expect(bytes.lengthInBytes, greaterThan(2500));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });

    test('كشف بعملة مختلفة', () async {
      final docs = [
        _invoice(
          number: 'FTR-0001',
          dateIso: '2026-11-15T10:00:00.000',
          client: 'عميل دولار',
          currency: '\$',
          total: 50,
        ),
      ];
      final stmt = StatementBuilder.build(
        customerName: 'عميل دولار',
        docs: docs,
        currency: '\$',
      );
      final bytes = await CustomerStatementsPdfService.buildReport([stmt]);
      expect(bytes.lengthInBytes, greaterThan(3000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });

    test('حتمية: نفس المدخلات = نفس الحجم', () async {
      final stmts = [
        _statement('عميل 1', billed: 100),
        _statement('عميل 2', billed: 200),
      ];
      final bytes1 = await CustomerStatementsPdfService.buildReport(stmts);
      final bytes2 = await CustomerStatementsPdfService.buildReport(stmts);
      expect(bytes1.lengthInBytes, bytes2.lengthInBytes);
    });

    test('10 كشوف دفعة واحدة', () async {
      final stmts = [
        for (var i = 1; i <= 10; i++)
          _statement('عميل $i', billed: 100.0 * i, paid: 50.0 * i),
      ];
      final bytes = await CustomerStatementsPdfService.buildReport(stmts);
      expect(bytes.lengthInBytes, greaterThan(8000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });

    test('كشف بمدفوعات متعددة', () async {
      final docs = [
        _invoice(
          number: 'FTR-0001',
          dateIso: '2026-11-01T10:00:00.000',
          client: 'عميل متعدد الدفعات',
          total: 1000,
          paid: 800,
          payments: [
            PaymentRecord(
              amount: 300,
              dateIso: '2026-11-05T10:00:00.000',
              method: PaymentMethod.cash,
            ),
            PaymentRecord(
              amount: 500,
              dateIso: '2026-11-15T10:00:00.000',
              method: PaymentMethod.card,
            ),
          ],
        ),
      ];
      final stmt = StatementBuilder.build(
        customerName: 'عميل متعدد الدفعات',
        docs: docs,
        currency: 'ر.س',
      );
      expect(stmt.lines.length, 3); // فاتورة + دفعتان.
      final bytes = await CustomerStatementsPdfService.buildReport([stmt]);
      expect(bytes.lengthInBytes, greaterThan(3500));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });
  });
}
