/// اختبارات محركات الذكاء الجديدة في الإصدار 2.3:
/// نقاط العملاء، السلة التسويقية، التسعير، تدقيق الترقيم،
/// والتدفق النقدي المتوقع — وربطها بمحرك الذكاء الموحد.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/bundle_engine.dart';
import 'package:fatoora/intelligence/cashflow_engine.dart';
import 'package:fatoora/intelligence/customer_scoring_engine.dart';
import 'package:fatoora/intelligence/intelligence_engine.dart';
import 'package:fatoora/intelligence/models.dart';
import 'package:fatoora/intelligence/pricing_engine.dart';
import 'package:fatoora/intelligence/sequence_anomaly_engine.dart';
import 'package:fatoora/intelligence/text_utils.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';

InvoiceDoc inv({
  required String number,
  required String client,
  required String dateIso,
  double paid = 0,
  String currency = '',
  DocStatus status = DocStatus.none,
  List<InvoiceItem>? items,
  String? dueDateIso,
}) {
  final doc = InvoiceDoc(
    id: number.hashCode,
    docNumber: number,
    docType: DocType.invoice,
    dateIso: dateIso,
    clientName: client,
    currency: currency,
    paidAmount: paid,
    dueDateIso: dueDateIso,
    docStatus: status,
  );
  if (items != null) {
    doc.items.addAll(items);
  } else {
    // سطر افتراضي: 1 × 1000 حتى يكون للفاتورة إجمالي فعلي.
    doc.items.add(
      InvoiceItem(
        id: 'auto-$number',
        type: 'صنف افتراضي',
        quantity: 1,
        unitPrice: 1000,
      ),
    );
  }
  return doc;
}

