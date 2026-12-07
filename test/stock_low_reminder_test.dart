import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/inventory/stock_engine.dart';
import 'package:fatoora/intelligence/notification_schedule_engine.dart';

StockStatus _s(String n, double q) => StockStatus(
  key: n,
  name: n,
  onHand: q,
  soldInWindow: 0,
  ratePerDay: 0,
  daysCover: null,
  minStock: 5,
  leadDays: 7,
  packSize: 1,
  lastCost: null,
  isLow: true,
  reorderQty: 10,
);

void main() {
  test('لا أصناف منخفضة: لا إشعار', () {
    expect(StockEngine.lowStockReminder(const []), isNull);
  });
  test('يلخص المنخفض والنافد ويقتصر على 3 أسماء', () {
    final r = StockEngine.lowStockReminder([
      _s('أ', 0),
      _s('ب', 2),
      _s('ج', 1),
      _s('د', 3),
    ])!;
    expect(r.kind, ReminderKind.lowStock);
    expect(r.body, contains('4 أصناف'));
    expect(r.body, contains('منها 1 نافد'));
    expect(r.body, contains('أ، ب، ج'));
    expect(r.body, isNot(contains('د،')));
    expect(r.id, 105);
  });
}
