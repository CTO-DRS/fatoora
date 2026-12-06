import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/collections_engine.dart';
import 'package:fatoora/intelligence/dedup_engine.dart';
import 'package:fatoora/intelligence/profit_engine.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/models/customer.dart';
import 'package:fatoora/models/catalog_item.dart';

InvoiceDoc _doc({
  required String number,
  required String client,
  required String dateIso,
  double qty = 10,
  double price = 100,
  double paid = 0,
  double vat = 0,
  int? docId,
  String unit = '',
  double? cost,
}) {
  final d = InvoiceDoc(
    id: docId,
    docNumber: number,
    dateIso: dateIso,
    clientName: client,
    vatRate: vat,
    paidAmount: paid,
  );
  d.items.add(
    InvoiceItem(
      id: 'it-$number',
      type: 'صنف',
      quantity: qty,
      unitPrice: price,
      unit: unit,
      cost: cost,
    ),
  );
  return d;
}

void main() {
  final now = DateTime(2026, 6, 15);

  group('محرك التحصيل', () {
    test('الفاتورة المتأخرة تدخل القائمة بأيام التأخر الصحيحة', () {
      final doc = _doc(
        number: 'FTR-0001',
        client: 'أحمد',
        dateIso: DateTime(2026, 5, 1).toIso8601String(),
        paid: 0,
        docId: 1,
      );
      final queue = CollectionsEngine.buildQueue([doc], now: now);
      expect(queue, isNotEmpty);
      // الاستحقاق 31 مايو، والتأخر حتى 15 يونيو = 15 يوماً
      expect(queue.first.daysLate, 15);
      expect(queue.first.tone, ReminderTone.polite);
    });

    test('المسددة والعروض والمسودات مستثناة', () {
      final paid = _doc(
        number: 'FTR-0002',
        client: 'أحمد',
        dateIso: '2026-05-01',
        paid: 1000,
        docId: 2,
      );
      final q = _doc(
        number: 'QTN-0001',
        client: 'أحمد',
        dateIso: '2026-01-01',
        docId: 3,
      );
      q.docType = DocType.quotation;
      final queue = CollectionsEngine.buildQueue([paid, q], now: now);
      expect(queue, isEmpty);
    });

    test('النبرة تتصاعد مع طول التأخر', () {
      expect(CollectionsEngine.toneFor(3), ReminderTone.friendly);
      expect(CollectionsEngine.toneFor(20), ReminderTone.polite);
      expect(CollectionsEngine.toneFor(60), ReminderTone.firm);
      expect(CollectionsEngine.toneFor(120), ReminderTone.urgent);
    });

    test('منع التذكير المتكرر خلال فترة السكون', () {
      final h = ReminderHistory.parse([
        '1:${now.subtract(const Duration(days: 2)).toIso8601String()}',
      ]);
      expect(h.shouldRemind(1, now: now), false);
      expect(h.shouldRemind(2, now: now), true);
    });

    test('ترتيب العملاء حسب المخاطر', () {
      final docs = [
        _doc(
          number: 'FTR-0010',
          client: 'متأخر كبير',
          dateIso: DateTime(2026, 3, 1).toIso8601String(),
          paid: 0,
          docId: 10,
        ),
        _doc(
          number: 'FTR-0011',
          client: 'جديد متأخر قليلاً',
          dateIso: DateTime(2026, 6, 5).toIso8601String(),
          paid: 0,
          docId: 11,
        ),
      ];
      final ranked = CollectionsEngine.clientRiskRanking(docs, now: now);
      expect(ranked.first.client, 'متأخر كبير');
      expect(ranked.first.riskScore, greaterThan(ranked.last.riskScore));
    });

    test('رسائل واتساب جاهزة ورابط صحيح', () {
      final msg = ReminderMessages.message(
        clientName: 'محمد',
        amount: '1,500',
        currency: 'ر.س',
        docNumber: 'FTR-0033',
        orgName: 'مؤسسة النور',
        daysLate: 12,
        tone: ReminderTone.polite,
      );
      expect(msg, contains('FTR-0033'));
      expect(msg, contains('1,500'));
      expect(msg, contains('نرجو التكرم'));

      final url = ReminderMessages.whatsappUrl('0501234567', msg);
      expect(url.host, 'wa.me');
      // 050... تصبح 9665...
      expect(url.toString().startsWith('https://wa.me/9665'), true);
      expect(url.queryParameters['message'], isNotNull);
    });
  });

  group('منظف التكرار', () {
    test('العملاء المكررون بالاسم المطبع', () {
      final customers = [
        CustomerRecord(id: 1, name: 'مؤسسة النور', phone: '0501234567'),
        CustomerRecord(id: 2, name: 'مؤسسة النور', phone: ''),
        CustomerRecord(id: 3, name: 'شركة الأفق', phone: ''),
      ];
      final dups = DedupEngine.duplicateCustomers(customers);
      expect(dups, hasLength(1));
      expect(dups.first.primary.id, 1);
      expect(dups.first.secondary.id, 2);
    });

    test('التطابق بالهاتف يكشف أسماء مختلفة', () {
      final customers = [
        CustomerRecord(id: 1, name: 'أحمد صالح', phone: '+966501234567'),
        CustomerRecord(id: 2, name: 'أ. صالح', phone: '0501234567'),
      ];
      final dups = DedupEngine.duplicateCustomers(customers);
      expect(dups, hasLength(1));
      expect(dups.first.reasons, contains('تطابق رقم الهاتف'));
    });

    test('الأصناف المكررة بالباركود', () {
      final items = [
        CatalogItemRecord(id: 1, key: 't:سكر أبيض', name: 'سكر أبيض'),
        CatalogItemRecord(
          id: 2,
          key: 't:سكر أبيض 1',
          name: 'سكر أبيض',
          barcode: '6281000',
        ),
      ];
      final dups = DedupEngine.duplicateItems(items);
      expect(dups, hasLength(1));
      expect(dups.first.score, 1);
    });

    test('الأسماء المختلفة تماماً لا تُعتبر مكررة', () {
      final customers = [
        CustomerRecord(id: 1, name: 'أحمد'),
        CustomerRecord(id: 2, name: 'زهران للتجارة والمقاولات العامة المحدودة'),
      ];
      expect(DedupEngine.duplicateCustomers(customers), isEmpty);
    });
  });

  group('محرك الربحية', () {
    test('ربح السطر بهامش صحيح', () {
      final doc = _doc(
        number: 'FTR-0099',
        client: 'عميل',
        dateIso: '2026-06-01',
        qty: 10,
        price: 120,
        cost: 80,
      );
      final s = ProfitEngine.docProfit(doc);
      expect(s.revenue, 1200);
      expect(s.cost, 800);
      expect(s.profit, closeTo(400, 0.0001));
      expect(s.margin, closeTo(400 / 1200, 0.0001));
      expect(s.unknownCostRevenue, 0);
    });

    test('سطر بلا تكلفة يظهر في التحذير ولا يُفترض ربحاً منه', () {
      final doc = InvoiceDoc(docNumber: 'FTR-0100', dateIso: '2026-06-01');
      doc.items.add(
        InvoiceItem(id: 'x1', type: 'صنف', quantity: 5, unitPrice: 50),
      );
      final s = ProfitEngine.docProfit(doc);
      expect(s.unknownCostRevenue, 250);
      expect(s.profit, 0);
    });

    test('البيع بأقل من التكلفة يعطي ربحاً سالباً', () {
      final doc = _doc(
        number: 'FTR-0101',
        client: 'عميل',
        dateIso: '2026-06-01',
        qty: 2,
        price: 50,
        cost: 80,
      );
      final s = ProfitEngine.docProfit(doc);
      expect(s.profit, lessThan(0));
      expect(ProfitEngine.sellingBelowCost(sellPrice: 50, unitCost: 80), true);
      expect(ProfitEngine.sellingBelowCost(sellPrice: 90, unitCost: 80), false);
    });

    test('المتوسط المرجّح بالكميات', () {
      final avg = ProfitEngine.movingAvgCost(
        oldAvg: 100,
        oldQty: 10,
        newQty: 10,
        newCost: 60,
      );
      expect(avg, closeTo(80, 0.0001));
      expect(
        ProfitEngine.movingAvgCost(
          oldAvg: 0,
          oldQty: 0,
          newQty: 5,
          newCost: 40,
        ),
        40,
      );
      expect(
        ProfitEngine.movingAvgCost(
          oldAvg: 50,
          oldQty: 10,
          newQty: 0,
          newCost: 0,
        ),
        50,
      );
    });
  });

  group('محرك إعادة الطلب', () {
    test('نقطة الطلب والكمية المقترحة', () {
      // بيع 300 حبة في 30 يوماً => 10 يومياً، توريد 7 أيام
      final plan = ReorderEngine.plan(
        itemKey: 't:سكر',
        itemName: 'سكر',
        soldLast30: 300,
        leadDays: 7,
        availableQty: 20,
        packContent: 12,
      );
      expect(plan.avgDailySales, closeTo(10, 0.001));
      expect(plan.reorderPoint, greaterThan(70));
      expect(plan.needsReorder, true);
      // المقترح مقرّب لعبوات
      expect(plan.suggestedQty, greaterThan(0));
      expect(plan.packsNeeded, greaterThan(0));
    });

    test('المخزون الكافي لا يقترح شراء', () {
      final plan = ReorderEngine.plan(
        itemKey: 't:سكر',
        itemName: 'سكر',
        soldLast30: 60,
        leadDays: 5,
        availableQty: 500,
      );
      expect(plan.needsReorder, false);
      expect(plan.suggestedQty, 0);
    });

    test('تصنيف حركة الصنف', () {
      expect(ReorderEngine.velocityClass(soldLast30: 0), 'راكد');
      expect(
        ReorderEngine.velocityClass(soldLast30: 200, avgStock: 100),
        'سريع الحركة',
      );
      expect(
        ReorderEngine.velocityClass(soldLast30: 10, avgStock: 100),
        'بطيء الحركة',
      );
    });
  });
}
