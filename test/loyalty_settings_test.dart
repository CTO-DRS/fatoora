/// اختبارات: إعدادات الولاء عبر SettingsProvider.updateLoyaltySettings
/// و loyaltyPolicy() (متابعة الدفعة — البند أ).
library;

import 'package:fatoora/commerce/loyalty_engine.dart';
import 'package:fatoora/services/settings_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SettingsProvider.activeStoreId = 'default';
  });

  group('SettingsProvider.updateLoyaltySettings', () {
    test('القيم الافتراضية قبل أي تحديث', () async {
      final s = SettingsProvider();
      await s.load();
      expect(s.loyaltyEnabled, isFalse);
      expect(s.loyaltyPointsPerCurrency, 1.0);
      expect(s.loyaltyPointValue, 0.10);
      expect(s.loyaltyMinRedeem, 100);
      expect(s.loyaltyEarnOnPaidOnly, isTrue);
    });

    test('تفعيل الولاء وتغيير معدل الاستبدال', () async {
      final s = SettingsProvider();
      await s.load();
      await s.updateLoyaltySettings(
        enabled: true,
        pointValue: 0.25,
      );
      expect(s.loyaltyEnabled, isTrue);
      expect(s.loyaltyPointValue, 0.25);
      // باقي القيم تبقى افتراضية.
      expect(s.loyaltyPointsPerCurrency, 1.0);
      expect(s.loyaltyMinRedeem, 100);
    });

    test('تغيير النقاط لكل عملة والحد الأدنى', () async {
      final s = SettingsProvider();
      await s.load();
      await s.updateLoyaltySettings(
        pointsPerCurrency: 2.0,
        minRedeem: 50,
      );
      expect(s.loyaltyPointsPerCurrency, 2.0);
      expect(s.loyaltyMinRedeem, 50);
    });

    test('تعطيل كسب عند السداد (earnOnPaidOnly = false)', () async {
      final s = SettingsProvider();
      await s.load();
      await s.updateLoyaltySettings(earnOnPaidOnly: false);
      expect(s.loyaltyEarnOnPaidOnly, isFalse);
    });

    test('loyaltyPolicy يعكس الإعدادات المحدّثة', () async {
      final s = SettingsProvider();
      await s.load();
      await s.updateLoyaltySettings(
        pointsPerCurrency: 5.0,
        pointValue: 0.50,
        minRedeem: 200,
        earnOnPaidOnly: false,
      );
      final policy = s.loyaltyPolicy();
      expect(policy.pointsPerCurrency, 5.0);
      expect(policy.pointValue, 0.50);
      expect(policy.minRedeemPoints, 200);
      expect(policy.earnOnPaidOnly, isFalse);
    });

    test('القيم غير الصالحة تُصحّح (نقاط <= 0 → 1.0، قيمة < 0 → 0)', () async {
      final s = SettingsProvider();
      await s.load();
      await s.updateLoyaltySettings(
        pointsPerCurrency: -5,
        pointValue: -1,
        minRedeem: -10,
      );
      expect(s.loyaltyPointsPerCurrency, 1.0);
      expect(s.loyaltyPointValue, 0.0);
      expect(s.loyaltyMinRedeem, 0);
    });

    test('الإعدادات تُحفظ في SharedPreferences وتُقرأ بعد load', () async {
      final s = SettingsProvider();
      await s.load();
      await s.updateLoyaltySettings(
        enabled: true,
        pointValue: 0.30,
        minRedeem: 75,
      );
      // إنشاء مزوّد جديد (محاكاة إعادة فتح التطبيق) يقرأ القيم المحفوظة.
      final s2 = SettingsProvider();
      await s2.load();
      expect(s2.loyaltyEnabled, isTrue);
      expect(s2.loyaltyPointValue, 0.30);
      expect(s2.loyaltyMinRedeem, 75);
    });

    test('عزل إعدادات الولاء لكل متجر', () async {
      final sDefault = SettingsProvider();
      SettingsProvider.activeStoreId = 'default';
      await sDefault.load();
      await sDefault.updateLoyaltySettings(pointValue: 0.15);

      // متجر آخر له إعداداته الخاصة.
      SettingsProvider.activeStoreId = 'branch_b';
      final sBranch = SettingsProvider();
      await sBranch.load();
      await sBranch.updateLoyaltySettings(pointValue: 0.40);

      // كل متجر يقرأ إعداداته.
      expect(sDefault.loyaltyPointValue, 0.15);
      expect(sBranch.loyaltyPointValue, 0.40);

      // العودة للمتجر الافتراضي تحتفظ بقيمته.
      SettingsProvider.activeStoreId = 'default';
      final sDefaultAgain = SettingsProvider();
      await sDefaultAgain.load();
      expect(sDefaultAgain.loyaltyPointValue, 0.15);
    });
  });

  group('LoyaltyPolicy + SettingsProvider — تكامل', () {
    test('سياسة محدّثة تمرّر صحيحة للمحرك', () async {
      final s = SettingsProvider();
      await s.load();
      await s.updateLoyaltySettings(
        pointsPerCurrency: 2.0,
        pointValue: 0.05,
        minRedeem: 50,
        earnOnPaidOnly: true,
      );
      final policy = s.loyaltyPolicy();
      const account = LoyaltyAccount(customerName: 'عميل', points: 100);
      final result = LoyaltyEngine.redeem(account, 60, policy: policy);
      // 60 >= 50 (minRedeem) و 60 <= 100 (الرصيد) → ناجح.
      expect(result, isNotNull);
      expect(result!.$1.points, 40);
      expect(result.$2, 3.0); // 60 × 0.05
    });
  });
}
