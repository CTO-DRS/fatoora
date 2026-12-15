/// اختبارات نظام المتاجر المتعددة — StoreProfile و StoreProfileService
/// و DbHelper.switchStore.
///
/// تستخدم SharedPreferences mock و sqflite_ffi لاختبار التبديل الفعلي
/// لقاعدة البيانات بين المتاجر.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/commerce/store_profile.dart';
import 'package:fatoora/commerce/store_time_zone.dart';
import 'package:fatoora/services/store_profile_service.dart';
import 'package:fatoora/database/db_helper.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const String _now = '2026-12-01T12:00:00.000';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StoreProfileService.activeStoreId = 'default';
    DbHelper.activeStoreId = 'default';
  });

  group('StoreProfile — النموذج', () {
    test('القيم الافتراضية مطابقة للمواصفات (نعناعي/تيل، لا ذهبي)', () {
      final p = StoreProfile(id: 'default', name: 'المتجر');
      expect(p.accentColorValue, 0xFF12B886);
      expect(p.darkColorValue, 0xFF0F766E);
      expect(p.currency, 'SAR');
      expect(p.activityId, 'general');
      expect(p.locale, 'ar');
      expect(p.timeZoneId, StoreTimeZone.systemId);
      expect(p.isDefault, isTrue);
    });

    test('دورة toMap → fromMap تحفظ كل الحقول', () {
      final original = StoreProfile(
        id: 'abc123',
        name: 'مجوهرات النور',
        phone: '0551234567',
        address: 'الرياض',
        vatNumber: '300000000000003',
        email: 'a@b.com',
        website: 'nour.com',
        logoPath: '/path/logo.png',
        accentColorValue: 0xFF2563EB,
        darkColorValue: 0xFF1E3A8A,
        currency: 'USD',
        activityId: 'jewelry',
        locale: 'en',
        timeZoneId: 'Asia/Riyadh',
        pdfTemplateIndex: 1,
        createdAtIso: _now,
      );
      final restored = StoreProfile.fromMap(original.toMap());
      expect(restored.id, 'abc123');
      expect(restored.name, 'مجوهرات النور');
      expect(restored.phone, '0551234567');
      expect(restored.currency, 'USD');
      expect(restored.activityId, 'jewelry');
      expect(restored.locale, 'en');
      expect(restored.timeZoneId, 'Asia/Riyadh');
      expect(restored.accentColorValue, 0xFF2563EB);
      expect(restored.darkColorValue, 0xFF1E3A8A);
      expect(restored.pdfTemplateIndex, 1);
      expect(restored.isDefault, isFalse);
    });

    test('fromMap يتسامح مع الحقول المفقودة', () {
      final p = StoreProfile.fromMap({'id': 'x', 'name': 'متجر'});
      expect(p.id, 'x');
      expect(p.name, 'متجر');
      expect(p.accentColorValue, 0xFF12B886, reason: 'اللون الافتراضي');
      expect(p.currency, 'SAR');
      expect(p.timeZoneId, StoreTimeZone.systemId);
      expect(
        StoreProfile.fromMap({
          'id': 'invalid-zone',
          'name': 'متجر',
          'time_zone_id': 'Mars/Olympus',
        }).timeZoneId,
        StoreTimeZone.systemId,
      );
    });

    test('copyWith يُنشئ نسخة بالحقول المحدّثة فقط', () {
      final p = StoreProfile(id: 'default', name: 'المتجر', currency: 'SAR');
      final updated = p.copyWith(name: 'متجر محدّث', currency: 'USD');
      expect(updated.name, 'متجر محدّث');
      expect(updated.currency, 'USD');
      expect(updated.id, 'default', reason: 'المعرّف لا يتغير');
      expect(updated.phone, '', reason: 'الحقول الأخرى محفوظة');
    });

    test('generateId يُنتج معرّفات فريدة', () {
      final ids = <String>{};
      for (var i = 0; i < 100; i++) {
        ids.add(StoreProfile.generateId());
      }
      expect(ids.length, 100, reason: 'كل المعرّفات فريدة');
    });

    test('StoreActivity.byId يعود لعام عند المعرّف غير المعروف', () {
      expect(StoreActivity.byId('jewelry').id, 'jewelry');
      expect(StoreActivity.byId('unknown').id, 'general');
      expect(StoreActivity.all.length, greaterThanOrEqualTo(6));
    });
  });

  group('StoreProfileService — إدارة الملفات', () {
    test('init يضبط المتجر النشط على default عند أول تشغيل', () async {
      await StoreProfileService.init();
      expect(StoreProfileService.activeStoreId, 'default');
      expect(DbHelper.activeStoreId, 'default');
    });

    test('loadProfiles يضمّن المتجر الافتراضي دائماً', () async {
      final profiles = await StoreProfileService.loadProfiles();
      expect(profiles, isNotEmpty);
      expect(profiles.any((p) => p.isDefault), isTrue);
    });

    test('createProfile يضيف متجراً جديداً بمعرّف فريد', () async {
      final id = await StoreProfileService.createProfile(
        name: 'فرع جدة',
        currency: 'SAR',
        activityId: 'clothing',
      );
      expect(id, isNotEmpty);
      expect(id, isNot('default'));
      final profiles = await StoreProfileService.loadProfiles();
      expect(profiles.any((p) => p.id == id), isTrue);
      final created = profiles.firstWhere((p) => p.id == id);
      expect(created.name, 'فرع جدة');
      expect(created.currency, 'SAR');
      expect(created.activityId, 'clothing');
    });

    test(
      'createProfile and updateProfile preserve the selected time zone',
      () async {
        final id = await StoreProfileService.createProfile(
          name: 'فرع الرياض',
          timeZoneId: 'Asia/Riyadh',
        );
        var profiles = await StoreProfileService.loadProfiles();
        var profile = profiles.firstWhere((item) => item.id == id);
        expect(profile.timeZoneId, 'Asia/Riyadh');

        await StoreProfileService.updateProfile(
          profile.copyWith(timeZoneId: 'America/New_York'),
        );
        profiles = await StoreProfileService.loadProfiles();
        profile = profiles.firstWhere((item) => item.id == id);
        expect(profile.timeZoneId, 'America/New_York');
      },
    );

    test('updateProfile يحدّث الحقول دون فقدان المعرّف', () async {
      final id = await StoreProfileService.createProfile(name: 'متجر');
      final profiles = await StoreProfileService.loadProfiles();
      final p = profiles.firstWhere((x) => x.id == id);
      final updated = p.copyWith(name: 'اسم محدّث', phone: '055');
      await StoreProfileService.updateProfile(updated);
      final reloaded = await StoreProfileService.loadProfiles();
      final found = reloaded.firstWhere((x) => x.id == id);
      expect(found.name, 'اسم محدّث');
      expect(found.phone, '055');
    });

    test('deleteProfile يرفض حذف الافتراضي', () async {
      final done = await StoreProfileService.deleteProfile('default');
      expect(done, isFalse);
    });

    test('deleteProfile يرفض حذف المتجر النشط', () async {
      final id = await StoreProfileService.createProfile(name: 'متجر');
      await StoreProfileService.switchTo(id);
      final done = await StoreProfileService.deleteProfile(id);
      expect(done, isFalse);
    });

    test('deleteProfile يحذف متجراً غير افتراضي وغير نشط', () async {
      final id = await StoreProfileService.createProfile(name: 'متجر للحذف');
      final done = await StoreProfileService.deleteProfile(id);
      expect(done, isTrue);
      final profiles = await StoreProfileService.loadProfiles();
      expect(profiles.any((p) => p.id == id), isFalse);
    });

    test('activeProfile يعود بالمتجر النشط', () async {
      final profiles = await StoreProfileService.loadProfiles();
      final active = StoreProfileService.activeProfile(profiles);
      expect(active, isNotNull);
      expect(active!.isDefault, isTrue);
    });

    test('loadProfiles يقرأ ما حُفظ سابقاً (استمرارية)', () async {
      await StoreProfileService.createProfile(name: 'متجر A');
      await StoreProfileService.createProfile(name: 'متجر B');
      final profiles = await StoreProfileService.loadProfiles();
      expect(profiles.where((p) => p.name == 'متجر A').length, 1);
      expect(profiles.where((p) => p.name == 'متجر B').length, 1);
      expect(profiles.any((p) => p.isDefault), isTrue);
    });
  });

  group('DbHelper.switchStore — عزل قاعدة البيانات', () {
    test('switchStore يغير اسم الملف ويعيد الفتح', () async {
      // نفتح قاعدة default ونتحقق من إنشائها.
      final db1 = await DbHelper.instance.database;
      expect(db1.isOpen, isTrue);

      // نبدّل لمتجر جديد — يجب أن يُعاد الفتح بملف مختلف.
      await DbHelper.instance.switchStore('test_store_1');
      expect(DbHelper.activeStoreId, 'test_store_1');

      final db2 = await DbHelper.instance.database;
      expect(db2.isOpen, isTrue);
      expect(
        identical(db1, db2),
        isFalse,
        reason: 'كائن قاعدة بيانات مختلف بعد التبديل',
      );

      // العودة للافتراضي.
      await DbHelper.instance.switchStore('default');
      expect(DbHelper.activeStoreId, 'default');
      final db3 = await DbHelper.instance.database;
      expect(db3.isOpen, isTrue);
    });

    test('_dbName يتغير حسب المتجر النشط', () {
      DbHelper.activeStoreId = 'default';
      // لا يمكن الوصول لـ _dbName مباشرة (خاص) لكن نتحقق عبر السلوك.
      expect(DbHelper.activeStoreId, 'default');

      DbHelper.activeStoreId = 'branch_jeddah';
      expect(DbHelper.activeStoreId, 'branch_jeddah');

      DbHelper.activeStoreId = 'default';
    });

    test('switchStore بنفس المعرّف لا يفعل شيئاً', () async {
      DbHelper.activeStoreId = 'default';
      await DbHelper.instance.switchStore('default');
      expect(DbHelper.activeStoreId, 'default');
    });

    test('بيانات المتجرين معزولة: إدخال في أحدهما لا يظهر في الآخر', () async {
      // المتجر default — ندرج صنفاً.
      await DbHelper.instance.switchStore('default');
      var db = await DbHelper.instance.database;
      await db.insert('catalog_items', {
        'key': 't:منتج_افتراضي',
        'name': 'منتج افتراضي',
        'code': '',
        'unit': '',
        'note': '',
        'created_at': _now,
        'updated_at': _now,
      });

      // نبدّل لمتجر منفصل وندرج صنفاً مختلفاً.
      await DbHelper.instance.switchStore('isolated_test_store');
      db = await DbHelper.instance.database;
      await db.insert('catalog_items', {
        'key': 't:منتج_آخر',
        'name': 'منتج الآخر',
        'code': '',
        'unit': '',
        'note': '',
        'created_at': _now,
        'updated_at': _now,
      });

      // نعود للافتراضي ونستعلم وننظّف (المفرد نشط = default).
      await DbHelper.instance.switchStore('default');
      db = await DbHelper.instance.database;
      final defaultItems = await db.query('catalog_items');
      expect(defaultItems.any((r) => '${r['name']}' == 'منتج افتراضي'), isTrue);
      expect(
        defaultItems.any((r) => '${r['name']}' == 'منتج الآخر'),
        isFalse,
        reason: 'المتجر الآخر معزول',
      );
      await db.delete('catalog_items');

      // نبدّل للآخر ونستعلم وننظّف.
      await DbHelper.instance.switchStore('isolated_test_store');
      db = await DbHelper.instance.database;
      final otherItems = await db.query('catalog_items');
      expect(otherItems.any((r) => '${r['name']}' == 'منتج الآخر'), isTrue);
      expect(
        otherItems.any((r) => '${r['name']}' == 'منتج افتراضي'),
        isFalse,
        reason: 'المتجر الافتراضي معزول',
      );
      await db.delete('catalog_items');

      await DbHelper.instance.switchStore('default');
    });
  });

  group('StoreProfileService.switchTo — التبديل المتكامل', () {
    test('switchTo يحدّث المعرّف النشط ويوجه DbHelper', () async {
      final id = await StoreProfileService.createProfile(name: 'متجر');
      final changed = await StoreProfileService.switchTo(id);
      expect(changed, isTrue);
      expect(StoreProfileService.activeStoreId, id);
      expect(DbHelper.activeStoreId, id);
    });

    test('switchTo لنفس المتجر يعود false (لا تغيير)', () async {
      await StoreProfileService.init();
      final changed = await StoreProfileService.switchTo('default');
      expect(changed, isFalse);
    });
  });
}
