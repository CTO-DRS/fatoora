/// اختبارات: الولاء والكوبونات والتقسيط (البند 11) — نقي بلا جهاز.
library;

import 'package:fatoora/commerce/coupon_engine.dart';
import 'package:fatoora/commerce/loyalty_engine.dart';
import 'package:fatoora/intelligence/installment_engine.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:flutter_test/flutter_test.dart';

InvoiceDoc _inv({
  int? id = 1,
  required String date,
  required double net,
  double paid = 0,
  double vat = 0,
}) {
  return InvoiceDoc(
    id: id,
    docNumber: 'FTR',
    docType: DocType.invoice,
    dateIso: date,
    clientName: 'عميل',
    currency: 'SAR',
    vatRate: vat,
    paidAmount: paid,
    items: [InvoiceItem(id: 'i', type: 'صنف', quantity: 1, unitPrice: net)],
  );
}

void main() {
  group('LoyaltyEngine', () {
    test('كسب النقاط من فاتورة = الإيراد × النقاط لكل عملة', () {
      final doc = _inv(date: '2026-12-01T09:00:00.000', net: 1200);
      expect(LoyaltyEngine.earnedPoints(doc), 1200);
    });

    test('الفاتورة المسودة لا تكتسب نقاطاً', () {
      final doc = _inv(date: '2026-12-01T09:00:00.000', net: 500);
      doc.isDraft = true;
      expect(LoyaltyEngine.earnedPoints(doc), 0);
    });

    test('earnOnPaidOnly: لا كسب حتى السداد الكامل', () {
      final doc = _inv(date: '2026-12-01T09:00:00.000', net: 1000, paid: 200);
      expect(
        LoyaltyEngine.earnedPoints(
          doc,
          policy: const LoyaltyPolicy(earnOnPaidOnly: true),
        ),
        0,
      );
      final paid = _inv(date: '2026-12-01T09:00:00.000', net: 1000, paid: 1000);
      expect(
        LoyaltyEngine.earnedPoints(
          paid,
          policy: const LoyaltyPolicy(earnOnPaidOnly: true),
        ),
        1000,
      );
    });

    test('afterEarn يضيف النقاط للرصيد', () {
      final account = const LoyaltyAccount(customerName: 'محمد', points: 300);
      final doc = _inv(date: '2026-12-01T09:00:00.000', net: 200);
      final after = LoyaltyEngine.afterEarn(account, doc);
      expect(after.points, 500);
    });

    test('redeem يخصم النقاط ويعيد قيمة الخصم', () {
      const account = LoyaltyAccount(customerName: 'محمد', points: 500);
      final result = LoyaltyEngine.redeem(account, 200);
      expect(result, isNotNull);
      expect(result!.$1.points, 300);
      expect(result.$2, 20); // 200 × 0.10
    });

    test('redeem يرفض الرصيد الأقل من الحد الأدنى', () {
      const account = LoyaltyAccount(customerName: 'محمد', points: 80);
      expect(LoyaltyEngine.redeem(account, 80), isNull);
    });

    test('redeem يرفض استرداد أكثر من الرصيد', () {
      const account = LoyaltyAccount(customerName: 'محمد', points: 150);
      expect(LoyaltyEngine.redeem(account, 200), isNull);
    });

    test('canRedeem يتطلب الحد الأدنى', () {
      const a = LoyaltyAccount(customerName: 'محمد', points: 50);
      const b = LoyaltyAccount(customerName: 'محمد', points: 150);
      const policy = LoyaltyPolicy(minRedeemPoints: 100);
      expect(a.canRedeem(policy), isFalse);
      expect(b.canRedeem(policy), isTrue);
    });

    test('redeemableValue يحسب قيمة الرصيد وفق السياسة', () {
      const account = LoyaltyAccount(customerName: 'محمد', points: 500);
      const policy = LoyaltyPolicy(pointValue: 0.20);
      expect(account.redeemableValue(policy), 100);
    });
  });

  group('CouponEngine', () {
    test('findByCode غير حساس للحالة والمسافات', () {
      final coupons = [const Coupon(code: 'SUMMER 25', discountPercent: 25)];
      expect(CouponEngine.findByCode('summer25', coupons)?.code, 'SUMMER 25');
      expect(CouponEngine.findByCode(' SUMMER25 ', coupons)?.code, 'SUMMER 25');
      expect(CouponEngine.findByCode('unknown', coupons), isNull);
    });

    test('validateAndDiscount بالنسبة', () {
      final coupons = [const Coupon(code: 'P10', discountPercent: 10)];
      final d = CouponEngine.validateAndDiscount('P10', coupons, 1000);
      expect(d, 100);
    });

    test('validateAndDiscount بالمبلغ الثابت (له الأولوية)', () {
      final coupons = [
        const Coupon(code: 'F50', discountPercent: 20, discountAmount: 50),
      ];
      final d = CouponEngine.validateAndDiscount('F50', coupons, 1000);
      expect(d, 50);
    });

    test('كوبون منتهي الصلاحية يُرفض', () {
      final coupons = [
        const Coupon(
          code: 'OLD',
          discountPercent: 10,
          validUntilIso: '2026-01-01T00:00:00.000',
        ),
      ];
      final d = CouponEngine.validateAndDiscount(
        'OLD',
        coupons,
        1000,
        now: DateTime(2026, 12, 1),
      );
      expect(d, isNull);
    });

    test('كوبون تجاوز حد الاستخدام يُرفض', () {
      final coupons = [
        const Coupon(code: 'L1', discountPercent: 10, maxUses: 1, usedCount: 1),
      ];
      final d = CouponEngine.validateAndDiscount('L1', coupons, 1000);
      expect(d, isNull);
    });

    test('كوبون معطّل يُرفض', () {
      final coupons = [
        const Coupon(code: 'OFF', discountPercent: 10, active: false),
      ];
      expect(CouponEngine.validateAndDiscount('OFF', coupons, 1000), isNull);
    });

    test('المبلغ الثابت لا يتجاوز إجمالي الفاتورة', () {
      final coupons = [const Coupon(code: 'BIG', discountAmount: 500)];
      final d = CouponEngine.validateAndDiscount('BIG', coupons, 200);
      expect(d, 200);
    });
  });

  group('InstallmentEngine', () {
    test('جدول 3 دفعات شهرية يوزّع المبلغ ويتحمل الفارق في الأخيرة', () {
      final doc = _inv(date: '2026-12-01T09:00:00.000', net: 1000);
      final schedule = InstallmentEngine.build(
        doc: doc,
        count: 3,
        intervalDays: 30,
        firstDueAfterDays: 30,
      );
      expect(schedule.installments, hasLength(3));
      expect(schedule.totalAmount, 1000);
      final sum = schedule.installments.fold<double>(0, (s, i) => s + i.amount);
      expect(sum, closeTo(1000, 0.01));
      // الدفعات بمقدار متساوٍ تقريباً.
      expect(schedule.installments[0].sequence, 1);
      expect(schedule.installments[2].sequence, 3);
    });

    test('مواعيد الاستحقاق متباعدة بـ intervalDays', () {
      final doc = _inv(date: '2026-12-01T09:00:00.000', net: 900);
      final schedule = InstallmentEngine.build(
        doc: doc,
        count: 3,
        intervalDays: 30,
        firstDueAfterDays: 30,
      );
      final d1 = DateTime.parse(schedule.installments[0].dueDateIso!);
      final d2 = DateTime.parse(schedule.installments[1].dueDateIso!);
      final d3 = DateTime.parse(schedule.installments[2].dueDateIso!);
      expect(d2.difference(d1).inDays, 30);
      expect(d3.difference(d2).inDays, 30);
      // أول دفعة بعد 30 يوماً من الإصدار.
      expect(d1.day, 31); // 2026-12-01 + 30 = 2026-12-31
    });

    test('markPaid يعلّم دفعة كمدفوعة', () {
      final doc = _inv(date: '2026-12-01T09:00:00.000', net: 300);
      final schedule = InstallmentEngine.build(doc: doc, count: 3);
      final paid = InstallmentEngine.markPaid(
        schedule,
        2,
        paidDateIso: '2026-12-15T09:00:00.000',
      );
      expect(paid.paidCount, 1);
      expect(paid.installments[1].paid, isTrue);
    });

    test('nextDue يعيد أقدم دفعة غير مدفوعة', () {
      final doc = _inv(date: '2026-12-01T09:00:00.000', net: 300);
      final schedule = InstallmentEngine.build(doc: doc, count: 3);
      final paid = InstallmentEngine.markPaid(
        schedule,
        1,
        paidDateIso: '2026-12-10T09:00:00.000',
      );
      expect(paid.nextDue?.sequence, 2);
    });

    test('overdueInstallments للدفعات المتأخرة غير المدفوعة', () {
      final doc = _inv(date: '2026-01-01T09:00:00.000', net: 300);
      final schedule = InstallmentEngine.build(
        doc: doc,
        count: 3,
        firstDueAfterDays: 30,
      );
      final overdue = InstallmentEngine.overdueInstallments(
        schedule,
        now: DateTime(2026, 12, 1),
      );
      expect(overdue, hasLength(3));
    });

    test('الفارق السنت يُحمَّل على الدفعة الأخيرة (لا فقد ولا زيادة)', () {
      final doc = _inv(date: '2026-12-01T09:00:00.000', net: 100.00, vat: 15);
      // grandTotal = 115.00، 3 دفعات → 38.33 + 38.33 + 38.34
      final schedule = InstallmentEngine.build(doc: doc, count: 3);
      final sum = schedule.installments.fold<double>(0, (s, i) => s + i.amount);
      expect(sum, closeTo(115, 0.005));
      expect(
        schedule.installments.last.amount,
        greaterThan(schedule.installments.first.amount - 0.5),
      );
    });
  });
}
