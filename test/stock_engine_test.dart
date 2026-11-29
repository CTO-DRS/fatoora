import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/inventory/inventory_models.dart';
import 'package:fatoora/inventory/stock_engine.dart';
import 'package:fatoora/models/catalog_item.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';

final _now = DateTime(2026, 11, 28);
final _key = stockKeyFor(name: 'سكر');

StockMovement _buy(double q) => StockMovement(
  itemKey: _key,
  itemName: 'سكر',
  qty: q,
  kind: 'purchase',
  dateIso: '2026-11-01T00:00:00',
);

InvoiceDoc _sale(double q, {DocType t = DocType.invoice, bool draft = false}) =>
    InvoiceDoc(
      docNumber: 'X-1',
      docType: t,
      dateIso: '2026-11-20T00:00:00',
      isDraft: draft,
      items: [
        InvoiceItem(
          id: InvoiceItem.newId(),
          type: 'سكر',
          quantity: q,
          unitPrice: 10,
        ),
      ],
    );

void main() {
  test('الرصيد = المشتريات − المبيعات، والمسودات لا تُحسب', () {
    final r = StockEngine.compute(
      movements: [_buy(100)],
      docs: [_sale(30), _sale(500, draft: true)],
      now: _now,
    );
    expect(r.single.onHand, 70);
    expect(r.single.isLow, isFalse);
    expect(r.single.reorderQty, 0);
    expect(r.single.daysCover, closeTo(70, 0.001));
  });

  test('الإشعار الدائن يعيد الكمية للمخزون', () {
    final r = StockEngine.compute(
      movements: [_buy(100)],
      docs: [
        _sale(30),
        _sale(10, t: DocType.creditNote),
      ],
      now: _now,
    );
    expect(r.single.onHand, 80);
  });

  test('الحركات والمستندات الملغاة أو المستقبلية لا تغيّر رصيد اليوم', () {
    final cancelledSale = _sale(20)..docStatus = DocStatus.cancelled;
    final futureSale = _sale(30)..dateIso = '2027-01-01T00:00:00';
    final futurePurchase = StockMovement(
      itemKey: _key,
      itemName: 'سكر',
      qty: 50,
      kind: 'purchase',
      dateIso: '2027-01-01T00:00:00',
    );
    final result = StockEngine.compute(
      movements: [_buy(100), futurePurchase],
      docs: [cancelledSale, futureSale],
      now: _now,
    );
    expect(result.single.onHand, 100);
  });

  test('صنف بلا حركة مخزون لا يُتتبَّع', () {
    final r = StockEngine.compute(
      movements: const [],
      docs: [_sale(5)],
      now: _now,
    );
    expect(r, isEmpty);
  });

  test('منخفض: تغطية أقل من مدة التوريد، واقتراح الطلب', () {
    final r = StockEngine.compute(
      movements: [_buy(100)],
      docs: [_sale(95)],
      now: _now,
    );
    expect(r.single.onHand, 5);
    expect(r.single.isLow, isTrue);
    expect(r.single.reorderQty, 62);
  });

  test('تقريب إعادة الطلب إلى مضاعف العبوة', () {
    final r = StockEngine.compute(
      movements: [_buy(100)],
      docs: [_sale(95)],
      records: [CatalogItemRecord(key: _key, name: 'سكر', packSize: 12)],
      now: _now,
    );
    expect(r.single.reorderQty, 72);
  });

  test('حد الطلب يجعل الصنف منخفضاً دون مبيعات', () {
    final r = StockEngine.compute(
      movements: [_buy(8)],
      docs: const [],
      records: [CatalogItemRecord(key: _key, name: 'سكر', minStock: 10)],
      now: _now,
    );
    expect(r.single.isLow, isTrue);
    expect(r.single.reorderQty, 2);
  });

  test('نص قائمة التموين', () {
    final r = StockEngine.compute(
      movements: [_buy(100)],
      docs: [_sale(95)],
      now: _now,
    );
    final t = StockEngine.reorderListText(r);
    expect(t, contains('سكر'));
    expect(t, contains('62'));
  });

  test('إجمالي المشتريات والضريبة والمتبقي', () {
    final p = PurchaseDoc(
      supplierName: 'م',
      dateIso: '2026-11-01',
      vatRate: 15,
      paidAmount: 100,
      lines: [PurchaseLine(itemName: 'سكر', quantity: 10, unitCost: 10)],
    );
    expect(p.subtotal, 100);
    expect(p.vatAmount, 15);
    expect(p.total, 115);
    expect(p.remaining, 15);
  });
}
