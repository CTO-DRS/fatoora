/// اختبارات المرحلة 2 — التنظيف المعماري.
///
/// تغطي: توحيد مجال التسعير (نقل محرك التسعير الديناميكي إلى
/// `pricing_engine.dart`)، تجزئة العملة الموحدة على كل تجميعات الذكاء
/// التجاري (RFM، توصيات العملاء، شذوذ الأسعار، الأنماط الموسمية،
/// التوقعات، التسعير الديناميكي)، قيود FK المنطقية على كتابة القيود
/// المزدوجة (الحسابات ومراكز التكلفة)، وأخطاء الحفظ في سجل الأعطال
/// عبر خطاف [DbHelper.writeFailureLogger].
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/accounting/double_entry.dart';
import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/diagnostics/crash_log_engine.dart';
import 'package:fatoora/intelligence/advanced_business_intelligence_engine.dart';
import 'package:fatoora/intelligence/business_intelligence_engine.dart';
import 'package:fatoora/intelligence/currency_partition.dart';
import 'package:fatoora/intelligence/pricing_engine.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

InvoiceDoc _doc({
  required String number,
  required String client,
  String currency = '',
  required double qty,
  required double price,
  String item = 'صنف',
  String dateIso = '2026-11-25',
  DocType type = DocType.invoice,
}) {
  return InvoiceDoc(
    docNumber: number,
    docType: type,
    dateIso: dateIso,
    clientName: client,
    currency: currency,
    vatRate: 15,
    items: [
      InvoiceItem(
        id: InvoiceItem.newId(),
        type: item,
        quantity: qty,
        unitPrice: price,
      ),
    ],
  );
}

