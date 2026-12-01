/// اختبارات عزل إعدادات المتجر لكل متجر — التحقق أن إعدادات كل متجر
/// (اسم المنشأة/الرقم الضريبي/الشعار/الألوان/القوالب) معزولة في
/// SharedPreferences بمفاتيح مُسمّاة بمعرّف المتجر، مع توافق خلفي للمتجر
/// الافتراضي (يقرأ المفاتيح القديمة غير المُسمّاة).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/services/settings_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SettingsProvider.activeStoreId = 'default';
  });

  group('عزل الإعدادات لكل متجر', () {
    test('المتجر الافتراضي يقرأ المفاتيح القديمة (توافق خلفي)', () async {
      final prefs = await SharedPreferences.getInstance();
      // بيانات قديمة محفوظة بمفاتيح غير مُسمّاة (قبل تحديث العزل).
      await prefs.setString('orgName', 'متجر قديم');
      await prefs.setString('orgVatNumber', '300000000000003');
      await prefs.setString('defaultCurrency', 'SAR');
      SettingsProvider.activeStoreId = 'default';
      expect(SettingsProvider.testReadString(prefs, 'orgName'), 'متجر قديم');
      expect(
        SettingsProvider.testReadString(prefs, 'orgVatNumber'),
        '300000000000003',
      );
      expect(
        SettingsProvider.testReadString(prefs, 'defaultCurrency'),
        'SAR',
      );
    });

    test('متجر إضافي لا يرى مفاتيح المتجر الافتراضي القديمة', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('orgName', 'متجر افتراضي');
      SettingsProvider.activeStoreId = 'branch_b';
      // متجر إضافي: لا تراجع للمفاتيح القديمة، فيعود null.
      expect(SettingsProvider.testReadString(prefs, 'orgName'), isNull);
    });

    test('كل متجر له قيم مستقلة في المفاتيح المُسمّاة', () async {
      final prefs = await SharedPreferences.getInstance();
      SettingsProvider.activeStoreId = 'storeA';
      await prefs.setString('storeA__orgName', 'متجر أ');
      await prefs.setString('storeA__orgVatNumber', 'VAT_A');
      SettingsProvider.activeStoreId = 'storeB';
      await prefs.setString('storeB__orgName', 'متجر ب');
      await prefs.setString('storeB__orgVatNumber', 'VAT_B');
      SettingsProvider.activeStoreId = 'storeA';
      expect(SettingsProvider.testReadString(prefs, 'orgName'), 'متجر أ');
      expect(SettingsProvider.testReadString(prefs, 'orgVatNumber'), 'VAT_A');
      SettingsProvider.activeStoreId = 'storeB';
      expect(SettingsProvider.testReadString(prefs, 'orgName'), 'متجر ب');
      expect(SettingsProvider.testReadString(prefs, 'orgVatNumber'), 'VAT_B');
    });

    test('المفاتيح العامة (قفل التطبيق) مشتركة بين المتاجر', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('appLockEnabled', true);
      await prefs.setInt('autoLockSeconds', 90);
      SettingsProvider.activeStoreId = 'default';
      expect(prefs.getBool('appLockEnabled'), true);
      expect(prefs.getInt('autoLockSeconds'), 90);
      SettingsProvider.activeStoreId = 'other_store';
      // نفس القيم regardless of store (ليست مُسمّاة).
      expect(prefs.getBool('appLockEnabled'), true);
      expect(prefs.getInt('autoLockSeconds'), 90);
    });

    test('كتابة متجر إضافي لا تؤثر على المتجر الافتراضي', () async {
      final prefs = await SharedPreferences.getInstance();
      SettingsProvider.activeStoreId = 'default';
      await prefs.setString('default__orgName', 'افتراضي');
      SettingsProvider.activeStoreId = 'extra';
      await prefs.setString('extra__orgName', 'إضافي');
      SettingsProvider.activeStoreId = 'default';
      expect(SettingsProvider.testReadString(prefs, 'orgName'), 'افتراضي');
      SettingsProvider.activeStoreId = 'extra';
      expect(SettingsProvider.testReadString(prefs, 'orgName'), 'إضافي');
    });

    test('مفتاح العملة والقالب خاصان بالمتجر', () async {
      final prefs = await SharedPreferences.getInstance();
      SettingsProvider.activeStoreId = 'usd_store';
      await prefs.setString('usd_store__defaultCurrency', 'USD');
      await prefs.setString('usd_store__pdfTemplate', 'modern');
      SettingsProvider.activeStoreId = 'sar_store';
      await prefs.setString('sar_store__defaultCurrency', 'SAR');
      await prefs.setString('sar_store__pdfTemplate', 'classic');
      SettingsProvider.activeStoreId = 'usd_store';
      expect(SettingsProvider.testReadString(prefs, 'defaultCurrency'), 'USD');
      expect(SettingsProvider.testReadString(prefs, 'pdfTemplate'), 'modern');
      SettingsProvider.activeStoreId = 'sar_store';
      expect(SettingsProvider.testReadString(prefs, 'defaultCurrency'), 'SAR');
      expect(SettingsProvider.testReadString(prefs, 'pdfTemplate'), 'classic');
    });

    test('حقول ZATCA خاصة بالمتجر', () async {
      final prefs = await SharedPreferences.getInstance();
      SettingsProvider.activeStoreId = 'store1';
      await prefs.setString('store1__zatcaCity', 'الرياض');
      SettingsProvider.activeStoreId = 'store2';
      await prefs.setString('store2__zatcaCity', 'جدة');
      SettingsProvider.activeStoreId = 'store1';
      expect(SettingsProvider.testReadString(prefs, 'zatcaCity'), 'الرياض');
      SettingsProvider.activeStoreId = 'store2';
      expect(SettingsProvider.testReadString(prefs, 'zatcaCity'), 'جدة');
    });
  });

  group('DbHelper.activeStoreDatabaseName', () {
    test('المتجر الافتراضي = fatoora.db', () {
      DbHelper.activeStoreId = 'default';
      expect(DbHelper.activeStoreDatabaseName, 'fatoora.db');
    });
    test('متجر إضافي = fatoora_<id>.db', () {
      DbHelper.activeStoreId = 'branch_jeddah';
      expect(
        DbHelper.activeStoreDatabaseName,
        'fatoora_branch_jeddah.db',
      );
      DbHelper.activeStoreId = 'default';
    });
  });
}
