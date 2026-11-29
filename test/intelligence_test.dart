/// اختبارات وحدة محرك الذكاء v1.3: التطبيع والمطابقة الضبابية،
/// الإحصاء والانحدار، المؤشرات، السلسلة الشهرية والتنبؤ، الشذوذ،
/// الصحة والرؤى، الاقتراحات، والمساعد الذكي.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:fatoora/intelligence/analytics_engine.dart';
import 'package:fatoora/intelligence/anomaly_detector.dart';
import 'package:fatoora/intelligence/assistant_engine.dart';
import 'package:fatoora/intelligence/forecast_engine.dart';
import 'package:fatoora/intelligence/intelligence_engine.dart';
import 'package:fatoora/intelligence/item_classifier.dart';
import 'package:fatoora/intelligence/math_utils.dart';
import 'package:fatoora/intelligence/models.dart';
import 'package:fatoora/intelligence/seasonal_engine.dart';
import 'package:fatoora/intelligence/suggestion_engine.dart';
import 'package:fatoora/intelligence/text_utils.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';

InvoiceItem _it({
  String code = '',
  String type = '',
  double? qty,
  double? price,
}) => InvoiceItem(
  id: InvoiceItem.newId(),
  code: code,
  type: type,
  quantity: qty,
  unitPrice: price,
);

InvoiceDoc _invoice({
  required String number,
  required String dateIso,
  required String client,
  required List<InvoiceItem> items,
  double paid = 0,
}) => InvoiceDoc(
  docNumber: number,
  docType: DocType.invoice,
  dateIso: dateIso,
  clientName: client,
  paidAmount: paid,
  items: items,
);

/// بيانات تجريبية غنية: فواتير أكتوبر مسددة، غير مسددة في نوفمبر،
/// مبلغ شاذ، زوج محتمل التكرار، عرض سعر قديم، وجدول جرد.
final DateTime now = DateTime(2026, 11, 28);

List<InvoiceDoc> sampleDocs() => [
  for (var i = 1; i <= 5; i++)
    _invoice(
      number: 'FTR-000$i',
      dateIso: '2026-10-${10 + i}T12:00:00.000',
      client: 'شركة الأمل',
      items: [_it(type: 'ماء معدني', qty: 2, price: 500)],
      paid: 1000,
    ),
  _invoice(
    number: 'FTR-0006',
    dateIso: '2026-10-20T12:00:00.000',
    client: 'مؤسسة النور',
    items: [_it(type: 'كهرباء', qty: 1, price: 1500)],
  ),
  _invoice(
    number: 'FTR-0007',
    dateIso: '2026-11-05T12:00:00.000',
    client: 'مؤسسة النور',
    items: [_it(type: 'كهرباء', qty: 1, price: 1500)],
  ),
  _invoice(
    number: 'FTR-0008',
    dateIso: '2026-11-06T12:00:00.000',
    client: 'شركة الرياض',
    items: [_it(type: 'كهرباء', qty: 1, price: 1500)],
  ),
  _invoice(
    number: 'FTR-0009',
    dateIso: '2026-11-10T12:00:00.000',
    client: 'شركة الأمل',
    items: [_it(type: 'طاقة شمسية', qty: 10, price: 2000)],
  ),
  _invoice(
    number: 'FTR-0010',
    dateIso: '2026-11-12T12:00:00.000',
    client: 'مؤسسة النور',
    items: [_it(code: 'S-1', type: 'سكر 50كجم', qty: 2, price: 100)],
  ),
  _invoice(
    number: 'FTR-0011',
    dateIso: '2026-11-13T12:00:00.000',
    client: 'مؤسسة النور',
    items: [_it(code: 'S-1', type: 'سكر 50 كجم', qty: 2, price: 100)],
  ),
  InvoiceDoc(
    docNumber: 'QTN-0001',
    docType: DocType.quotation,
    dateIso: '2026-09-01T12:00:00.000',
    clientName: 'شركة الرياض',
    items: [_it(type: 'ضخ ماء', qty: 4, price: 200)],
  ),
  InvoiceDoc(
    docNumber: 'JRD-0001',
    docType: DocType.inventory,
    dateIso: '2026-11-01T12:00:00.000',
    items: [_it(type: 'سكر 50كجم', qty: 12)],
  ),
];

