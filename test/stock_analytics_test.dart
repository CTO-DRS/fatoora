/// اختبار: تحليلات المخزون في `StockEngine` (الدفعة 6) — أكثر المنتجات
/// مبيعاً، تنبيهات النقص، وتوقع إعادة الطلب على مستوى رقم الموديل.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/inventory/inventory_models.dart';
import 'package:fatoora/inventory/stock_engine.dart';
import 'package:fatoora/models/catalog_item.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';

final _now = DateTime(2026, 12, 1);

String _key(String name) => stockKeyFor(name: name);

StockMovement _buy(String name, double q) => StockMovement(
      itemKey: _key(name),
      itemName: name,
      qty: q,
      kind: 'purchase',
      dateIso: '2026-11-01T00:00:00',
    );

InvoiceDoc _sale(
  String name,
  double q, {
  double price = 10,
  String code = '',
  DocType t = DocType.invoice,
  bool draft = false,
  DateTime? date,
}) =>
    InvoiceDoc(
      docNumber: 'X-${name.hashCode.abs()}',
      docType: t,
      dateIso: (date ?? DateTime(2026, 11, 20)).toIso8601String(),
      isDraft: draft,
      items: [
        InvoiceItem(
          id: InvoiceItem.newId(),
          type: name,
          code: code,
          quantity: q,
          unitPrice: price,
        ),
      ],
    );

CatalogItemRecord _rec(
  String name, {
  String model = '',
  double minStock = 0,
  int leadDays = 0,
  double packSize = 0,
  String code = '',
}) =>
    CatalogItemRecord(
      key: _key(name),
      name: name,
      code: code,
      modelNumber: model,
      minStock: minStock,
      leadDays: leadDays,
      packSize: packSize,
    );

