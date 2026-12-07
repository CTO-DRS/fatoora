import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/services/settings_provider.dart';
import 'package:fatoora/zatca/einvoice_readiness.dart';
import 'package:flutter_test/flutter_test.dart';

InvoiceDoc d(
  String n, {
  DocType t = DocType.invoice,
  double vat = 15,
  String cur = 'ر.س',
  bool draft = false,
  bool items = true,
  String ref = '',
}) => InvoiceDoc(
  docNumber: n,
  docType: t,
  dateIso: '2026-12-01T10:00:00.000',
  clientName: 'عميل',
  currency: cur,
  vatRate: vat,
  isDraft: draft,
  refNumber: ref,
  items: items
      ? [
          InvoiceItem(
            id: 'i',
            code: 'D',
            type: 'صنف',
            quantity: 1,
            unitPrice: 100,
          ),
        ]
      : [],
  createdAtIso: '2026-12-01',
  updatedAtIso: '2026-12-01',
);

void main() {
  final now = DateTime(2026, 12, 7);
  test('منشأة ناقصة: أخطاء الاسم والرقم الضريبي', () {
    final r = EInvoiceReadiness.check(const OrgInfo(), [], now: now);
    expect(r.orgOk, isFalse);
    expect(r.ready, isFalse);
    expect(r.orgIssues.length, 3);
  });
  test('منشأة كاملة ورقم ضريبي صالح', () {
    final r = EInvoiceReadiness.check(
      const OrgInfo(name: 'م', address: 'الرياض', vatNumber: '300000000000003'),
      [d('A')],
      now: now,
    );
    expect(r.ready, isTrue);
    expect(r.checked, 1);
    expect(r.docs, isEmpty);
  });
  test('رقم ضريبي غير صالح', () {
    final r = EInvoiceReadiness.check(
      const OrgInfo(name: 'م', address: 'ع', vatNumber: '12345'),
      [],
      now: now,
    );
    expect(r.orgOk, isFalse);
  });
  test('ملاحظات المستندات وتجاهل المسودات والعروض', () {
    final r = EInvoiceReadiness.check(
      const OrgInfo(name: 'م', address: 'ع', vatNumber: '300000000000003'),
      [
        d('X', items: false),
        d('Y', vat: 5, cur: 'USD'),
        d('Z', t: DocType.creditNote),
        d('Q', t: DocType.quotation, items: false),
        d('D', draft: true, items: false),
      ],
      now: now,
    );
    expect(r.checked, 3);
    final byNo = {for (final x in r.docs) x.doc.docNumber: x};
    expect(byNo['X']!.hasError, isTrue);
    expect(byNo['Y']!.hasError, isFalse);
    expect(byNo['Y']!.issues.length, 2);
    expect(byNo['Z']!.hasError, isTrue);
    expect(byNo.containsKey('Q'), isFalse);
    expect(r.ready, isFalse);
  });
}
