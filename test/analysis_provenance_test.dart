import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/analysis_provenance.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';

InvoiceDoc _doc({
  String currency = 'SAR',
  bool draft = false,
  DocStatus status = DocStatus.none,
  String name = 'عميل',
}) => InvoiceDoc(
  docNumber: 'FTR-1',
  dateIso: '2026-11-28T00:00:00',
  clientName: name,
  currency: currency,
  isDraft: draft,
  docStatus: status,
  items: [
    InvoiceItem(
      id: InvoiceItem.newId(),
      type: 'صنف',
      quantity: 2,
      unitPrice: 10,
    ),
  ],
);

void main() {
  test('يوثق الأعداد والمسودات والعملات ويبين حدود الربح الصافي', () {
    final provenance = AnalysisProvenance.fromDocuments([
      _doc(currency: 'SAR'),
      _doc(currency: 'USD'),
      _doc(currency: 'SAR', draft: true),
      _doc(currency: 'SAR', status: DocStatus.cancelled),
    ], generatedAt: DateTime(2026, 11, 29));
    expect(provenance.allDocuments, 4);
    expect(provenance.finalInvoices, 2);
    expect(provenance.drafts, 1);
    expect(provenance.invoiceLines, 2);
    expect(provenance.currencies, {'SAR', 'USD'});
    expect(provenance.sourceNote, contains('لا يجري تحويلها'));
    expect(provenance.sourceNote, contains('لا يربط المصروفات'));
    expect(provenance.sourceNote, contains('ربحاً صافياً'));
  });

  test('لا يحتسب المسودات أو المستندات الملغاة في الفواتير النهائية', () {
    final provenance = AnalysisProvenance.fromDocuments([
      _doc(draft: true),
      _doc(status: DocStatus.cancelled),
    ]);
    expect(provenance.finalInvoices, 0);
    expect(provenance.drafts, 1);
    expect(provenance.sourceNote, contains('نقص البيانات'));
  });
}
