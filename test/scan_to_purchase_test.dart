import 'package:fatoora/scanning/scan_to_purchase.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('إجمالي وضريبة 15٪ → سطر بصافي المبلغ ونسبة 15', () {
    final p = ScanToPurchase.build(
      vendor: ' مورد الأمل ',
      dateIso: '2026-12-05',
      invoiceNumber: 'INV-77',
      total: 115,
      vat: 15,
      currency: 'ر.س',
    )!;
    expect(p.supplierName, 'مورد الأمل');
    expect(p.vatRate, 15);
    expect(p.refNumber, 'INV-77');
    expect(p.lines.single.unitCost, 100);
    expect(p.lines.single.quantity, 1);
    expect(p.id, isNull);
    expect(p.dateIso.startsWith('2026-12-05'), isTrue);
  });
  test('بلا ضريبة: النسبة صفر والسطر بالإجمالي', () {
    final p = ScanToPurchase.build(
      vendor: 'م',
      dateIso: 'تالف',
      invoiceNumber: '',
      total: 80,
      vat: null,
      currency: '',
    )!;
    expect(p.vatRate, 0);
    expect(p.lines.single.unitCost, 80);
  });
  test('ضريبة أكبر من الإجمالي تُتجاهل، ولا شيء مفيد = null', () {
    final p = ScanToPurchase.build(
      vendor: 'م',
      dateIso: '',
      invoiceNumber: '',
      total: 50,
      vat: 90,
      currency: '',
    )!;
    expect(p.vatRate, 0);
    expect(
      ScanToPurchase.build(
        vendor: '',
        dateIso: '',
        invoiceNumber: '',
        total: null,
        vat: null,
        currency: '',
      ),
      isNull,
    );
  });
}