/// إجمالي مستند اختباري: كمية × سعر × 1.15 (ضريبة 15%).
double _grand(double qty, double price) => qty * price * 1.15;

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  var dbSeq = 0;

  /// قاعدة معزولة لكل اختبار بمسار فريد.
  Future<DbHelper> freshDb() async {
    dbSeq++;
    final path =
        '${Directory.systemTemp.path}/fatoora_phase2_${dbSeq}_'
        '${DateTime.now().microsecondsSinceEpoch}.db';
    return DbHelper.openForTesting(path: path);
  }

  tearDown(() {
    DbHelper.writeFailureLogger = null;
    DbHelper.activeStoreId = 'default';
  });

  group('تجزئة العملة — المساعد الموحد', () {
    test('يوزع المستندات على عملات مستقلة والفارغة مجموعة خاصة بها', () {
      final docs = [
        _doc(number: 'a', client: 'x', currency: 'SAR', qty: 1, price: 1),
        _doc(number: 'b', client: 'x', currency: 'SAR', qty: 1, price: 1),
        _doc(number: 'c', client: 'x', currency: 'USD', qty: 1, price: 1),
        _doc(number: 'd', client: 'x', currency: '', qty: 1, price: 1),
        // فراغات حول العملة تُطبع إلى المجموعة نفسها.
        _doc(number: 'e', client: 'x', currency: ' SAR ', qty: 1, price: 1),
      ];
      final parts = partitionByCurrency(docs);
      expect(parts.keys.toSet(), {'SAR', 'USD', ''});
      expect(parts['SAR']!.length, 3);
      expect(parts['USD']!.length, 1);
      expect(parts['']!.length, 1);
    });

    test('currencyLabel يضيف فاصلة للعملة المسماة ولا شيء للفارغة', () {
      expect(currencyLabel('SAR'), ' SAR');
      expect(currencyLabel(''), '');
      expect(currencyLabel('  '), '');
    });

    test('dominantCurrency يختار أكثر عملة فواتير بيع فعلياً', () {
      final docs = [
        _doc(number: 'a', client: 'x', currency: 'SAR', qty: 1, price: 1),
        _doc(number: 'b', client: 'x', currency: 'SAR', qty: 1, price: 1),
        _doc(
          number: 'c',
          client: 'x',
          currency: 'USD',
          qty: 1,
          price: 1,
          // مسودة لا تُحسب في السيادة.
        ),
      ];
      docs[2].isDraft = true;
      expect(dominantCurrency(docs), 'SAR');
      expect(dominantCurrency(const []), '');
    });
  });

  group('RFM — تجزئة العملة (المخاطرة 21)', () {
    test('العميل بعملتين له سطران مستقلان والمبالغ لا تُجمع بينهما', () {
      final now = DateTime(2026, 12, 1);
      final docs = [
        // فاطمة بـ SAR: 3 فواتير بمبلغ 115 لكل واحدة.
        _doc(
          number: 's1',
          client: 'فاطمة',
          currency: 'SAR',
          qty: 1,
          price: 100,
        ),
        _doc(
          number: 's2',
          client: 'فاطمة',
          currency: 'SAR',
          qty: 1,
          price: 100,
        ),
        _doc(
          number: 's3',
          client: 'فاطمة',
          currency: 'SAR',
          qty: 1,
          price: 100,
        ),
        // فاطمة بـ USD: فاتورة واحدة بمبلغ 575.
        _doc(
          number: 'u1',
          client: 'فاطمة',
          currency: 'USD',
          qty: 1,
          price: 500,
        ),
      ];
      final rows = RFMAnalysisEngine.analyze(docs: docs, now: now);

      final sar = rows.where((r) => r.currency == 'SAR').toList();
      final usd = rows.where((r) => r.currency == 'USD').toList();
      expect(sar.length, 1);
      expect(usd.length, 1);
      expect(sar.first.customerName, 'فاطمة');
      expect(usd.first.customerName, 'فاطمة');
      // داخل SAR: 3 × 115 = 345 — لا خلط مع USD.
      expect(sar.first.monetary, closeTo(345.0, 0.01));
      // داخل USD: 575 — لو خُلطت العملتان لصار 920.
      expect(usd.first.monetary, closeTo(575.0, 0.01));
      expect(usd.first.frequency, 1);
      expect(sar.first.frequency, 3);
    });

    test('مستند بلا عملة مسماة يبقى في مجموعته المستقلة', () {
      final now = DateTime(2026, 12, 1);
      final docs = [
        _doc(number: 'o1', client: 'خالد', currency: '', qty: 2, price: 50),
      ];
      final rows = RFMAnalysisEngine.analyze(docs: docs, now: now);
      expect(rows.single.currency, '');
      expect(rows.single.monetary, closeTo(_grand(2, 50), 0.01));
    });
  });

  group('توصيات العملاء — تجزئة العملة', () {
    test('عتبة VIP تعمل داخل العملة نفسها لا عبر مجموعات مختلطة', () {
      final now = DateTime(2026, 12, 1);
      final docs = [
        // سالم بـ SAR: 12 فاتورة × 1000 → إجمالي 13,800 داخل SAR → VIP.
        for (var i = 0; i < 12; i++)
          _doc(
            number: 'sar_$i',
            client: 'سالم',
            currency: 'SAR',
            qty: 1,
            price: 1000,
          ),
        // سالم بـ USD: فاتورتان × 9000 → إجمالي 20,700 لكن عدد الفواتير
        // 2 فقط → ليس VIP داخل USD. لو خُلطت العملتان لصار VIP خطأً.
        _doc(
          number: 'usd_1',
          client: 'سالم',
          currency: 'USD',
          qty: 1,
          price: 9000,
        ),
        _doc(
          number: 'usd_2',
          client: 'سالم',
          currency: 'USD',
          qty: 1,
          price: 9000,
        ),
      ];
      final recs = BusinessIntelligenceEngine.recommendCustomers(
        docs: docs,
        now: now,
      );

      final sar = recs.singleWhere((r) => r.currency == 'SAR');
      final usd = recs.singleWhere((r) => r.currency == 'USD');
      expect(sar.recommendation, 'عميل VIP — عروض خاصة.');
      // داخل USD: فاتورتان فقط → عميل جديد.
      expect(usd.recommendation, 'عميل جديد — اتبع به.');
      expect(sar.totalPurchases, closeTo(_grand(12, 1000), 0.01));
      expect(usd.totalPurchases, closeTo(_grand(2, 9000), 0.01));
    });
  });

  group('شذوذ الأسعار — تجزئة العملة', () {
    test('أسعار عملات مختلفة لا تُقارن أبداً فلا شذوذ زائف', () {
      final docs = [
        // 'قهوة' بـ SAR ثلاث مرات بسعر واحد.
        _doc(
          number: '1',
          client: 'أ',
          currency: 'SAR',
          qty: 1,
          price: 100,
          item: 'قهوة',
        ),
        _doc(
          number: '2',
          client: 'أ',
          currency: 'SAR',
          qty: 1,
          price: 100,
          item: 'قهوة',
        ),
        _doc(
          number: '3',
          client: 'أ',
          currency: 'SAR',
          qty: 1,
          price: 100,
          item: 'قهوة',
        ),
        // 'قهوة' بـ USD مرة واحدة بسعر مختلف كلياً — عملة أخرى.
        _doc(
          number: '4',
          client: 'أ',
          currency: 'USD',
          qty: 1,
          price: 900,
          item: 'قهوة',
        ),
      ];
      final anomalies = BusinessIntelligenceEngine.detectPriceAnomalies(
        docs: docs,
      );
      // داخل SAR: 3 أسعار متطابقة → لا شذوذ. داخل USD: سعر واحد →
      // لا مقارنة. لو خُلطت العملات لظهر شذوذ زائف (900 مقابل متوسط 300).
      expect(anomalies, isEmpty);
    });

    test('الشذوذ الحقيقي داخل عملة واحدة يحمل عملته', () {
      final docs = [
        _doc(
          number: '1',
          client: 'أ',
          currency: 'SAR',
          qty: 1,
          price: 100,
          item: 'قهوة',
        ),
        _doc(
          number: '2',
          client: 'أ',
          currency: 'SAR',
          qty: 1,
          price: 100,
          item: 'قهوة',
        ),
        _doc(
          number: '3',
          client: 'أ',
          currency: 'SAR',
          qty: 1,
          price: 200,
          item: 'قهوة',
        ),
      ];
      final anomalies = BusinessIntelligenceEngine.detectPriceAnomalies(
        docs: docs,
      );
      expect(anomalies, isNotEmpty);
      for (final a in anomalies) {
        expect(a.currency, 'SAR');
        expect(a.currencySuffix, ' SAR');
      }
    });
  });

  group('الأنماط الموسمية — لكل عملة', () {
    test('خريطة لكل عملة والواجهة التراثية تعيد العملة المسيطرة', () {
      final docs = [
        _doc(
          number: '1',
          client: 'أ',
          currency: 'SAR',
          qty: 1,
          price: 1000,
          dateIso: '2026-01-15',
        ),
        _doc(
          number: '2',
          client: 'أ',
          currency: 'USD',
          qty: 1,
          price: 500,
          dateIso: '2026-02-15',
        ),
        _doc(
          number: '3',
          client: 'أ',
          currency: 'USD',
          qty: 1,
          price: 700,
          dateIso: '2026-02-20',
        ),
      ];
      final byCur = BusinessIntelligenceEngine.detectSeasonalPatternsByCurrency(
        docs,
      );
      expect(byCur.keys.toSet(), {'SAR', 'USD'});
      // داخل SAR: يناير وحده بمتوسط 1150.
      expect(byCur['SAR']![1], closeTo(1150.0, 0.01));
      // داخل USD: فبراير وحده بمتوسط (575 + 805) / 2 = 690 — المتوسط
      // لا المجموع، لو خُلطت العملات لحُسب متوسط على 3 مستندات.
      expect(byCur['USD']![2], closeTo(690.0, 0.01));
      // الواجهة التراثية: USD فيها فاتورتا بيع → المسيطرة.
      final legacy = BusinessIntelligenceEngine.detectSeasonalPatterns(docs);
      expect(legacy[2], closeTo(690.0, 0.01));
    });

    test('قائمة فارغة تعيد خرائط فارغة', () {
      expect(
        BusinessIntelligenceEngine.detectSeasonalPatternsByCurrency(const []),
        isEmpty,
      );
      expect(
        BusinessIntelligenceEngine.detectSeasonalPatterns(const []),
        isEmpty,
      );
    });
  });

  group('التوقعات — لكل عملة', () {
    test('توقع لكل عملة على حدة والواجهة القديمة تعيد المسيطرة', () {
      final now = DateTime(2026, 12, 5, 12);
      final docs = [
        // SAR: فاتورة هذا الشهر.
        _doc(
          number: '1',
          client: 'أ',
          currency: 'SAR',
          qty: 1,
          price: 1000,
          dateIso: '2026-12-01',
        ),
        // USD: فاتورتا هذا الشهر — السيادة.
        _doc(
          number: '2',
          client: 'أ',
          currency: 'USD',
          qty: 1,
          price: 100,
          dateIso: '2026-12-02',
        ),
        _doc(
          number: '3',
          client: 'أ',
          currency: 'USD',
          qty: 1,
          price: 300,
          dateIso: '2026-12-03',
        ),
      ];
      final byCur = SalesForecastEngine.forecastNextMonthByCurrency(
        docs,
        now: now,
      );
      expect(byCur.keys.toSet(), {'SAR', 'USD'});
      expect(byCur['SAR']!.currency, 'SAR');
      expect(byCur['USD']!.currency, 'USD');
      // داخل USD: بلا فترة سابقة معامل التغير 1.0 → التوقع ضعف الإيراد
      // الحالي (575 + 805 = 1380 → 2760) — نفس المعادلة داخل العملة.
      expect(
        byCur['USD']!.predictedRevenue,
        closeTo((_grand(1, 100) + _grand(1, 300)) * 2, 0.01),
      );

      final legacy = SalesForecastEngine.forecastNextMonth(docs, now: now);
      // العملة المسيطرة بعدد فواتير البيع هي USD.
      expect(legacy.currency, 'USD');
      expect(legacy.predictedRevenue, byCur['USD']!.predictedRevenue);
    });
  });

  group('التسعير الديناميكي — توحيد المجال وتجزئة العملة', () {
    test('التوصيات مستقلة لكل عملة والأسعار لا تُخلط', () {
      final docs = [
        // 'تمر' مبيع 20 مرة بـ SAR بسعر 10.
        for (var i = 0; i < 20; i++)
          _doc(
            number: 'sar_$i',
            client: 'أ',
            currency: 'SAR',
            qty: 1,
            price: 10,
            item: 'تمر',
          ),
        // 'تمر' مبيع مرتين بـ USD بسعر 40.
        _doc(
          number: 'u1',
          client: 'أ',
          currency: 'USD',
          qty: 1,
          price: 40,
          item: 'تمر',
        ),
        _doc(
          number: 'u2',
          client: 'أ',
          currency: 'USD',
          qty: 1,
          price: 44,
          item: 'تمر',
        ),
      ];
      final recs = DynamicPricingEngine.recommend(docs: docs);

      final sarRecs = recs.where((r) => r.currency == 'SAR').toList();
      final usdRecs = recs.where((r) => r.currency == 'USD').toList();
      expect(sarRecs.length, 1);
      expect(usdRecs.length, 1);
      // داخل SAR: 20 عملية بيع → طلب مرتفع جداً.
      expect(sarRecs.first.demandLevel, DemandLevel.veryHigh);
      expect(sarRecs.first.currentPrice, closeTo(10.0, 0.001));
      // داخل USD: عمليتان فقط → طلب منخفض، وسعره الحالي 42 (متوسط USD)
      // لا متوسط مختلط.
      expect(usdRecs.first.demandLevel, DemandLevel.low);
      expect(usdRecs.first.currentPrice, closeTo(42.0, 0.001));
    });

    test('الخريطة الموسمية الممررة تُطبق على كل مجموعة عملة (توافق تراثي)', () {
      final docs = [
        for (var i = 0; i < 20; i++)
          _doc(
            number: 'sar_$i',
            client: 'أ',
            currency: 'SAR',
            qty: 1,
            price: 10,
            item: 'تمر',
            dateIso:
                '2026-06-${(i % 28) + 1 < 10 ? '0' : ''}'
                '${(i % 28) + 1}',
          ),
        for (var i = 0; i < 20; i++)
          _doc(
            number: 'usd_$i',
            client: 'أ',
            currency: 'USD',
            qty: 1,
            price: 40,
            item: 'تمر',
            dateIso:
                '2026-06-${(i % 28) + 1 < 10 ? '0' : ''}'
                '${(i % 28) + 1}',
          ),
      ];
      // يونيو هو الشهر الحالي في الاختبار — قيمة موسمية أعلى من المتوسط
      // ترفع السعر داخل كل مجموعة عملة على حدة.
      final recs = DynamicPricingEngine.recommend(
        docs: docs,
        seasonal: {5: 1.0, 6: 1.5, 7: 1.0},
        currentMonth: 6,
      );
      expect(recs.where((r) => r.currency == 'SAR'), isNotEmpty);
      expect(recs.where((r) => r.currency == 'USD'), isNotEmpty);
      for (final r in recs) {
        expect(r.seasonalFactor, greaterThan(1.0));
      }
    });

    test('الموسمية الداخلية تُستنتج من مستندات العملة نفسها فقط', () {
      final docs = [
        // SAR: مايو 100 فاتورة بمبلغ 115، يونيو فاتورة بمبلغ 2300.
        _doc(
          number: 'm1',
          client: 'أ',
          currency: 'SAR',
          qty: 1,
          price: 100,
          dateIso: '2026-05-10',
        ),
        _doc(
          number: 'j1',
          client: 'أ',
          currency: 'SAR',
          qty: 1,
          price: 2000,
          dateIso: '2026-06-10',
        ),
        // USD: مستند واحد فقط — لا موسمية قابلة للقياس → معامل 1.0.
        _doc(
          number: 'u1',
          client: 'أ',
          currency: 'USD',
          qty: 1,
          price: 50,
          dateIso: '2026-06-10',
        ),
      ];
      final recs = DynamicPricingEngine.recommend(docs: docs, currentMonth: 6);
      final usd = recs.where((r) => r.currency == 'USD').toList();
      for (final r in usd) {
        expect(r.seasonalFactor, 1.0);
      }
    });

    test('النوعان موحّدان في موديول التسعير الواحد', () {
      // محرك التحليل التاريخي ومحرك التسعير الديناميكي كلاهما من
      // pricing_engine.dart (استيراد أعلى الملف) — مجال التسعير
      // بموديول واحد يعاد تصديره من ملف BI المتقدم للتوافق.
      expect(PricingEngine, isNotNull);
      expect(DynamicPricingEngine, isNotNull);
    });
  });

  group('قيود FK المنطقية — كتابة القيود المزدوجة', () {
    test('قيد يحيل حساباً غير موجود يُرفض ولا يُدرج شيء', () async {
      final db = await freshDb();
      final entry = BalancedEntry(
        dateIso: '2026-12-01',
        currency: 'SAR',
        sourceType: 'manual',
        sourceId: null,
        entryGroup: 'grp_fk_1',
        description: 'قيد اختبار',
        lines: [
          const JournalLine(account: 'account_not_exists', debit: 100),
          const JournalLine(account: 'cash', credit: 100),
        ],
      );
      await expectLater(
        db.postBalancedEntry(entry),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('حسابات الدليل'),
          ),
        ),
      );
      final raw = await (await db.database).query('journal');
      expect(raw, isEmpty);
    });

    test('قيد يحيل مركز تكلفة غير موجود يُرفض برسالة صريحة', () async {
      final db = await freshDb();
      final entry = BalancedEntry(
        dateIso: '2026-12-01',
        currency: 'SAR',
        sourceType: 'manual',
        sourceId: null,
        entryGroup: 'grp_fk_2',
        description: 'قيد اختبار',
        lines: [
          const JournalLine(
            account: 'expenses',
            debit: 100,
            costCenterId: 9999,
          ),
          const JournalLine(account: 'cash', credit: 100),
        ],
      );
      await expectLater(
        db.postBalancedEntry(entry),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('مراكز التكلفة'),
          ),
        ),
      );
      final raw = await (await db.database).query('journal');
      expect(raw, isEmpty);
    });

    test('قيد سليم بحسابات نظامية ومركز تكلفة موجود يُقبل', () async {
      final db = await freshDb();
      await db.addCostCenter(code: '1', name: 'تشغيل');
      final rows = await (await db.database).query('cost_centers');
      expect(rows, isNotEmpty);
      final ccId = rows.first['id'] as int;

      final entry = BalancedEntry(
        dateIso: '2026-12-01',
        currency: 'SAR',
        sourceType: 'manual',
        sourceId: null,
        entryGroup: 'grp_fk_3',
        description: 'قيد سليم',
        lines: [
          JournalLine(account: 'expenses', debit: 100, costCenterId: ccId),
          const JournalLine(account: 'cash', credit: 100),
        ],
      );
      await db.postBalancedEntry(entry);
      final journal = await (await db.database).query('journal');
      expect(journal, isNotEmpty);
    });
  });

  group('أخطاء الحفظ في سجل الأعطال — خطاف writeFailureLogger', () {
    test(
      'فشل الكتابة يستدعي الخطاف بالخطأ والمكدس ثم يعيد رمي الخطأ',
      () async {
        final db = DbHelper.forStub();
        final captured = <Object>[];
        final stacks = <StackTrace?>[];
        DbHelper.writeFailureLogger = (error, stack) async {
          captured.add(error);
          stacks.add(stack);
        };

        await expectLater(
          db.guardWrite(() async => throw StateError('فشل حفظ تجريبي')),
          throwsStateError,
        );
        expect(captured.length, 1);
        expect(captured.single, isA<StateError>());
        expect(stacks.single, isNotNull);
      },
    );

    test('فشل التسجيل نفسه لا يغطي الخطأ الأصلي', () async {
      final db = DbHelper.forStub();
      DbHelper.writeFailureLogger = (error, stack) async {
        throw Exception('تتبع الأعطال تعطل');
      };
      await expectLater(
        db.guardWrite(() async => throw StateError('الخطأ الأصلي')),
        throwsA(
          isA<StateError>().having((e) => e.message, 'message', 'الخطأ الأصلي'),
        ),
      );
    });

    test('الخطاف null افتراضياً — لا تسجيل ولا أثر', () async {
      final db = DbHelper.forStub();
      expect(DbHelper.writeFailureLogger, isNull);
      await expectLater(
        db.guardWrite(() async => throw StateError('بلا خطاف')),
        throwsStateError,
      );
      expect(DbHelper.writeFailureLogger, isNull);
    });

    test('نجاح الكتابة لا يستدعي الخطاف', () async {
      final db = DbHelper.forStub();
      var calls = 0;
      DbHelper.writeFailureLogger = (error, stack) async {
        calls++;
      };
      final result = await db.guardWrite(() async => 'تم');
      expect(result, 'تم');
      expect(calls, 0);
    });

    test('مصدر databaseWrite له تسمية عربية ويُحوَّل من التخزين', () {
      expect(CrashSource.databaseWrite.label, 'فشل حفظ (قاعدة البيانات)');
      expect(CrashSource.databaseWrite.storage, 'databaseWrite');
      expect(parseCrashSource('databaseWrite'), CrashSource.databaseWrite);
      // القيمة القديمة غير المعروفة تبقى تتساقط بأمان على platformError.
      expect(parseCrashSource('legacy_unknown'), CrashSource.platformError);
    });
  });
}