void main() {
  group('محرك نقاط العملاء', () {
    test('عميل منتظم السداد يحصل على درجة عالية وفئة وفيع', () {
      final docs = [
        inv(
          number: 'FTR-0001',
          client: 'مؤسسة النور',
          dateIso: '2026-06-01',
          paid: 1000,
        ),
        inv(
          number: 'FTR-0002',
          client: 'مؤسسة النور',
          dateIso: '2026-07-05',
          paid: 1000,
        ),
        inv(
          number: 'FTR-0003',
          client: 'مؤسسة النور',
          dateIso: '2026-08-15',
          paid: 1000,
        ),
        inv(
          number: 'FTR-0004',
          client: 'شركة الأفق',
          dateIso: '2026-07-02',
          paid: 1000,
        ),
      ];
      final report = CustomerScoringEngine.analyze(
        docs,
        now: DateTime(2026, 8, 20),
      );
      expect(report.isEmpty, false);
      final nour = report.customers.firstWhere((c) => c.name == 'مؤسسة النور');
      expect(nour.score, inInclusiveRange(0, 100));
      expect(nour.frequency, 3);
      expect(nour.paidRatio, 1.0);
      expect(nour.tier, CustomerTier.loyal);
      expect(nour.recencyDays != null, true);
      // الأعلى درجة هو الأكثر تفاعلاً وتكراراً.
      expect(report.customers.first.name, 'مؤسسة النور');
    });

    test('عميل متأخر السداد يُصنف عالي المخاطر', () {
      final docs = [
        inv(
          number: 'FTR-0001',
          client: 'مؤسسة متعثرة',
          dateIso: '2026-02-01',
          paid: 0,
          dueDateIso: '2026-03-03',
        ),
        inv(
          number: 'FTR-0002',
          client: 'مؤسسة متعثرة',
          dateIso: '2026-03-01',
          paid: 100,
          dueDateIso: '2026-04-01',
        ),
      ];
      final report = CustomerScoringEngine.analyze(
        docs,
        now: DateTime(2026, 8, 20),
      );
      final risky = report.customers.first;
      expect(risky.tier, CustomerTier.atRisk);
      expect(risky.lateCount, 2);
      expect(report.countAtRisk, 1);
    });

    test('رؤى العملاء تعكس المخاطر والتميز', () {
      final docs = [
        inv(
          number: 'FTR-0001',
          client: 'عميل متأخر',
          dateIso: '2026-02-01',
          dueDateIso: '2026-03-03',
        ),
      ];
      final report = CustomerScoringEngine.analyze(
        docs,
        now: DateTime(2026, 8, 20),
      );
      final insights = CustomerScoringEngine.buildInsights(report);
      expect(insights.any((i) => i.id == 'cs_risk'), true);
    });

    test('تعامل واحد يبقى ضمن فئة الجديد', () {
      final docs = [
        inv(
          number: 'FTR-0001',
          client: 'عميل جديد',
          dateIso: '2026-08-10',
          paid: 100,
        ),
      ];
      final report = CustomerScoringEngine.analyze(
        docs,
        now: DateTime(2026, 8, 20),
      );
      expect(report.customers.first.tier, CustomerTier.newCustomer);
    });
  });

  group('محرك السلة التسويقية', () {
    test('صنفان يظهران معاً في عدة فواتير يُكشفان بريادة فوق واحد', () {
      final docs = [
        inv(
          number: 'FTR-0001',
          client: 'أ',
          dateIso: '2026-07-01',
          items: [
            InvoiceItem(id: 'i1', type: 'شاي', quantity: 1, unitPrice: 20),
            InvoiceItem(id: 'i2', type: 'سكر', quantity: 1, unitPrice: 10),
          ],
        ),
        inv(
          number: 'FTR-0002',
          client: 'ب',
          dateIso: '2026-07-05',
          items: [
            InvoiceItem(id: 'i3', type: 'شاي', quantity: 2, unitPrice: 20),
            InvoiceItem(id: 'i4', type: 'سكر', quantity: 3, unitPrice: 10),
          ],
        ),
        inv(
          number: 'FTR-0003',
          client: 'ج',
          dateIso: '2026-07-09',
          items: [
            InvoiceItem(id: 'i5', type: 'شاي', quantity: 1, unitPrice: 20),
            InvoiceItem(id: 'i6', type: 'سكر', quantity: 1, unitPrice: 10),
          ],
        ),
        inv(
          number: 'FTR-0004',
          client: 'د',
          dateIso: '2026-07-12',
          items: [
            InvoiceItem(id: 'i7', type: 'قهوة', quantity: 1, unitPrice: 40),
          ],
        ),
        inv(
          number: 'FTR-0005',
          client: 'هـ',
          dateIso: '2026-07-15',
          items: [
            InvoiceItem(id: 'i8', type: 'قهوة', quantity: 2, unitPrice: 40),
          ],
        ),
        inv(
          number: 'FTR-0006',
          client: 'و',
          dateIso: '2026-07-18',
          items: [
            InvoiceItem(id: 'i9', type: 'شاي', quantity: 1, unitPrice: 20),
          ],
        ),
        inv(
          number: 'FTR-0007',
          client: 'ز',
          dateIso: '2026-07-21',
          items: [
            InvoiceItem(id: 'i10', type: 'سكر', quantity: 1, unitPrice: 10),
          ],
        ),
        inv(
          number: 'FTR-0008',
          client: 'ح',
          dateIso: '2026-07-24',
          items: [
            InvoiceItem(id: 'i11', type: 'أرز', quantity: 1, unitPrice: 15),
          ],
        ),
        inv(
          number: 'FTR-0009',
          client: 'ط',
          dateIso: '2026-07-27',
          items: [
            InvoiceItem(id: 'i12', type: 'أرز', quantity: 2, unitPrice: 15),
          ],
        ),
        inv(
          number: 'FTR-0010',
          client: 'ي',
          dateIso: '2026-07-30',
          items: [
            InvoiceItem(id: 'i13', type: 'زيت', quantity: 1, unitPrice: 25),
          ],
        ),
      ];
      final pairs = BundleEngine.analyze(docs);
      expect(pairs, isNotEmpty);
      final top = pairs.first;
      expect(
        (top.keyA == normalizeArabic('شاي') &&
                top.keyB == normalizeArabic('سكر')) ||
            (top.keyA == normalizeArabic('سكر') &&
                top.keyB == normalizeArabic('شاي')),
        true,
      );
      expect(top.lift, greaterThan(1.0));
      expect(top.hint, isNotEmpty);
      final insights = BundleEngine.buildInsights(pairs);
      expect(insights.any((i) => i.id == 'bundle_top'), true);
    });

    test('بيانات ناقصة تعيد قائمة فارغة بأمان', () {
      expect(BundleEngine.analyze(<InvoiceDoc>[]), isEmpty);
      final single = inv(
        number: 'FTR-0001',
        client: 'أ',
        dateIso: '2026-07-01',
        items: [InvoiceItem(id: 'i1', type: 'شاي', quantity: 1, unitPrice: 20)],
      );
      expect(BundleEngine.analyze([single]), isEmpty);
    });
  });

  group('محرك التسعير الذكي', () {
    test('سعر أخير أدنى من المتوسط بأكثر من 15% يعطي تنبيه انخفاض', () {
      final docs = [
        inv(
          number: 'FTR-0001',
          client: 'أ',
          dateIso: '2026-07-01',
          items: [
            InvoiceItem(id: 'i1', type: 'أرز', quantity: 1, unitPrice: 100),
          ],
        ),
        inv(
          number: 'FTR-0002',
          client: 'ب',
          dateIso: '2026-07-05',
          items: [
            InvoiceItem(id: 'i2', type: 'أرز', quantity: 2, unitPrice: 100),
          ],
        ),
        inv(
          number: 'FTR-0003',
          client: 'ج',
          dateIso: '2026-07-10',
          items: [
            InvoiceItem(id: 'i3', type: 'أرز', quantity: 1, unitPrice: 78),
          ],
        ),
      ];
      final report = PricingEngine.analyze(docs);
      expect(report.isEmpty, false);
      final item = report.items.first;
      expect(item.key, normalizeArabic('أرز'));
      expect(item.action, PriceAction.underPriced);
      expect(item.avgPrice, closeTo(92.67, 0.5));
      expect(item.hint, contains('أدنى'));
      final insights = PricingEngine.buildInsights(report);
      expect(insights, isNotEmpty);
    });

    test('سعر ثابت يعطي حالة مستقر دون تنبيه', () {
      final docs = [
        inv(
          number: 'FTR-0001',
          client: 'أ',
          dateIso: '2026-07-01',
          items: [
            InvoiceItem(id: 'i1', type: 'سكر', quantity: 1, unitPrice: 10),
          ],
        ),
        inv(
          number: 'FTR-0002',
          client: 'ب',
          dateIso: '2026-07-05',
          items: [
            InvoiceItem(id: 'i2', type: 'سكر', quantity: 5, unitPrice: 10),
          ],
        ),
      ];
      final report = PricingEngine.analyze(docs);
      expect(report.items.first.action, PriceAction.stable);
      expect(report.hasAlerts, false);
    });
  });

  group('محرك تدقيق الترقيم', () {
    test('فجوة في تسلسل الفواتير تُكشف', () {
      final docs = [
        inv(number: 'FTR-0001', client: 'أ', dateIso: '2026-07-01'),
        inv(number: 'FTR-0002', client: 'ب', dateIso: '2026-07-02'),
        inv(number: 'FTR-0004', client: 'ج', dateIso: '2026-07-03'),
      ];
      final gaps = SequenceAnomalyEngine.detect(docs);
      expect(gaps, isNotEmpty);
      final ftr = gaps.firstWhere((g) => g.prefix == 'FTR');
      expect(ftr.missing, [3]);
      expect(ftr.maxSeen, 4);
      expect(ftr.hint, contains('مفقود'));
    });

    test('رقم مكرر يُكشف', () {
      final docs = [
        inv(number: 'FTR-0001', client: 'أ', dateIso: '2026-07-01'),
        inv(number: 'FTR-0001', client: 'ب', dateIso: '2026-07-02'),
        inv(number: 'FTR-0002', client: 'ج', dateIso: '2026-07-03'),
      ];
      final gaps = SequenceAnomalyEngine.detect(docs);
      final ftr = gaps.firstWhere((g) => g.prefix == 'FTR');
      expect(ftr.duplicates, [1]);
      final insights = SequenceAnomalyEngine.buildInsights(gaps);
      expect(insights.any((i) => i.severity == InsightSeverity.critical), true);
    });

    test('تسلسل سليم لا يعطي ملاحظات', () {
      final docs = [
        inv(number: 'FTR-0001', client: 'أ', dateIso: '2026-07-01'),
        inv(number: 'FTR-0002', client: 'ب', dateIso: '2026-07-02'),
      ];
      expect(SequenceAnomalyEngine.detect(docs), isEmpty);
    });
  });

  group('محرك التدفق النقدي', () {
    test('مستحق خلال أيام يدخل الأسبوع المناسب باحتمال 85%', () {
      final docs = [
        inv(
          number: 'FTR-0001',
          client: 'أ',
          dateIso: '2026-08-10',
          currency: 'ر.س',
          dueDateIso: '2026-08-25',
        ),
      ];
      final f = CashFlowEngine.forecast(docs, now: DateTime(2026, 8, 20));
      expect(f.isEmpty, false);
      expect(f.openCount, 1);
      // المستحق بعد 5 أيام يقع في الأسبوع الأول.
      expect(f.weeks[0].expectedByCurrency['ر.س'], closeTo(1000 * 0.85, 0.01));
      expect(f.expectedByCurrency['ر.س'], closeTo(850, 0.01));
      // العملات لا تختلط.
      expect(f.currenciesSorted, ['ر.س']);
    });

    test('دين عالق فوق 90 يوماً يخرج من التوقع إلى العالق', () {
      final docs = [
        inv(
          number: 'FTR-0002',
          client: 'ب',
          dateIso: '2026-03-01',
          currency: 'ر.س',
          dueDateIso: '2026-04-01',
        ),
      ];
      final f = CashFlowEngine.forecast(docs, now: DateTime(2026, 8, 20));
      expect(f.expectedByCurrency['ر.س'] ?? 0, 0);
      expect(f.atRiskByCurrency['ر.س'], closeTo(1000, 0.01));
      final insights = CashFlowEngine.buildInsights(f);
      expect(insights.any((i) => i.id == 'cashflow_risk_ر.س'), true);
    });

    test('عملتان مختلفتان لا تُجمعان أبداً', () {
      final docs = [
        inv(
          number: 'FTR-0001',
          client: 'أ',
          dateIso: '2026-08-10',
          currency: 'ر.س',
          dueDateIso: '2026-08-22',
        ),
        inv(
          number: 'FTR-0003',
          client: 'ج',
          dateIso: '2026-08-11',
          currency: '\$',
          dueDateIso: '2026-08-23',
          items: [
            InvoiceItem(
              id: 'i500',
              type: 'صنف دولار',
              quantity: 1,
              unitPrice: 500,
            ),
          ],
        ),
      ];
      final f = CashFlowEngine.forecast(docs, now: DateTime(2026, 8, 20));
      expect(f.expectedByCurrency.length, 2);
      expect(f.currenciesSorted.length, 2);
      final totalInFirstWeek = f.weeks[0].expectedByCurrency.values
          .fold<double>(0, (a, b) => a + b);
      expect(totalInFirstWeek, closeTo(1000 * 0.85 + 500 * 0.85, 0.01));
    });
  });

  group('التكامل: محرك الذكاء الموحد', () {
    test('التقرير يحمل كل الأقسام الجديدة والرؤى تُدمج بلا تكرار', () {
      InvoiceDoc line(
        String number,
        String client,
        String dateIso,
        List<InvoiceItem> items,
      ) {
        final d = inv(number: number, client: client, dateIso: dateIso);
        d.items
          ..clear()
          ..addAll(items);
        return d;
      }

      final docs = [
        line('FTR-0001', 'مؤسسة النور', '2026-07-01', [
          InvoiceItem(id: 'i1', type: 'شاي', quantity: 1, unitPrice: 100),
          InvoiceItem(id: 'i2', type: 'سكر', quantity: 1, unitPrice: 15),
        ])..paidAmount = 115,
        line('FTR-0003', 'شركة الأفق', '2026-07-05', [
          InvoiceItem(id: 'i3', type: 'شاي', quantity: 2, unitPrice: 100),
          InvoiceItem(id: 'i4', type: 'سكر', quantity: 3, unitPrice: 15),
        ]),
        line('FTR-0005', 'مؤسسة النور', '2026-07-12', [
          InvoiceItem(id: 'i5', type: 'شاي', quantity: 2, unitPrice: 100),
        ])..paidAmount = 200,
        line('FTR-0006', 'شركة الأفق', '2026-07-16', [
          InvoiceItem(id: 'i6', type: 'سكر', quantity: 1, unitPrice: 15),
        ]),
        line('FTR-0007', 'شركة الأفق', '2026-07-20', [
          InvoiceItem(id: 'i7', type: 'شاي', quantity: 1, unitPrice: 100),
          InvoiceItem(id: 'i8', type: 'سكر', quantity: 2, unitPrice: 15),
        ]),
        line('FTR-0009', 'مؤسسة النور', '2026-07-28', [
          InvoiceItem(id: 'i9', type: 'تمر', quantity: 1, unitPrice: 12),
        ]),
        line('FTR-0010', 'شركة الأفق', '2026-08-01', [
          InvoiceItem(id: 'i10', type: 'قهوة', quantity: 1, unitPrice: 40),
        ]),
      ];
      final report = IntelligenceEngine.analyze(
        docs,
        now: DateTime(2026, 8, 20),
      );
      expect(report.customers, isNotNull);
      expect(report.customers!.customers.length, 2);
      expect(report.pricing, isNotNull);
      // شاي وسكر يظهران معاً في ثلاث من سبع فواتير → ارتباط حقيقي.
      expect(report.bundles, isNotNull);
      expect(report.bundles!, isNotEmpty);
      expect(report.cashflow, isNotNull);
      // FTR-2 و FTR-4 و FTR-8 مفقودة ضمن 1..9.
      expect(report.sequenceIssues, isNotNull);

      // الرؤى بلا معرفات مكررة.
      final ids = <String>{};
      for (final i in report.insights) {
        expect(ids.contains(i.id), false, reason: 'معرف مكرر: ${i.id}');
        ids.add(i.id);
      }
    });
  });
}
