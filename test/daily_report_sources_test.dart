import 'package:fatoora/models/expense.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/commerce/store_time_zone.dart';
import 'package:fatoora/reports/daily_report_sources.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final reportDay = DateTime(2026, 12, 14);

  test('selects only final same-day sales invoices in the report currency', () {
    final invoices = [
      InvoiceDoc(
        id: 1,
        docNumber: 'FTR-0001',
        dateIso: '2026-12-14T23:55:00',
        currency: 'SAR',
      ),
      InvoiceDoc(
        id: 2,
        docNumber: 'FTR-0002',
        dateIso: '2026-12-14T10:00:00',
        currency: 'USD',
      ),
      InvoiceDoc(
        id: 3,
        docNumber: 'FTR-0003',
        dateIso: '2026-12-14T10:00:00',
        currency: 'ر.س',
        isDraft: true,
      ),
      InvoiceDoc(
        id: 4,
        docNumber: 'FTR-0004',
        dateIso: '2026-12-14T10:00:00',
        currency: 'ر.س',
        docStatus: DocStatus.cancelled,
      ),
      InvoiceDoc(
        id: 5,
        docNumber: 'FTR-0005',
        dateIso: '2026-12-14T08:00:00',
        currency: '',
      ),
      InvoiceDoc(
        id: 6,
        docNumber: 'QTN-0006',
        docType: DocType.quotation,
        dateIso: '2026-12-14T11:00:00',
        currency: 'ر.س',
      ),
      InvoiceDoc(
        id: 7,
        docNumber: 'FTR-0007',
        dateIso: '2026-12-13T23:59:00',
        currency: 'ر.س',
      ),
      InvoiceDoc(
        docNumber: 'UNSAVED',
        dateIso: '2026-12-14T12:00:00',
        currency: 'ر.س',
      ),
    ];

    final selected = DailyReportSourceSelector.salesInvoices(
      invoices: invoices,
      date: reportDay,
      currency: 'ر.س',
      defaultCurrency: 'SAR',
    );

    expect(selected.map((invoice) => invoice.id), [5, 1]);
  });

  test(
    'classifies absolute sales timestamps by the store day across midnight',
    () {
      final invoices = [
        InvoiceDoc(
          id: 20,
          docNumber: 'FTR-0020',
          dateIso: '2026-12-14T20:30:00Z',
          currency: 'SAR',
        ),
        InvoiceDoc(
          id: 21,
          docNumber: 'FTR-0021',
          dateIso: '2026-12-14T21:30:00Z',
          currency: 'SAR',
        ),
      ];

      final selected = DailyReportSourceSelector.salesInvoices(
        invoices: invoices,
        date: reportDay,
        currency: 'SAR',
        defaultCurrency: 'SAR',
        timeZoneId: 'Asia/Riyadh',
      );

      expect(selected.map((invoice) => invoice.id), [20]);

      final expenses = [
        ExpenseRecord(
          id: 20,
          title: 'مصروف مساء الرياض',
          amount: 5,
          dateIso: '2026-12-14T20:30:00Z',
          currency: 'SAR',
        ),
        ExpenseRecord(
          id: 21,
          title: 'مصروف بعد منتصف الليل',
          amount: 7,
          dateIso: '2026-12-14T21:30:00Z',
          currency: 'SAR',
        ),
      ];
      final selectedExpenses = DailyReportSourceSelector.expenses(
        expenses: expenses,
        date: reportDay,
        currency: 'SAR',
        defaultCurrency: 'SAR',
        timeZoneId: 'Asia/Riyadh',
      );
      expect(selectedExpenses.map((expense) => expense.id), [20]);
    },
  );

  test(
    'handles the New York daylight-saving transition on the report date',
    () {
      final invoices = [
        InvoiceDoc(
          id: 30,
          docNumber: 'FTR-0030',
          dateIso: '2026-03-08T04:59:00Z',
          currency: 'SAR',
        ),
        InvoiceDoc(
          id: 31,
          docNumber: 'FTR-0031',
          dateIso: '2026-03-08T05:00:00Z',
          currency: 'SAR',
        ),
        InvoiceDoc(
          id: 32,
          docNumber: 'FTR-0032',
          dateIso: '2026-03-08T06:59:00Z',
          currency: 'SAR',
        ),
        InvoiceDoc(
          id: 33,
          docNumber: 'FTR-0033',
          dateIso: '2026-03-08T07:00:00Z',
          currency: 'SAR',
        ),
        InvoiceDoc(
          id: 34,
          docNumber: 'FTR-0034',
          dateIso: '2026-03-09T04:00:00Z',
          currency: 'SAR',
        ),
      ];

      final selected = DailyReportSourceSelector.salesInvoices(
        invoices: invoices,
        date: DateTime(2026, 3, 8),
        currency: 'SAR',
        defaultCurrency: 'SAR',
        timeZoneId: 'America/New_York',
      );

      expect(selected.map((invoice) => invoice.id), [31, 32, 33]);
      expect(
        StoreTimeZone.offsetMinutes('America/New_York', DateTime(2026, 3, 8)),
        -240,
      );
    },
  );

  test('starts a new report on the store calendar day, not the device day', () {
    final storeToday = StoreTimeZone.today(
      'Asia/Riyadh',
      now: DateTime.utc(2026, 12, 14, 21, 30),
    );

    expect(storeToday.year, 2026);
    expect(storeToday.month, 12);
    expect(storeToday.day, 15);
  });

  test('selects same-day expenses only in the report currency', () {
    final expenses = [
      ExpenseRecord(
        id: 1,
        title: 'الكهرباء',
        amount: 800,
        dateIso: '2026-12-14T08:30:00',
        currency: 'ر.س',
      ),
      ExpenseRecord(
        id: 2,
        title: 'مصروف بالدولار',
        amount: 50,
        dateIso: '2026-12-14T09:30:00',
        currency: 'USD',
      ),
      ExpenseRecord(
        id: 3,
        title: 'مصروف الأمس',
        amount: 20,
        dateIso: '2026-12-13T23:59:00',
        currency: 'ر.س',
      ),
      ExpenseRecord(
        id: 4,
        title: 'عملة افتراضية',
        amount: 10,
        dateIso: '2026-12-14T10:00:00',
        currency: '',
      ),
      ExpenseRecord(
        id: 5,
        title: 'مبلغ صفري',
        amount: 0,
        dateIso: '2026-12-14T11:00:00',
        currency: 'ر.س',
      ),
      ExpenseRecord(
        id: 6,
        title: '',
        amount: 10,
        dateIso: '2026-12-14T12:00:00',
        currency: 'ر.س',
      ),
    ];

    final selected = DailyReportSourceSelector.expenses(
      expenses: expenses,
      date: reportDay,
      currency: 'SAR',
      defaultCurrency: 'ر.س',
    );

    expect(selected.map((expense) => expense.id), [1, 4]);
  });
}
