import 'package:fatoora/inventory/inventory_models.dart';
import 'package:fatoora/inventory/stock_engine.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:flutter_test/flutter_test.dart';

InvoiceDoc doc(
  String n,
  DocType t,
  String date,
  double qty, {
  bool draft = false,
}) => InvoiceDoc(
  docNumber: n,
  docType: t,
  dateIso: date,
  isDraft: draft,
  items: [
    InvoiceItem(id: n, code: 'R1', type: 'أرز', quantity: qty, unitPrice: 10),
  ],
  createdAtIso: date,
  updatedAtIso: date,
);

void main() {
  final key = stockKeyFor(name: 'أرز', code: 'R1');
  final now = DateTime(2026, 12, 7);
  final moves = [
    StockMovement(
      itemKey: key,
      itemName: 'أرز',
      qty: 50,
      kind: 'purchase',
      dateIso: '2026-11-01T00:00:00',
    ),
    StockMovement(
      itemKey: key,
      itemName: 'أرز',
      qty: -2,
      kind: 'adjust',
      dateIso: '2026-11-20T00:00:00',
    ),
    StockMovement(
      itemKey: 'other',
      itemName: 'سكر',
      qty: 9,
      kind: 'purchase',
      dateIso: '2026-11-01T00:00:00',
    ),
  ];
  final docs = [
    doc('S1', DocType.invoice, '2026-11-10T00:00:00', 10),
    doc('S2', DocType.invoice, '2026-11-15T00:00:00', 5, draft: true),
    doc('C1', DocType.creditNote, '2026-11-25T00:00:00', 3),
    doc('F', DocType.invoice, '2027-01-01T00:00:00', 4),
  ];

  test('بطاقة الصنف: ترتيب زمني ورصيد جارٍ يطابق compute', () {
    final lines = StockEngine.card(
      itemKey: key,
      movements: moves,
      docs: docs,
      now: now,
    );
    expect(lines.map((l) => l.label), [
      'شراء',
      'بيع',
      'تسوية جرد',
      'مرتجع مبيعات',
    ]);
    expect(lines.map((l) => l.balance), [50, 40, 38, 41]);
    final st = StockEngine.compute(movements: moves, docs: docs, now: now);
    expect(st.firstWhere((s) => s.key == key).onHand, lines.last.balance);
  });
}
