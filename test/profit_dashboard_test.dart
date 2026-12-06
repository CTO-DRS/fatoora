/// اختبارات: لوحة الأرباح (البند 11) — نقي بلا جهاز.
library;

import 'package:fatoora/intelligence/profit_dashboard_engine.dart';
import 'package:fatoora/models/catalog_item.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:flutter_test/flutter_test.dart';

InvoiceDoc _inv({
  required String number,
  required String date,
  required List<InvoiceItem> items,
  DocType type = DocType.invoice,
}) {
  return InvoiceDoc(
    docNumber: number,
    docType: type,
    dateIso: date,
    clientName: 'عميل',
    currency: 'SAR',
    items: items,
  );
}

InvoiceItem _item(String name, double qty, double price, {double? cost}) {
  return InvoiceItem(
    id: name,
    type: name,
    quantity: qty,
    unitPrice: price,
    cost: cost,
  );
}

void main() {
  group('ProfitDashboardEngine.build', () {
    test('يجمع الربح لكل صنف عبر الفواتير', () {
      final dashboard = ProfitDashboardEngine.build(
        invoices: [
          _inv(
            number: 'FTR-1',
            date: '2026-12-01T09:00:00.000',
            items: [
              _item('سكر', 10, 12, cost: 8),
              _item('أرز', 5, 20, cost: 15),
            ],
          ),
          _inv(
            number: 'FTR-2',
            date: '2026-12-03T09:00:00.000',
            items: [_item('سكر', 6, 12, cost: 8)],
          ),
        ],
      );
      final sugar = dashboard.rows.firstWhere((r) => r.name == 'سكر');
      expect(sugar.revenue, 192); // 16 * 12
      expect(sugar.cost, 128); // 16 * 8
      expect(sugar.profit, 64);
      expect(sugar.quantity, 16);
      expect(dashboard.rows, hasLength(2));
      // مرتّب تنازلياً بالربح.
      expect(
        dashboard.rows.first.profit,
        greaterThanOrEqualTo(dashboard.rows.last.profit),
      );
    });

    test('صنف بلا تكلفة معروفة يدخل في unknownCostRevenue لا الربح', () {
      final dashboard = ProfitDashboardEngine.build(
        invoices: [
          _inv(
            number: 'FTR-3',
            date: '2026-12-01T09:00:00.000',
            items: [_item('شاي', 4, 10)], // بلا cost
          ),
        ],
      );
      expect(dashboard.rows, isEmpty);
      expect(dashboard.unknownCostRevenue, 40);
      expect(dashboard.totalProfit, 0);
    });

    test('صنف خاسر (بيع بأقل من التكلفة) يظهر في losses', () {
      final dashboard = ProfitDashboardEngine.build(
        invoices: [
          _inv(
            number: 'FTR-4',
            date: '2026-12-01T09:00:00.000',
            items: [_item('حليب', 10, 5, cost: 7)],
          ),
        ],
      );
      expect(dashboard.rows, hasLength(1));
      expect(dashboard.rows.single.profit, -20);
      expect(dashboard.rows.single.isLoss, isTrue);
      expect(dashboard.losses, hasLength(1));
    });

    test('يستبعد المسودات والملغاة والمستندات غير الفاتورة', () {
      final draft = _inv(
        number: 'FTR-5',
        date: '2026-12-01T09:00:00.000',
        items: [_item('سكر', 5, 10, cost: 6)],
      );
      draft.isDraft = true;
      final cancelled = _inv(
        number: 'FTR-6',
        date: '2026-12-02T09:00:00.000',
        items: [_item('سكر', 5, 10, cost: 6)],
      );
      cancelled.docStatus = DocStatus.cancelled;
      final quote = _inv(
        number: 'QT-1',
        date: '2026-12-03T09:00:00.000',
        items: [_item('سكر', 5, 10, cost: 6)],
        type: DocType.quotation,
      );
      final dashboard = ProfitDashboardEngine.build(
        invoices: [draft, cancelled, quote],
      );
      expect(dashboard.isEmpty, isTrue);
    });

    test('catalogResolver يربط الصنف بمتوسط/آخر تكلفة من الكتالوج', () {
      final catalog = [
        CatalogItemRecord(
          id: 1,
          key: 't:ملح',
          name: 'ملح',
          defaultPrice: 5,
          avgCost: 3,
          lastCost: 4,
        ),
      ];
      final resolver = ProfitDashboardEngine.catalogResolver(catalog);
      final dashboard = ProfitDashboardEngine.build(
        invoices: [
          _inv(
            number: 'FTR-7',
            date: '2026-12-01T09:00:00.000',
            items: [_item('ملح', 10, 5)], // item.cost = null
          ),
        ],
        costResolver: resolver,
      );
      // التكلفة من الكتالوج avgCost = 3 × 10 = 30، الإيراد 50، الربح 20.
      expect(dashboard.rows.single.cost, 30);
      expect(dashboard.rows.single.profit, 20);
    });

    test('الهامش الكلي محسوب على الإيراد المعروف التكلفة', () {
      final dashboard = ProfitDashboardEngine.build(
        invoices: [
          _inv(
            number: 'FTR-8',
            date: '2026-12-01T09:00:00.000',
            items: [_item('سكر', 10, 100, cost: 60), _item('شاي', 4, 10)],
          ),
        ],
      );
      // known revenue = 1000، profit = 400، margin = 0.4
      expect(dashboard.totalRevenue, 1040);
      expect(dashboard.unknownCostRevenue, 40);
      expect(dashboard.totalProfit, 400);
      expect(dashboard.totalMargin, closeTo(0.4, 0.001));
    });

    test('topProfit يعيد الأكثر ربحاً', () {
      final dashboard = ProfitDashboardEngine.build(
        invoices: [
          _inv(
            number: 'FTR-9',
            date: '2026-12-01T09:00:00.000',
            items: [
              _item('أ', 10, 100, cost: 90),
              _item('ب', 10, 100, cost: 10),
            ],
          ),
        ],
      );
      expect(dashboard.topProfit?.name, 'ب');
    });
  });
}
