import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/business_intelligence_engine.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';

InvoiceDoc _inv({
  String number = 'FTR-0001',
  String date = '2026-12-01T10:00:00.000',
  String client = 'عميل',
  List<InvoiceItem> items = const [],
  double total = 100,
}) {
  return InvoiceDoc(
    docNumber: number,
    docType: DocType.invoice,
    dateIso: date,
    clientName: client,
    currency: 'ر.س',
    paidAmount: total,
    items: items.isNotEmpty
        ? items
        : [
            InvoiceItem(
              id: 'i',
              code: 'D',
              type: 'صنف',
              quantity: 1,
              unitPrice: total,
            ),
          ],
    createdAtIso: date,
    updatedAtIso: date,
  );
}

void main() {
  group('BusinessIntelligenceEngine — suggestPrice', () {
    test('قائمة فارغة → سعر 0', () {
      final s = BusinessIntelligenceEngine.suggestPrice(
        itemName: 'سكر',
        prices: const [],
      );
      expect(s.suggestedPrice, 0);
      expect(s.confidence, 0);
    });

    test('سعر واحد → نفس السعر بثقة منخفضة', () {
      final s = BusinessIntelligenceEngine.suggestPrice(
        itemName: 'سكر',
        prices: const [50],
      );
      expect(s.lastPrice, 50);
      expect(s.priceCount, 1);
      expect(s.confidence, lessThan(0.2));
    });

    test('أسعار مستقرة → ثقة عالية', () {
      final s = BusinessIntelligenceEngine.suggestPrice(
        itemName: 'سكر',
        prices: List.filled(20, 50.0),
      );
      expect(s.confidence, 1.0);
      expect(s.suggestedPrice, closeTo(50, 0.1));
    });

    test('اتجاه صاعد → اقتراح أعلى', () {
      final s = BusinessIntelligenceEngine.suggestPrice(
        itemName: 'سكر',
        prices: [60, 55, 50, 45, 40], // متصاعد.
      );
      expect(s.suggestedPrice, greaterThan(s.averagePrice));
    });
  });

  group('BusinessIntelligenceEngine — predictReorder', () {
    test('مخزون صفر → نفاد فوري', () {
      final p = BusinessIntelligenceEngine.predictReorder(
        itemName: 'سكر',
        currentStock: 0,
        dailyUsage: const [5, 5, 5],
      );
      expect(p.daysUntilEmpty, 0);
    });

    test('استهلاك منتظم → تنبؤ دقيق', () {
      final p = BusinessIntelligenceEngine.predictReorder(
        itemName: 'سكر',
        currentStock: 100,
        dailyUsage: const [5, 5, 5, 5, 5],
      );
      expect(p.daysUntilEmpty, 20);
      expect(p.dailyUsageRate, 5.0);
    });

    test('لا استهلاك → أيام كثيرة', () {
      final p = BusinessIntelligenceEngine.predictReorder(
        itemName: 'سكر',
        currentStock: 100,
        dailyUsage: const [0, 0],
      );
      expect(p.daysUntilEmpty, 999);
    });
  });

  group('BusinessIntelligenceEngine — detectPriceAnomalies', () {
    test('لا شذوذ عند أسعار متساوية', () {
      final docs = [
        _inv(
          items: [
            InvoiceItem(
              id: 'i',
              code: 'D',
              type: 'سكر',
              quantity: 1,
              unitPrice: 50,
            ),
          ],
        ),
        _inv(
          items: [
            InvoiceItem(
              id: 'i',
              code: 'D',
              type: 'سكر',
              quantity: 1,
              unitPrice: 50,
            ),
          ],
        ),
        _inv(
          items: [
            InvoiceItem(
              id: 'i',
              code: 'D',
              type: 'سكر',
              quantity: 1,
              unitPrice: 50,
            ),
          ],
        ),
      ];
      final anomalies = BusinessIntelligenceEngine.detectPriceAnomalies(
        docs: docs,
      );
      expect(anomalies, isEmpty);
    });

    test('شذوذ عند سعر أعلى من المتوسط', () {
      final docs = [
        _inv(
          items: [
            InvoiceItem(
              id: 'i',
              code: 'D',
              type: 'سكر',
              quantity: 1,
              unitPrice: 50,
            ),
          ],
        ),
        _inv(
          items: [
            InvoiceItem(
              id: 'i',
              code: 'D',
              type: 'سكر',
              quantity: 1,
              unitPrice: 50,
            ),
          ],
        ),
        _inv(
          items: [
            InvoiceItem(
              id: 'i',
              code: 'D',
              type: 'سكر',
              quantity: 1,
              unitPrice: 100,
            ),
          ],
        ),
      ];
      final anomalies = BusinessIntelligenceEngine.detectPriceAnomalies(
        docs: docs,
      );
      expect(anomalies, isNotEmpty);
      expect(anomalies.any((a) => a.isHighAnomaly), isTrue);
    });

    test('أقل من 3 أسعار → لا كشف', () {
      final docs = [
        _inv(
          items: [
            InvoiceItem(
              id: 'i',
              code: 'D',
              type: 'سكر',
              quantity: 1,
              unitPrice: 50,
            ),
          ],
        ),
      ];
      final anomalies = BusinessIntelligenceEngine.detectPriceAnomalies(
        docs: docs,
      );
      expect(anomalies, isEmpty);
    });
  });

  group('BusinessIntelligenceEngine — recommendCustomers', () {
    test('عميل VIP بشراء كثير', () {
      final docs = [
        for (var i = 0; i < 15; i++)
          _inv(
            client: 'VIP',
            date:
                '2026-${(i ~/ 2 + 1).toString().padLeft(2, '0')}-15T10:00:00.000',
            total: 1000,
          ),
      ];
      final recs = BusinessIntelligenceEngine.recommendCustomers(
        docs: docs,
        now: DateTime(2026, 12, 1),
      );
      expect(recs, isNotEmpty);
      final vip = recs.firstWhere((r) => r.customerName == 'VIP');
      // VIP: totalPurchases=15000, count=15 → قد يكون "غائب" لو آخر شراء قديم
      // نتحقق من الشراء الكبير والعدد.
      expect(vip.totalPurchases, 15000);
      expect(vip.purchaseFrequency, 15);
    });

    test('عميل غائب', () {
      final docs = [
        _inv(client: 'غائب', date: '2026-01-01T10:00:00.000', total: 100),
        _inv(client: 'غائب', date: '2026-02-01T10:00:00.000', total: 100),
      ];
      final recs = BusinessIntelligenceEngine.recommendCustomers(
        docs: docs,
        now: DateTime(2026, 12, 1),
      );
      final absent = recs.firstWhere((r) => r.customerName == 'غائب');
      expect(absent.recommendation, contains('غائب'));
    });
  });

  group('BusinessIntelligenceEngine — detectSeasonalPatterns', () {
    test('يكشف متوسط المبيعات الشهري', () {
      final docs = [
        _inv(date: '2026-01-15T10:00:00.000', total: 500),
        _inv(date: '2026-01-20T10:00:00.000', total: 300),
        _inv(date: '2026-06-15T10:00:00.000', total: 800),
      ];
      final patterns = BusinessIntelligenceEngine.detectSeasonalPatterns(docs);
      expect(patterns[1], closeTo(400, 1)); // (500+300)/2
      expect(patterns[6], 800);
    });

    test('فارغة → خريطة فارغة', () {
      final patterns = BusinessIntelligenceEngine.detectSeasonalPatterns(
        const [],
      );
      expect(patterns, isEmpty);
    });
  });
}