void main() {
  group('تطبيع العربية والمطابقة الضبابية', () {
    test('يوحد الألف والهاء والتشكيل والأرقام', () {
      expect(normalizeArabic('أَحْمَدُ الإِمَام'), 'احمد الامام');
      expect(normalizeArabic('قاطرة ١٢'), 'قاطره 12');
    });

    test('المسافة التحريرية والتشابه', () {
      expect(levenshtein('kitten', 'sitte'), 2);
      expect(stringSimilarity('سكر', 'سكر'), 1.0);
      expect(stringSimilarity('سكر', 'سككر'), greaterThan(0.6));
    });

    test('الدرجة الضبابية تميز المشابه من المختلف', () {
      expect(fuzzyScore('سكر', 'سكر أبيض'), greaterThan(0.7));
      expect(
        fuzzyScore('نور', 'مؤسسة النور للتجارة'),
        greaterThanOrEqualTo(0.7),
      );
      expect(fuzzyScore('طابعة', 'خزانة ملفات'), lessThan(0.3));
      expect(fuzzyScore('', 'سكر'), 0.0);
    });
  });

  group('الدوال الإحصائية والانحدار', () {
    test('المتوسط والانحراف والوسيط', () {
      expect(meanOf([2, 4, 6]), closeTo(4, 0.001));
      expect(stdDevOf([2, 4, 6]), closeTo(2, 0.001));
      expect(stdDevOf([5]), 0);
      expect(medianOf([5, 1, 3]), 3);
    });

    test('الانحدار الخطي على خط تام', () {
      final reg = linearRegression([
        for (var i = 0; i < 5; i++) MapEntry(i.toDouble(), 10.0 + 5 * i),
      ]);
      expect(reg.predict(5), closeTo(35, 0.001));
      expect(reg.r2, greaterThan(0.99));
      expect(linearRegression(const []).slope, 0);
    });

    test('المتوسط المتحرك الموزون يرجح الأحدث', () {
      expect(weightedMovingAverage([10, 20, 30]), closeTo(23.33, 0.01));
    });
  });

  group('المؤشرات الرئيسية', () {
    final kpis = AnalyticsEngine.computeKpis(sampleDocs(), now);

    test('العدادات صحيحة', () {
      expect(kpis.invoicesCount, 11);
      expect(kpis.quotationsCount, 1);
      expect(kpis.inventoriesCount, 1);
      expect(kpis.clientsCount, 3);
      expect(kpis.docsThisMonth, 6);
    });

    test('المبالغ صحيحة', () {
      expect(kpis.revenueTotal, closeTo(29900, 0.01));
      expect(kpis.collected, closeTo(5000, 0.01));
      expect(kpis.outstanding, closeTo(24900, 0.01));
      expect(kpis.collectionRate, closeTo(5000 / 29900, 0.001));
      expect(kpis.overdueCount, 1);
      expect(kpis.overdueAmount, closeTo(1500, 0.01));
    });

    test('النمو الشهري محسوب', () {
      expect(kpis.currentMonthRevenue, closeTo(23400, 0.01));
      expect(kpis.previousMonthRevenue, closeTo(6500, 0.01));
      expect(kpis.momGrowthPct, greaterThan(200));
    });

    test('حالات السداد', () {
      expect(kpis.paidCount, 5);
      expect(kpis.unpaidCount, 6);
      expect(kpis.partialCount, 0);
    });
  });

  group('السلسلة الشهرية والتنبؤ', () {
    test('ستة أشهر مع تجميع صحيح', () {
      final monthly = AnalyticsEngine.monthlySeries(
        sampleDocs().where((d) => d.docType == DocType.invoice).toList(),
        now,
        months: 6,
      );
      expect(monthly.length, 6);
      expect(monthly.first.month, 6);
      expect(monthly.last.revenue, closeTo(23400, 0.01));
      expect(monthly[4].revenue, closeTo(6500, 0.01));
    });

    test('التنبؤ يُبنى ويعطي نطاقاً يحيط بالقيمة', () {
      final monthly = AnalyticsEngine.monthlySeries(
        sampleDocs().where((d) => d.docType == DocType.invoice).toList(),
        now,
        months: 6,
      );
      final f = ForecastEngine.forecast(monthly);
      expect(f, isNotNull);
      expect(f!.nextMonth, 12);
      expect(f.nextYear, 2026);
      expect(f.forecastValue, greaterThan(0));
      expect(f.lower, lessThanOrEqualTo(f.forecastValue));
      expect(f.upper, greaterThanOrEqualTo(f.forecastValue));
      expect(f.confidenceLabel, 'متوسطة');
    });

    test('التنبؤ يعيد null عند غياب أي إيراد', () {
      final f = ForecastEngine.forecast([
        MonthlyPoint(year: 2026, month: 5, revenue: 0, invoices: 0),
        MonthlyPoint(year: 2026, month: 6, revenue: 0, invoices: 0),
      ]);
      expect(f, isNull);
    });
  });

  group('كاشف الشذوذ', () {
    test('يرصد المبلغ الشاذ والزوج المتكرر', () {
      final anomalies = AnomalyDetector.detect(sampleDocs(), now);
      expect(anomalies.any((a) => a.id == 'amount_outlier'), isTrue);
      expect(anomalies.any((a) => a.id == 'possible_duplicates'), isTrue);
    });
  });

  group('مؤشر الصحة والرؤى', () {
    final report = IntelligenceEngine.analyze(sampleDocs(), now: now);

    test('الدرجة ضمن المدى مع القيمة المتوقعة', () {
      final h = report.health!;
      expect(h.score, inInclusiveRange(0, 100));
      expect(h.score, inInclusiveRange(60, 66));
      expect(h.growthPart, 1.0);
    });

    test('الرؤى المتوقعة تظهر مرتبة من الأشد', () {
      final ids = report.insights.map((i) => i.id).toList();
      expect(ids, contains('overdue'));
      expect(ids, contains('low_collection'));
      expect(ids, contains('growth_up'));
      expect(ids, contains('client_concentration'));
      expect(ids, contains('old_quotes'));
      expect(report.insights.first.severity, InsightSeverity.critical);
    });

    test('أعلى العملاء والأصناف', () {
      expect(report.topClients.first.name, 'شركة الأمل');
      expect(report.topClients.first.total, closeTo(25000, 0.01));
      expect(report.topItems, isNotEmpty);
    });
  });

  group('محرك الاقتراحات', () {
    test('يقترح الصنف بسعره الأخير', () {
      final engine = SuggestionEngine.build(sampleDocs());
      final items = engine.suggestItems('سكر', limit: 4);
      expect(items, isNotEmpty);
      expect(items.first.type, 'سكر 50كجم');
      expect(items.first.price, closeTo(100, 0.01));
      expect(engine.suggestItems('', limit: 3), isNotEmpty);
    });

    test('ينبه عند انحراف السعر عن المعتاد', () {
      final engine = SuggestionEngine.build(sampleDocs());
      expect(engine.priceHint('سكر 50كجم', 200), isNotNull);
      expect(engine.priceHint('سكر 50كجم', 110), isNull);
    });

    test('يقترح العميل رغم اختلاف الصياغة', () {
      final engine = SuggestionEngine.build(sampleDocs());
      final clients = engine.suggestClients('نور', limit: 4);
      expect(clients, isNotEmpty);
      expect(clients.first.name, 'مؤسسة النور');
    });
  });

  group('المساعد الذكي', () {
    final report = IntelligenceEngine.analyze(sampleDocs(), now: now);
    final assistant = AssistantEngine(report, sampleDocs(), now: now);

    test('يجيب عن مبيعات الشهر الحالي', () {
      expect(assistant.answer('كم مبيعاتي هذا الشهر؟'), contains('23,400.00'));
    });

    test('يجيب عن مبيعات الشهر الماضي', () {
      expect(assistant.answer('كم مبيعات الشهر الماضي؟'), contains('6,500.00'));
    });

    test('يجيب عن التنبؤ بأسم الشهر القادم', () {
      expect(
        assistant.answer('ما المتوقع للشهر القادم؟'),
        contains('ديسمبر 2026'),
      );
    });

    test('يجيب عن أفضل العملاء والمتبقي والصحة', () {
      expect(assistant.answer('من أفضل عملائي؟'), contains('شركة الأمل'));
      expect(
        assistant.answer('كم المتبقي غير المحصّل؟'),
        contains('24,900.00'),
      );
      expect(assistant.answer('كيف حال نشاطي؟'), contains('/100'));
      expect(assistant.answer('هل توجد تنبيهات مهمة؟'), contains('تنبيه'));
    });

    test('يرد بتعريف عند سؤال غير مفهوم', () {
      expect(assistant.answer('مرحبا'), contains('مساعدك الذكي'));
    });

    test('الضريبة صفر تعطي رسالة واضحة', () {
      expect(assistant.answer('كم ضريبة عندي؟'), contains('لا توجد ضريبة'));
    });

    test('يتعامل مع غياب البيانات بلطف', () {
      final emptyReport = IntelligenceEngine.analyze(const [], now: now);
      final emptyAssistant = AssistantEngine(emptyReport, const [], now: now);
      expect(emptyAssistant.answer('كم مبيعاتي؟'), contains('لا توجد فواتير'));
      expect(emptyReport.kpis.docsCount, 0);
    });
  });

  group('زوايا حادة', () {
    test('مستند واحد ينتج تقريراً كاملاً', () {
      final single = IntelligenceEngine.analyze([
        _invoice(
          number: 'FTR-0001',
          dateIso: '2026-11-01T12:00:00.000',
          client: 'عميل',
          items: [_it(type: 'صنف', qty: 1, price: 100)],
          paid: 100,
        ),
      ], now: now);
      expect(single.health, isNotNull);
      expect(single.forecast, isNotNull);
      expect(single.insights, isNotEmpty);
      expect(single.classification, isNotNull);
      expect(single.weekday, isNotNull);
    });
  });

  // ==================== اختبارات الإصدار 1.4 ====================

  /// بيانات حدّية لتصنيف ABC: إيرادات 5000/2000/1500/800/400/300.
  List<InvoiceDoc> abcBoundaryDocs() {
    const prices = [5000.0, 2000.0, 1500.0, 800.0, 400.0, 300.0];
    return [
      for (var i = 0; i < prices.length; i++)
        _invoice(
          number: 'FTR-000${i + 1}',
          dateIso: '2026-11-0${i + 1}T12:00:00.000',
          client: 'عميل ${i + 1}',
          items: [_it(type: 'صنف ${i + 1}', qty: 1, price: prices[i])],
        ),
    ];
  }

  /// بيانات صنف راكد (آخر بيع 2026-08-01) ونشط.
  List<InvoiceDoc> deadItemDocs() => [
    _invoice(
      number: 'FTR-0001',
      dateIso: '2026-08-01T12:00:00.000',
      client: 'عميل قديم',
      items: [_it(type: 'صنف قديم', qty: 1, price: 500)],
      paid: 500,
    ),
    _invoice(
      number: 'FTR-0002',
      dateIso: '2026-11-20T12:00:00.000',
      client: 'عميل نشط',
      items: [_it(type: 'صنف نشط', qty: 1, price: 500)],
      paid: 500,
    ),
  ];

  /// بيانات مركزة على أيام الخميس (8 فواتير كبيرة) وسبت (2 صغيرتان).
  List<InvoiceDoc> thursdayHeavyDocs() {
    var thursday = DateTime(now.year, now.month, now.day);
    while (thursday.weekday != DateTime.thursday) {
      thursday = thursday.subtract(const Duration(days: 1));
    }
    var saturday = DateTime(now.year, now.month, now.day);
    while (saturday.weekday != DateTime.saturday) {
      saturday = saturday.subtract(const Duration(days: 1));
    }
    return [
      for (var i = 0; i < 8; i++)
        _invoice(
          number: 'FTR-1${i.toString().padLeft(2, '0')}',
          dateIso: thursday.subtract(Duration(days: 7 * i)).toIso8601String(),
          client: 'عميل الخميس',
          items: [_it(type: 'صنف خميس', qty: 1, price: 1000)],
        ),
      for (var i = 0; i < 2; i++)
        _invoice(
          number: 'FTR-2${i.toString().padLeft(2, '0')}',
          dateIso: saturday.subtract(Duration(days: 7 * i)).toIso8601String(),
          client: 'عميل السبت',
          items: [_it(type: 'صنف سبت', qty: 1, price: 100)],
        ),
    ];
  }

  group('تصنيف الأصناف ABC (1.4)', () {
    test('يوزع الفئات على البيانات الحدية: A/A/A/B/B/C', () {
      final c = ItemClassifier.classify(abcBoundaryDocs(), now: now);
      expect(c.total, 6);
      expect(c.countA, 3);
      expect(c.countB, 2);
      expect(c.countC, 1);
      expect(c.shareA, closeTo(0.85, 0.01));
      expect(c.shareB, closeTo(0.12, 0.01));
      expect(c.shareC, closeTo(0.03, 0.01));
      // الترتيب تنازلي حسب الإيراد.
      expect(c.items.first.label, 'صنف 1');
      expect(c.items.last.abc, ItemAbcClass.c);
    });

    test('سرعة الدوران: سريع للمتكرر ومتوسط للنادر', () {
      final c = ItemClassifier.classify(sampleDocs(), now: now);
      final map = {for (final e in c.items) e.label: e};
      // ماء معدني: 5 أسطر في شهر واحد = سريع.
      expect(map['ماء معدني']!.speed, TurnoverSpeed.fast);
      // كهرباء: 3 أسطر في شهرين = متوسط.
      expect(map['كهرباء']!.speed, TurnoverSpeed.medium);
      // سكر 50كجم: سطر واحد في شهر واحد = متوسط.
      expect(map['سكر 50كجم']!.speed, TurnoverSpeed.medium);
    });

    test('يكشف الصنف الراكد بعد 45 يوماً بلا بيع', () {
      final c = ItemClassifier.classify(deadItemDocs(), now: now);
      expect(c.deadLabels, contains('صنف قديم'));
      final map = {for (final e in c.items) e.label: e};
      expect(map['صنف قديم']!.speed, TurnoverSpeed.dead);
      expect(map['صنف نشط']!.speed, isNot(TurnoverSpeed.dead));
    });

    test('أقل من ثلاثة أصناف: الكل فئة A', () {
      final c = ItemClassifier.classify(deadItemDocs(), now: now);
      expect(c.total, 2);
      for (final e in c.items) {
        expect(e.abc, ItemAbcClass.a);
      }
    });

    test('لا فواتير ينتج تقريراً فارغاً', () {
      final c = ItemClassifier.classify(const [], now: now);
      expect(c.isEmpty, isTrue);
    });
  });

  group('النمط الأسبوعي (1.4)', () {
    test('يكتشف تركز الخميس ويمنحه أعلى حصة', () {
      final w = SeasonalEngine.weekdayPattern(thursdayHeavyDocs(), now: now);
      expect(w, isNotNull);
      expect(w!.invoicesCount, 10);
      expect(w.days.length, 7);
      final shares = w.days.fold<double>(0, (s, d) => s + d.share);
      expect(shares, closeTo(1.0, 0.001));
      expect(w.best!.label, 'الخميس');
      expect(w.hasPattern, isTrue);
      expect(w.strengthLabel, 'واضح');
      expect(w.summary, contains('الخميس'));
    });

    test('التوزيع المتوازن لا ينتج نمطاً قوياً', () {
      // 14 فاتورة متساوية موزعة بالتساوي على أيام الأسبوع السبعة.
      final docs = [
        for (var i = 0; i < 14; i++)
          _invoice(
            number: 'FTR-00${i + 1}',
            dateIso: DateTime(2026, 11, 1 + (i % 7)).toIso8601String(),
            client: 'عميل',
            items: [_it(type: 'صنف', qty: 1, price: 500)],
          ),
      ];
      final w = SeasonalEngine.weekdayPattern(docs, now: now);
      expect(w, isNotNull);
      expect(w!.hasPattern, isFalse);
    });

    test('لا فواتير يعيد null', () {
      expect(SeasonalEngine.weekdayPattern(const [], now: now), isNull);
    });

    test('إسقاط أسبوع قادم يحفظ الحصص', () {
      final w = SeasonalEngine.weekdayPattern(thursdayHeavyDocs(), now: now)!;
      final projected = SeasonalEngine.projectWeek(w, 7000);
      expect(projected.length, 7);
      final sum = projected.fold<double>(0, (s, d) => s + d.revenue);
      expect(sum, closeTo(7000, 0.01));
      final thursday = projected.firstWhere((d) => d.label == 'الخميس');
      expect(thursday.revenue, greaterThan(6000));
    });
  });

  group('المساعد التنفيذي — أوامر 1.4', () {
    final report = IntelligenceEngine.analyze(sampleDocs(), now: now);
    final assistant = AssistantEngine(report, sampleDocs(), now: now);

    test('يحول عرض سعر برقم صريح إلى أمر تنفيذي', () {
      final r = assistant.respond('حوّل عرض QTN-0001');
      expect(r.action, isNotNull);
      expect(r.action!.type, AssistantActionType.convertQuote);
      expect(r.action!.docNumber, 'QTN-0001');
      expect(r.text, contains('QTN-0001'));
    });

    test('يقبل الرقم دون أصفار ودون شرطة وبأي حالة', () {
      final r = assistant.respond('حوّل عرض qtn-1');
      expect(r.action!.type, AssistantActionType.convertQuote);
      expect(r.action!.docNumber, 'QTN-0001');
    });

    test('الرقم غير الموجود يعطي بدائل', () {
      final r = assistant.respond('حوّل عرض QTN-0099');
      expect(r.action, isNull);
      expect(r.text, contains('QTN-0001'));
    });

    test('آخر عرض يختار الأحدث', () {
      final r = assistant.respond('حوّل آخر عرض');
      expect(r.action!.type, AssistantActionType.convertQuote);
      expect(r.action!.docNumber, 'QTN-0001');
    });

    test('أمر التقرير الأسبوعي يرفع أمر التصدير', () {
      final r = assistant.respond('صدّر تقرير الذكاء');
      expect(r.action, isNotNull);
      expect(r.action!.type, AssistantActionType.weeklyReport);
      expect(r.text, contains('PDF'));
    });

    test('يرفض وصف تصنيف الإيراد بأنه ربحية', () {
      final r = assistant.respond('ما أصنافي الأكثر ربحية؟');
      expect(r.action, isNull);
      expect(r.text, contains('يعتمد على الإيراد'));
      expect(r.text, isNot(contains('الأكثر ربحية')));
    });

    test('يعرض تصنيف الإيراد ولا يصفه ربحًا ويسرد الراكد والنمط الأسبوعي', () {
      expect(assistant.answer('هل توجد أصناف راكدة؟'), contains('الفئة A'));
      final classes = assistant.answer('تصنيف الأصناف');
      expect(classes, contains('الأعلى إيراداً'));
      expect(classes, isNot(contains('الأكثر ربحية')));
      final wd = assistant.answer('أي يوم أنشط في الأسبوع؟');
      expect(wd, contains('قوة النمط'));
    });

    test('لا عروض يعطي توجهاً واضحاً', () {
      final emptyReport = IntelligenceEngine.analyze(const [], now: now);
      final empty = AssistantEngine(emptyReport, const [], now: now);
      final r = empty.respond('حوّل عرض آخر');
      expect(r.action, isNull);
      expect(r.text, contains('لا توجد عروض'));
    });
  });

  group('رؤى 1.4 والتقرير الكامل', () {
    test('رؤية الراكد تظهر في البيانات المناسبة', () {
      final report = IntelligenceEngine.analyze(deadItemDocs(), now: now);
      final ids = report.insights.map((i) => i.id);
      expect(ids, contains('dead_items'));
    });

    test('رؤية تركّز الصنف تظهر عند تجاوز 50%', () {
      final report = IntelligenceEngine.analyze(sampleDocs(), now: now);
      expect(report.insights.map((i) => i.id), contains('item_concentration'));
    });

    test('رؤية النمط الأسبوعي تظهر في البيانات المركزة', () {
      final report = IntelligenceEngine.analyze(thursdayHeavyDocs(), now: now);
      expect(report.insights.map((i) => i.id), contains('weekday_pattern'));
    });

    test('التقرير الكامل يحمل التصنيف والنمط معاً', () {
      final report = IntelligenceEngine.analyze(sampleDocs(), now: now);
      expect(report.classification, isNotNull);
      // ماء معدني، كهرباء، طاقة شمسية، وصيغتا سكر (بمسافة وبدونها).
      expect(report.classification!.total, 5);
      expect(report.weekday, isNotNull);
      expect(report.weekday!.invoicesCount, 11);
    });
  });
}
