import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/analytics_engine.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';

InvoiceDoc _doc(DocType t, double price, {String ref = '', bool draft = false}) =>
    InvoiceDoc(
      docNumber: '${t.prefix}-0001',
      docType: t,
      dateIso: '2026-11-10T00:00:00.000',
      refNumber: ref,
      isDraft: draft,
      items: [
        InvoiceItem(
          id: InvoiceItem.newId(),
          code: '',
          type: 'صنف',
          reference: '',
          quantity: 1,
          unitPrice: price,
        ),
      ],
    );

void main() {
  test('أنواع الإشعارات: بادئة وتسمية وتحليل', () {
    expect(DocType.creditNote.prefix, 'CRN');
    expect(DocType.debitNote.prefix, 'DBN');
    expect(parseDocType('creditNote'), DocType.creditNote);
    expect(parseDocType('debitNote'), DocType.debitNote);
    expect(parseDocType('غير معروف'), DocType.invoice);
  });

  test('المرجع والمسودة يُحفظان ويُقرآن', () {
    final d = _doc(DocType.creditNote, 100, ref: 'FTR-0007', draft: true);
    final m = d.toMap(nowIso: '2026-11-28T00:00:00');
    expect(m['ref_number'], 'FTR-0007');
    expect(m['is_draft'], 1);
    final back = InvoiceDoc.fromMap(m, d.items);
    expect(back.refNumber, 'FTR-0007');
    expect(back.isDraft, isTrue);
    expect(back.isNote, isTrue);
  });

  test('صفوف قديمة بلا الأعمدة الجديدة تُقرأ بقيم افتراضية', () {
    final back = InvoiceDoc.fromMap({
      'doc_number': 'FTR-0001',
      'doc_type': 'invoice',
      'date_iso': '2026-01-01T00:00:00',
    }, const []);
    expect(back.refNumber, '');
    expect(back.isDraft, isFalse);
  });

  test('الإشعار الدائن يخفض الإيراد والمدين يزيده', () {
    final now = DateTime(2026, 11, 28);
    final base = AnalyticsEngine.computeKpis([_doc(DocType.invoice, 1000)], now);
    final withCredit = AnalyticsEngine.computeKpis([
      _doc(DocType.invoice, 1000),
      _doc(DocType.creditNote, 200),
    ], now);
    final withDebit = AnalyticsEngine.computeKpis([
      _doc(DocType.invoice, 1000),
      _doc(DocType.debitNote, 50),
    ], now);
    expect(withCredit.revenueTotal, base.revenueTotal - 200);
    expect(withDebit.revenueTotal, base.revenueTotal + 50);
    expect(withCredit.invoicesCount, 1);
  });
}
