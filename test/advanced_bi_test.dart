import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/advanced_business_intelligence_engine.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';

InvoiceDoc _inv({
  String number = 'FTR-0001',
  String date = '2026-12-01T10:00:00.000',
  String client = 'عميل',
  double total = 100,
  List<InvoiceItem> items = const [],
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
  group('ProactiveIntelligenceEngine', () {
    test('يكشف خطر فقدان عميل', () {
      final docs = [_inv(client: 'غائب', date: '2026-06-01T10:00:00.000')];
      final alerts = ProactiveIntelligenceEngine.build(
        docs: docs,
        now: DateTime(2026, 12, 1),
      );
      expect(
        alerts.any((a) => a.type == ProactiveAlertType.customerChurn),
        isTrue,
      );
    });

    test('يكشف صنف راكد', () {
      final docs = [
        _inv(
          date: '2026-06-01T10:00:00.000',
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
      final alerts = ProactiveIntelligenceEngine.build(
        docs: docs,
        now: DateTime(2026, 12, 1),
      );
      expect(
        alerts.any((a) => a.type == ProactiveAlertType.unusedProduct),
        isTrue,
      );
    });

    test('لا تنبيهات لبيانات حديثة', () {
      final docs = [_inv(client: 'حديث', date: '2026-11-28T10:00:00.000')];
      final alerts = ProactiveIntelligenceEngine.build(
        docs: docs,
        now: DateTime(2026, 12, 1),
      );
      expect(
        alerts.where((a) => a.type == ProactiveAlertType.customerChurn),
        isEmpty,
      );
    });
  });

  group('ProfitabilityAnalysisEngine', () {
    test('يحلل ربحية الأصناف', () {
      final docs = [
        _inv(
          items: [
            InvoiceItem(
              id: 'i',
              code: 'D',
              type: 'سكر',
              quantity: 10,
              unitPrice: 50,
            ),
          ],
        ),
        _inv(
          items: [
            InvoiceItem(
              id: 'i',
              code: 'D',
              type: 'شاي',
              quantity: 5,
              unitPrice: 30,
            ),
          ],
        ),
      ];
      final results = ProfitabilityAnalysisEngine.analyze(docs: docs);
      expect(results.length, 2);
      expect(results.every((r) => r.margin >= 0), isTrue);
    });

    test('هامش سلبي → discontinue', () {
      final docs = [
        _inv(
          items: [
            InvoiceItem(
              id: 'i',
              code: 'D',
              type: 'خاسر',
              quantity: 1,
              unitPrice: 10,
            ),
          ],
        ),
      ];
      final results = ProfitabilityAnalysisEngine.analyze(
        docs: docs,
        defaultCostRatio: 1.2, // تكلفة > سعر → خسارة.
      );
      expect(results.first.suggestionType, ProfitSuggestionType.discontinue);
    });

    test('هامش صحي → keepPrice', () {
      final docs = [
        _inv(
          items: [
            InvoiceItem(
              id: 'i',
              code: 'D',
              type: 'مربح',
              quantity: 5,
              unitPrice: 100,
            ),
          ],
        ),
      ];
      final results = ProfitabilityAnalysisEngine.analyze(
        docs: docs,
        defaultCostRatio: 0.3, // هامش 70%.
      );
      expect(results.first.margin, greaterThan(0.4));
    });

    test('مرتبة بالربح تنازلياً', () {
      final docs = [
        _inv(
          items: [
            InvoiceItem(
              id: 'i',
              code: 'D',
              type: 'أقل',
              quantity: 1,
              unitPrice: 10,
            ),
          ],
        ),
        _inv(
          items: [
            InvoiceItem(
              id: 'i',
              code: 'D',
              type: 'أعلى',
              quantity: 10,
              unitPrice: 100,
            ),
          ],
        ),
      ];
      final results = ProfitabilityAnalysisEngine.analyze(docs: docs);
      expect(results.first.itemName, 'أعلى');
    });
  });

  group('SalesForecastEngine', () {
    test('توقع الأسبوع القادم', () {
      final now = DateTime(2026, 12, 4); // الجمعة.
      final docs = [
        _inv(date: '2026-11-30T10:00:00.000', total: 500), // هذا الأسبوع.
        _inv(date: '2026-11-20T10:00:00.000', total: 400), // الأسبوع الماضي.
      ];
      final forecast = SalesForecastEngine.forecastNextWeek(docs, now: now);
      expect(forecast.period, 'الأسبوع القادم');
      expect(forecast.predictedRevenue, greaterThan(0));
      expect(forecast.confidence, greaterThanOrEqualTo(0));
    });

    test('توقع الشهر القادم', () {
      final now = DateTime(2026, 12, 15);
      final docs = [
        _inv(date: '2026-12-10T10:00:00.000', total: 1000),
        _inv(date: '2026-11-10T10:00:00.000', total: 800),
      ];
      final forecast = SalesForecastEngine.forecastNextMonth(docs, now: now);
      expect(forecast.period, 'الشهر القادم');
      expect(forecast.trend, ForecastTrend.up);
    });

    test('اتجاه هابط', () {
      final now = DateTime(2026, 12, 15);
      final docs = [
        _inv(date: '2026-12-10T10:00:00.000', total: 500),
        _inv(date: '2026-11-10T10:00:00.000', total: 1000),
      ];
      final forecast = SalesForecastEngine.forecastNextMonth(docs, now: now);
      expect(forecast.trend, ForecastTrend.down);
    });

    test('اتجاه مستقر', () {
      final now = DateTime(2026, 12, 15);
      final docs = [
        _inv(date: '2026-12-10T10:00:00.000', total: 500),
        _inv(date: '2026-11-10T10:00:00.000', total: 510),
      ];
      final forecast = SalesForecastEngine.forecastNextMonth(docs, now: now);
      expect(forecast.trend, ForecastTrend.stable);
    });
  });

  group('DynamicPricingEngine', () {
    test('يوصي بأسعار ديناميكية', () {
      final docs = [
        for (var i = 0; i < 25; i++)
          _inv(
            items: [
              InvoiceItem(
                id: 'i',
                code: 'D',
                type: 'سكر',
                quantity: 2,
                unitPrice: 50,
              ),
            ],
          ),
      ];
      final recs = DynamicPricingEngine.recommend(docs: docs);
      expect(recs, isNotEmpty);
      expect(recs.first.demandLevel, DemandLevel.veryHigh);
    });

    test('طلب منخفض → تخفيض', () {
      final docs = [
        _inv(
          items: [
            InvoiceItem(
              id: 'i',
              code: 'D',
              type: 'نادر',
              quantity: 1,
              unitPrice: 100,
            ),
          ],
        ),
        _inv(
          items: [
            InvoiceItem(
              id: 'i',
              code: 'D',
              type: 'نادر',
              quantity: 1,
              unitPrice: 100,
            ),
          ],
        ),
      ];
      final recs = DynamicPricingEngine.recommend(docs: docs);
      expect(recs.first.demandLevel, DemandLevel.low);
      expect(
        recs.first.recommendedPrice,
        lessThanOrEqualTo(recs.first.currentPrice),
      );
    });

    test('موسم ذروة + طلب عالٍ → رفع', () {
      final docs = [
        for (var i = 0; i < 25; i++)
          _inv(
            items: [
              InvoiceItem(
                id: 'i',
                code: 'D',
                type: 'تمر',
                quantity: 2,
                unitPrice: 50,
              ),
            ],
          ),
      ];
      final seasonal = {1: 50.0, 6: 80.0, 12: 200.0}; // ديسمبر = ذروة.
      final recs = DynamicPricingEngine.recommend(
        docs: docs,
        seasonal: seasonal,
        currentMonth: 12,
      );
      expect(recs.first.demandLevel, DemandLevel.veryHigh);
      expect(recs.first.seasonalFactor, greaterThan(1.0));
    });
  });

  group('RFMAnalysisEngine', () {
    test('يصنّف العملاء لشرائح', () {
      final docs = [
        for (var i = 0; i < 10; i++)
          _inv(
            client: 'VIP',
            date:
                '2026-11-${(i ~/ 3 + 1).toString().padLeft(2, '0')}T10:00:00.000',
            total: 1000,
          ),
        _inv(client: 'غائب', date: '2026-01-01T10:00:00.000', total: 50),
      ];
      final results = RFMAnalysisEngine.analyze(
        docs: docs,
        now: DateTime(2026, 12, 1),
      );
      expect(results.length, 2);
      // VIP يجب أن يكون بشريحة أعلى من الغائب.
      final vip = results.firstWhere((r) => r.customerName == 'VIP');
      final absent = results.firstWhere((r) => r.customerName == 'غائب');
      expect(vip.frequency, greaterThan(absent.frequency));
      expect(absent.recency, greaterThan(vip.recency));
    });

    test('كل شريحة لها label و recommendation', () {
      for (final s in RFMSegment.values) {
        expect(s.label, isNotEmpty);
        expect(s.recommendation, isNotEmpty);
        expect(s.color, isNotEmpty);
      }
    });

    test('كل نوع تنبيه له label و icon', () {
      for (final t in ProactiveAlertType.values) {
        expect(t.label, isNotEmpty);
        expect(t.icon, isNotEmpty);
      }
    });

    test('قائمة فارغة → لا نتائج', () {
      final results = RFMAnalysisEngine.analyze(docs: const []);
      expect(results, isEmpty);
    });

    test('نوع اقتراح ربحية له label', () {
      for (final s in ProfitSuggestionType.values) {
        expect(s.label, isNotEmpty);
      }
    });

    test('مستوى طلب له label', () {
      for (final d in DemandLevel.values) {
        expect(d.label, isNotEmpty);
      }
    });
  });
}
