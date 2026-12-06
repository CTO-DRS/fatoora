import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/accounting/financial_statements.dart';
import 'package:fatoora/intelligence/cashflow_engine.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/services/extra_reports_pdf_service.dart';
import 'package:fatoora/services/settings_provider.dart';

InvoiceDoc _invoice({
  required String number,
  required String dateIso,
  String client = 'عميل',
  String currency = 'ر.س',
  double total = 100,
  double paid = 0,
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
    createdAtIso: dateIso,
    updatedAtIso: dateIso,
  );
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  group('ExtraReportsPdfService — fileNames', () {
    test('cashFlowFileName يحوي التاريخ', () {
      final name = ExtraReportsPdfService.cashFlowFileName(
        DateTime(2026, 12, 3),
      );
      expect(name, contains('2026-12-03'));
      expect(name, endsWith('.pdf'));
      expect(name, contains('التدفق النقدي'));
    });

    test('balanceSheetFileName يحوي العملة والتاريخ', () {
      final name = ExtraReportsPdfService.balanceSheetFileName(
        'ر.س',
        DateTime(2026, 12, 3),
      );
      expect(name, contains('ر.س'));
      expect(name, contains('2026-12-03'));
      expect(name, contains('الميزانية'));
    });

    test('incomeStatementFileName يحوي العملة والتاريخ', () {
      final name = ExtraReportsPdfService.incomeStatementFileName(
        '\$',
        DateTime(2026, 12, 3),
      );
      expect(name, contains('\$'));
      expect(name, contains('قائمة الدخل'));
    });
  });

  group('ExtraReportsPdfService — buildCashFlowReport', () {
    test('توليد PDF صالح لبيانات متوقعة', () async {
      final docs = [
        _invoice(
          number: 'FTR-0001',
          dateIso: '2026-11-01T10:00:00.000',
          total: 500,
          paid: 0,
        ),
      ];
      final forecast = CashFlowEngine.forecast(
        docs,
        now: DateTime(2026, 12, 3),
      );
      final bytes = await ExtraReportsPdfService.buildCashFlowReport(forecast);
      expect(bytes.lengthInBytes, greaterThan(3000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });

    test('توليد PDF لبيانات فارغة — حارس', () async {
      final forecast = CashFlowEngine.forecast(
        const [],
        now: DateTime(2026, 12, 3),
      );
      final bytes = await ExtraReportsPdfService.buildCashFlowReport(forecast);
      expect(bytes.lengthInBytes, greaterThan(2000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });

    test('مع بيانات المؤسسة', () async {
      final docs = [
        _invoice(
          number: 'FTR-0001',
          dateIso: '2026-11-01T10:00:00.000',
          total: 500,
        ),
      ];
      final forecast = CashFlowEngine.forecast(
        docs,
        now: DateTime(2026, 12, 3),
      );
      const org = OrgInfo(name: 'مؤسسة الريادة', phone: '0501234567');
      final bytes = await ExtraReportsPdfService.buildCashFlowReport(
        forecast,
        org: org,
      );
      expect(bytes.lengthInBytes, greaterThan(3000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });

    test('حتمية: نفس المدخلات = نفس الحجم', () async {
      final docs = [
        _invoice(
          number: 'FTR-0001',
          dateIso: '2026-11-01T10:00:00.000',
          total: 500,
        ),
      ];
      final forecast = CashFlowEngine.forecast(
        docs,
        now: DateTime(2026, 12, 3),
      );
      final b1 = await ExtraReportsPdfService.buildCashFlowReport(forecast);
      final b2 = await ExtraReportsPdfService.buildCashFlowReport(forecast);
      expect(b1.lengthInBytes, b2.lengthInBytes);
    });
  });

  group('ExtraReportsPdfService — buildBalanceSheetReport', () {
    test('توليد PDF صالح', () async {
      // نبني ميزانية بسيطة من قوائم فارغة (لا حركات دفتر).
      const bs = BalanceSheet(
        currency: 'ر.س',
        assetLines: [],
        liabilityLines: [],
        equityLines: [],
        unclassified: [],
        unclassifiedTotal: 0,
        netIncomeToDate: 0,
        hasActivityToDate: false,
      );
      final bytes = await ExtraReportsPdfService.buildBalanceSheetReport(bs);
      expect(bytes.lengthInBytes, greaterThan(2000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });

    test('بلا بيانات المؤسسة', () async {
      const bs = BalanceSheet(
        currency: 'ر.س',
        assetLines: [],
        liabilityLines: [],
        equityLines: [],
        unclassified: [],
        unclassifiedTotal: 0,
        netIncomeToDate: 0,
        hasActivityToDate: false,
      );
      final bytes = await ExtraReportsPdfService.buildBalanceSheetReport(
        bs,
        org: const OrgInfo(),
      );
      expect(bytes.lengthInBytes, greaterThan(2000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });
  });

  group('ExtraReportsPdfService — buildIncomeStatementReport', () {
    test('توليد PDF صالح', () async {
      const is_ = IncomeStatement(
        currency: 'ر.س',
        revenueLines: [],
        expenseLines: [],
        unclassified: [],
        unclassifiedTotal: 0,
        entriesCount: 0,
      );
      final bytes = await ExtraReportsPdfService.buildIncomeStatementReport(
        is_,
      );
      expect(bytes.lengthInBytes, greaterThan(2000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });

    test('مع بيانات المؤسسة', () async {
      const is_ = IncomeStatement(
        currency: 'ر.س',
        revenueLines: [],
        expenseLines: [],
        unclassified: [],
        unclassifiedTotal: 0,
        entriesCount: 0,
      );
      const org = OrgInfo(name: 'مؤسسة الريادة', phone: '0501234567');
      final bytes = await ExtraReportsPdfService.buildIncomeStatementReport(
        is_,
        org: org,
      );
      expect(bytes.lengthInBytes, greaterThan(2000));
      final head = String.fromCharCodes(bytes.sublist(0, 5));
      expect(head, '%PDF-');
    });
  });
}
