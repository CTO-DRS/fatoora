import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/services/docs_summary_pdf_service.dart';
import 'package:flutter_test/flutter_test.dart';

InvoiceDoc _d(String n, DocType t, double total, double paid, String cur) =>
    InvoiceDoc(
      docNumber: n,
      docType: t,
      dateIso: '2026-12-01T10:00:00.000',
      clientName: 'عميل $n',
      currency: cur,
      paidAmount: paid,
      items: [
        InvoiceItem(
          id: 'i$n',
          code: 'D',
          type: 'صنف',
          quantity: 1,
          unitPrice: total,
        ),
      ],
      createdAtIso: '2026-12-01',
      updatedAtIso: '2026-12-01',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('إجماليات الملخص لكل عملة وتجاهل العروض والجرد', () {
    final docs = [
      _d('A', DocType.invoice, 100, 40, 'ر.س'),
      _d('B', DocType.invoice, 50, 50, 'ر.س'),
      _d('C', DocType.quotation, 999, 0, 'ر.س'),
      _d('D', DocType.invoice, 10, 0, 'USD'),
    ];
    final t = DocsSummaryPdfService.totals(docs);
    expect(t['ر.س']![1], 90);
    expect(t['USD']![0], 10);
    expect(t.length, 2);
  });

  test('يولّد PDF صالحاً', () async {
    final b = await DocsSummaryPdfService.build([
      _d('A', DocType.invoice, 100, 40, 'ر.س'),
      _d('C', DocType.quotation, 999, 0, 'ر.س'),
    ], now: DateTime(2026, 12, 7));
    expect(String.fromCharCodes(b.take(5)), '%PDF-');
    expect(b.length, greaterThan(2000));
  });
}
