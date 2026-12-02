/// اختبارات تكاملية: ربط الكوبونات والولاء بإتمام البيع فعلياً (مراجعة 6635084).
///
/// يُثبت أنّ:
/// - applyCouponAtCheckout يزيد used_count ذرياً ويفرض max_uses.
/// - redeemLoyaltyPoints يمرّ عبر LoyaltyEngine.redeem ويمنع الرصيد السالب.
/// - earnLoyaltyFromInvoice يكتسب النقاط من الفواتير المدفوعة فقط.
/// - addLoyaltyPoints يرفض التخفيض الذي يسبب رصيداً سالباً.
library;

import 'package:fatoora/commerce/coupon_engine.dart';
import 'package:fatoora/commerce/loyalty_engine.dart';
import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/models/payment.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _helpers = <DbHelper>[];

Future<DbHelper> _openDb() async {
  final helper = await DbHelper.openForTesting();
  _helpers.add(helper);
  return helper;
}

InvoiceDoc _paidInvoice({
  required String number,
  required String client,
  required double net,
  double paid = 0,
}) {
  final doc = InvoiceDoc(
    docNumber: number,
    docType: DocType.invoice,
    dateIso: '2026-12-01T09:00:00.000',
    clientName: client,
    currency: 'SAR',
    paidAmount: paid,
    items: [InvoiceItem(id: 'i', type: 'صنف', quantity: 1, unitPrice: net)],
  );
  doc.payments.add(PaymentRecord(
    amount: paid,
    dateIso: '2026-12-01T09:00:00.000',
  ));
  return doc;
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  tearDown(() async {
    for (final h in _helpers) {
      await (await h.database).close();
    }
    _helpers.clear();
  });

  group('applyCouponAtCheckout', () {
    test('يزيد used_count بعد التطبيق الناجح', () async {
      final db = await _openDb();
      final coupon = const Coupon(
        code: 'SAVE10',
        discountPercent: 10,
        active: true,
      );
      final id = await db.saveCouponRow(
        coupon.toMap(nowIso: '2026-12-01T09:00:00.000'),
      );
      final result = await db.applyCouponAtCheckout('save10', 1000);
      expect(result, isNotNull);
      expect(result!.discount, 100);
      expect(result.coupon.usedCount, 1);
      // التحقق من زيادة العداد في قاعدة البيانات.
      final rows = await db.getCoupons();
      final updated = rows.firstWhere((r) => r['id'] == id);
      expect(updated['used_count'], 1);
    });

    test('يفرض max_uses: كوبون بحد 1 يُرفض في الاستخدام الثاني', () async {
      final db = await _openDb();
      final coupon = const Coupon(
        code: 'ONCE',
        discountPercent: 50,
        maxUses: 1,
        active: true,
      );
      await db.saveCouponRow(coupon.toMap(nowIso: '2026-12-01T09:00:00.000'));
      final first = await db.applyCouponAtCheckout('ONCE', 200);
      expect(first, isNotNull);
      expect(first!.discount, 100);
      final second = await db.applyCouponAtCheckout('ONCE', 200);
      expect(second, isNull, reason: 'الكوبون تجاوز حد الاستخدام');
    });

    test('كوبون غير معروف يُعيد null', () async {
      final db = await _openDb();
      final result = await db.applyCouponAtCheckout('UNKNOWN', 100);
      expect(result, isNull);
    });

    test('كوبون معطّل يُعيد null', () async {
      final db = await _openDb();
      final coupon = const Coupon(
        code: 'OFF',
        discountPercent: 10,
        active: false,
      );
      await db.saveCouponRow(coupon.toMap(nowIso: '2026-12-01T09:00:00.000'));
      final result = await db.applyCouponAtCheckout('OFF', 100);
      expect(result, isNull);
    });

    test('كوبون منتهي الصلاحية يُعيد null', () async {
      final db = await _openDb();
      final coupon = const Coupon(
        code: 'EXPIRED',
        discountPercent: 10,
        validUntilIso: '2026-01-01T00:00:00.000',
        active: true,
      );
      await db.saveCouponRow(coupon.toMap(nowIso: '2026-12-01T09:00:00.000'));
      final result = await db.applyCouponAtCheckout(
        'EXPIRED',
        100,
        now: DateTime(2026, 12, 1),
      );
      expect(result, isNull);
    });
  });

  group('redeemLoyaltyPoints — عبر المحرك ويمنع السالب', () {
    test('استرداد ناجح يعيد قيمة الخصم ويخصم الرصيد', () async {
      final db = await _openDb();
      const policy = LoyaltyPolicy(
        pointsPerCurrency: 1,
        pointValue: 0.10,
        minRedeemPoints: 100,
      );
      await db.addLoyaltyPoints('محمد', 500, 'كسب مبدئي');
      final value = await db.redeemLoyaltyPoints(
        'محمد',
        200,
        policy: policy,
      );
      expect(value, 20); // 200 × 0.10
      final accounts = await db.getLoyaltyAccounts();
      expect(accounts.first['points'], 300);
    });

    test('استرداد رصيد أقل من الحد الأدنى يُرفض (يعيد null)', () async {
      final db = await _openDb();
      const policy = LoyaltyPolicy(minRedeemPoints: 100);
      await db.addLoyaltyPoints('علي', 50, 'كسب');
      final value = await db.redeemLoyaltyPoints('علي', 50, policy: policy);
      expect(value, isNull);
    });

    test('استرداد أكثر من الرصيد يُرفض (يعيد null)', () async {
      final db = await _openDb();
      const policy = LoyaltyPolicy(minRedeemPoints: 10);
      await db.addLoyaltyPoints('سالم', 100, 'كسب');
      final value = await db.redeemLoyaltyPoints('سالم', 200, policy: policy);
      expect(value, isNull);
      // الرصيد لم يتغير.
      final accounts = await db.getLoyaltyAccounts();
      expect(accounts.first['points'], 100);
    });

    test('عميل بلا حساب يُرفض استرداده (يعيد null)', () async {
      final db = await _openDb();
      const policy = LoyaltyPolicy();
      final value = await db.redeemLoyaltyPoints('ghost', 100, policy: policy);
      expect(value, isNull);
    });
  });

  group('addLoyaltyPoints — منع الرصيد السالب', () {
    test('تخفيض يسبب رصيداً سالباً يرمي StateError', () async {
      final db = await _openDb();
      await db.addLoyaltyPoints('خالد', 50, 'كسب');
      expect(
        () => db.addLoyaltyPoints('خالد', -100, 'استرداد'),
        throwsA(isA<StateError>()),
      );
      // الرصيد لم يتغير.
      final accounts = await db.getLoyaltyAccounts();
      expect(accounts.first['points'], 50);
    });

    test('تخفيض يساوي الرصيد يضبط الرصيد صفراً', () async {
      final db = await _openDb();
      await db.addLoyaltyPoints('خالد', 80, 'كسب');
      await db.addLoyaltyPoints('خالد', -80, 'استرداد كامل');
      final accounts = await db.getLoyaltyAccounts();
      expect(accounts.first['points'], 0);
    });
  });

  group('earnLoyaltyFromInvoice — كسب من الفواتير', () {
    test('فاتورة مدفوعة بالكامل تكتسب نقاطاً', () async {
      final db = await _openDb();
      // نحتاج معرف فاتورة حقيقي؛ نستخدم id وهمي 999 لسجل الحركة.
      final doc = _paidInvoice(
        number: 'FTR-1',
        client: 'عميل ولاء',
        net: 1000,
        paid: 1000,
      );
      doc.id = 999;
      const policy = LoyaltyPolicy(
        pointsPerCurrency: 1,
        earnOnPaidOnly: true,
      );
      final pts = await db.earnLoyaltyFromInvoice(doc, policy: policy);
      expect(pts, 1000);
      final accounts = await db.getLoyaltyAccounts();
      expect(accounts, isNotEmpty);
      expect(accounts.first['customer_name'], 'عميل ولاء');
      expect(accounts.first['points'], 1000);
    });

    test('فاتورة غير مدفوعة بالكامل (earnOnPaidOnly=true) لا تكتسب', () async {
      final db = await _openDb();
      final doc = _paidInvoice(
        number: 'FTR-2',
        client: 'عميل آجل',
        net: 500,
        paid: 0,
      );
      doc.id = 998;
      const policy = LoyaltyPolicy(earnOnPaidOnly: true);
      final pts = await db.earnLoyaltyFromInvoice(doc, policy: policy);
      expect(pts, 0);
      final accounts = await db.getLoyaltyAccounts();
      expect(accounts, isEmpty);
    });

    test('فاتورة مسودة لا تكتسب نقاطاً', () async {
      final db = await _openDb();
      final doc = _paidInvoice(
        number: 'FTR-3',
        client: 'عميل مسودة',
        net: 300,
        paid: 300,
      );
      doc.id = 997;
      doc.isDraft = true;
      const policy = LoyaltyPolicy();
      final pts = await db.earnLoyaltyFromInvoice(doc, policy: policy);
      expect(pts, 0);
    });

    test('عميل فارغ لا يكتسب نقاطاً', () async {
      final db = await _openDb();
      final doc = _paidInvoice(
        number: 'FTR-4',
        client: '',
        net: 200,
        paid: 200,
      );
      doc.id = 996;
      const policy = LoyaltyPolicy();
      final pts = await db.earnLoyaltyFromInvoice(doc, policy: policy);
      expect(pts, 0);
    });

    test('عرض سعر (quotation) لا يكتسب نقاطاً', () async {
      final db = await _openDb();
      final doc = InvoiceDoc(
        docNumber: 'QT-1',
        docType: DocType.quotation,
        dateIso: '2026-12-01T09:00:00.000',
        clientName: 'عميل عرض',
        currency: 'SAR',
        items: [InvoiceItem(id: 'i', type: 'صنف', quantity: 1, unitPrice: 400)],
      );
      doc.id = 995;
      const policy = LoyaltyPolicy();
      final pts = await db.earnLoyaltyFromInvoice(doc, policy: policy);
      expect(pts, 0);
    });
  });

  group('LoyaltyEngine.redeem (نقي) — منع السالب', () {
    test('استرداد يخفض الرصيد ولا يسمح بالسالب', () {
      const account = LoyaltyAccount(customerName: 'محمد', points: 300);
      const policy = LoyaltyPolicy(minRedeemPoints: 100);
      final result = LoyaltyEngine.redeem(account, 200, policy: policy);
      expect(result, isNotNull);
      expect(result!.$1.points, 100);
      expect(result.$2, 20);
    });

    test('استرداد أكثر من الرصيد يعيد null', () {
      const account = LoyaltyAccount(customerName: 'محمد', points: 100);
      const policy = LoyaltyPolicy(minRedeemPoints: 10);
      expect(LoyaltyEngine.redeem(account, 200, policy: policy), isNull);
    });

    test('استرداد أقل من الحد الأدنى يعيد null', () {
      const account = LoyaltyAccount(customerName: 'محمد', points: 500);
      const policy = LoyaltyPolicy(minRedeemPoints: 100);
      expect(LoyaltyEngine.redeem(account, 50, policy: policy), isNull);
    });

    test('استرداد صفر أو سالب يعيد null', () {
      const account = LoyaltyAccount(customerName: 'محمد', points: 500);
      const policy = LoyaltyPolicy();
      expect(LoyaltyEngine.redeem(account, 0, policy: policy), isNull);
      expect(LoyaltyEngine.redeem(account, -10, policy: policy), isNull);
    });
  });
}