void main() {
  group('StockEngine.bestSellers — أكثر المنتجات مبيعاً', () {
    test('يرتب تنازلياً حسب الكمية ويرجع limit', () {
      final best = StockEngine.bestSellers(
        docs: [
          _sale('شاي', 40, price: 5),
          _sale('قهوة', 15, price: 20),
          _sale('شاي', 10, price: 5),
          _sale('ماء', 60, price: 2),
        ],
        now: _now,
        limit: 3,
      );
      expect(best.map((e) => e.name).toList(), ['ماء', 'شاي', 'قهوة']);
      // الكميات: ماء=60، شاي=50 (40+10)، قهوة=15.
      expect(best[0].quantity, 60);
      expect(best[1].quantity, 50);
      expect(best[2].quantity, 15);
      // الإيراد: شاي=250 (50*5).
      expect(best[1].revenue, 250);
      expect(best[1].avgPrice, 5);
    });

    test('المسودات والملغاة لا تُحسب', () {
      final best = StockEngine.bestSellers(
        docs: [
          _sale('شاي', 40),
          _sale('شاي', 100, draft: true),
          _sale('شاي', 30)..docStatus = DocStatus.cancelled,
        ],
        now: _now,
      );
      expect(best, hasLength(1));
      expect(best.single.quantity, 40);
    });

    test('الإشعار الدائن يطرح الكمية', () {
      final best = StockEngine.bestSellers(
        docs: [
          _sale('شاي', 40),
          _sale('شاي', 10, t: DocType.creditNote),
        ],
        now: _now,
      );
      expect(best.single.quantity, 30);
    });

    test('المبيعات خارج النافذة لا تدخل القائمة', () {
      final best = StockEngine.bestSellers(
        docs: [
          _sale('شاي', 40, date: DateTime(2026, 9, 1)),
        ],
        now: _now,
        windowDays: 30,
      );
      expect(best, isEmpty);
    });

    test('يأخذ رقم الموديل من سجل الكتالوج', () {
      final best = StockEngine.bestSellers(
        docs: [_sale('قميص', 5, code: 'SH1')],
        records: [_rec('قميص', model: 'SH-A1', code: 'SH1')],
        now: _now,
      );
      expect(best.single.modelNumber, 'SH-A1');
      expect(best.single.code, 'SH1');
    });

    test('صافي بيع ≤ 0 لا يظهر (مرتجعات أكثر من مبيعات)', () {
      final best = StockEngine.bestSellers(
        docs: [
          _sale('شاي', 5),
          _sale('شاي', 20, t: DocType.creditNote),
        ],
        now: _now,
      );
      expect(best, isEmpty);
    });

    test('نص القائمة للمشاركة', () {
      final best = StockEngine.bestSellers(
        docs: [_sale('شاي', 40)],
        now: _now,
      );
      final t = StockEngine.bestSellersListText(best);
      expect(t, contains('شاي'));
      expect(t, contains('40'));
    });
  });

  group('StockEngine.lowStockAlerts — تنبيهات النقص', () {
    test('يرجع الأصناف المنخفضة فقط', () {
      final alerts = StockEngine.lowStockAlerts(
        movements: [_buy('سكر', 100), _buy('شاي', 5)],
        docs: [_sale('سكر', 20), _sale('شاي', 4)],
        records: [
          _rec('سكر', minStock: 0),
          _rec('شاي', minStock: 5), // حد الطلب يجعله منخفضاً (الرصيد 1 ≤ 5).
        ],
        now: _now,
      );
      // سكر: رصيد 80 (طبيعي)، شاي: رصيد 1 ≤ حد الطلب 5 (منخفض).
      expect(alerts, hasLength(1));
      expect(alerts.single.name, 'شاي');
      expect(alerts.single.isLow, isTrue);
    });

    test('لا أصناف منخفضة → قائمة فارغة', () {
      final alerts = StockEngine.lowStockAlerts(
        movements: [_buy('سكر', 100)],
        docs: [_sale('سكر', 10)],
        now: _now,
      );
      expect(alerts, isEmpty);
    });

    test('النافد (رصيد ≤ 0) منخفض', () {
      final alerts = StockEngine.lowStockAlerts(
        movements: [_buy('سكر', 10)],
        docs: [_sale('سكر', 10)],
        now: _now,
      );
      expect(alerts, hasLength(1));
      expect(alerts.single.onHand, 0);
      expect(alerts.single.isLow, isTrue);
    });
  });

  group('StockEngine.reorderByModel — إعادة الطلب حسب الموديل', () {
    test('يجمع أصناف الموديل الواحد: رصيد ومبيعات ومقترح طلب', () {
      // موديل SH-A1 يضم قميص أبيض وقميص أزرق، لكل منهما حركة شراء ومبيعات.
      final models = StockEngine.reorderByModel(
        movements: [
          _buy('قميص أبيض', 20),
          _buy('قميص أزرق', 10),
          _buy('حذاء', 8), // بلا موديل → يُستثنى.
        ],
        docs: [
          _sale('قميص أبيض', 18),
          _sale('قميص أزرق', 9),
        ],
        records: [
          _rec('قميص أبيض', model: 'SH-A1', minStock: 5, leadDays: 7),
          _rec('قميص أزرق', model: 'SH-A1', minStock: 5, leadDays: 7),
          _rec('حذاء'),
        ],
        now: _now,
      );
      expect(models, hasLength(1), reason: 'موديل واحد فقط (SH-A1)');
      final m = models.single;
      expect(m.modelNumber, 'SH-A1');
      expect(m.skuCount, 2, reason: 'صنفان تحت الموديل');
      // رصيد: (20-18)+(10-9) = 3.
      expect(m.onHand, 3);
      // مبيعات النافذة: 18+9 = 27.
      expect(m.soldInWindow, 27);
      expect(m.isLow, isTrue, reason: 'الرصيد تحت مجموع حد الطلب (10)');
      expect(m.reorderQty, greaterThan(0));
    });

    test('الأصناف بلا رقم موديل تُستثنى', () {
      final models = StockEngine.reorderByModel(
        movements: [_buy('سكر', 100)],
        docs: [_sale('سكر', 95)],
        records: [_rec('سكر')], // بلا موديل
        now: _now,
      );
      expect(models, isEmpty);
    });

    test('موديلان منفصلان لا يُمزجان', () {
      final models = StockEngine.reorderByModel(
        movements: [_buy('أحمر', 50), _buy('أزرق', 40)],
        docs: [_sale('أحمر', 5), _sale('أزرق', 4)],
        records: [
          _rec('أحمر', model: 'CL-R'),
          _rec('أزرق', model: 'CL-B'),
        ],
        now: _now,
      );
      expect(models, hasLength(2));
      final nums = models.map((m) => m.modelNumber).toSet();
      expect(nums, containsAll(['CL-R', 'CL-B']));
    });

    test('تقريب كمية الطلب إلى مضاعف العبوة على مستوى الموديل', () {
      final models = StockEngine.reorderByModel(
        movements: [_buy('أحمر', 100), _buy('أزرق', 100)],
        docs: [
          _sale('أحمر', 95),
          _sale('أزرق', 90),
        ],
        records: [
          _rec('أحمر', model: 'CL-X', leadDays: 7, packSize: 12),
          _rec('أزرق', model: 'CL-X', leadDays: 7, packSize: 12),
        ],
        now: _now,
      );
      final m = models.single;
      // رصيد: 5+10=15. مبيعات: 185. rate≈6.17/يوم. want=rate*(7+14)=~130.5.
      // need=~115.5. أصغر عبوة 12 → ceil(115.5/12)=10 → 120.
      expect(m.packSize, 12);
      expect(m.reorderQty % 12, 0, reason: 'مضاعف العبوة');
      expect(m.reorderQty, greaterThan(0));
    });

    test('موديل بلا مبيعات: daysCover = null ولا اقتراح طلب إن كان الرصيد كافياً',
        () {
      final models = StockEngine.reorderByModel(
        movements: [_buy('أحمر', 50)],
        docs: const [],
        records: [_rec('أحمر', model: 'CL-Z')],
        now: _now,
      );
      final m = models.single;
      expect(m.daysCover, isNull);
      expect(m.reorderQty, 0, reason: 'لا مبيعات ولا حد طلب → لا طلب');
    });

    test('نص القائمة للمشاركة يتضمن رقم الموديل', () {
      final models = StockEngine.reorderByModel(
        movements: [_buy('أحمر', 20), _buy('أزرق', 10)],
        docs: [_sale('أحمر', 18), _sale('أزرق', 9)],
        records: [
          _rec('أحمر', model: 'SH-A1', minStock: 5, leadDays: 7),
          _rec('أزرق', model: 'SH-A1', minStock: 5, leadDays: 7),
        ],
        now: _now,
      );
      final t = StockEngine.modelReorderListText(models);
      expect(t, contains('SH-A1'));
      expect(t, contains('2 أصناف'));
    });
  });
}
