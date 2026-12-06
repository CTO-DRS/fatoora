/// اختبارات: قفل عمليات الكتابة (منع تبديل المتجر أثناء كتابة)،
/// وحذف ملف قاعدة المتجر عند deleteProfile.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/services/store_profile_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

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

  group('قفل عمليات الكتابة (guardWrite)', () {
    test('isWriteInProgress خاطئ بدون كتابة', () {
      expect(DbHelper.isWriteInProgress, isFalse);
    });

    test('guardWrite يرفع العدّاد أثناء التنفيذ ثم ينقصه', () async {
      var seenInside = false;
      await DbHelper.instance.guardWrite(() async {
        seenInside = DbHelper.isWriteInProgress;
      });
      expect(seenInside, isTrue, reason: 'العدّاد مرفوع أثناء الكتابة');
      expect(
        DbHelper.isWriteInProgress,
        isFalse,
        reason: 'العدّاد منقص بعد الكتابة',
      );
    });

    test('guardWrite ينقص العدّاد حتى عند الفشل', () async {
      try {
        await DbHelper.instance.guardWrite(() async {
          throw StateError('فشل مقصود');
        });
      } catch (_) {
        // متوقع.
      }
      expect(
        DbHelper.isWriteInProgress,
        isFalse,
        reason: 'العدّاد منقص حتى بعد الفشل',
      );
    });

    test('switchStore يرفض التبديل أثناء كتابة جارية', () async {
      // نفتح قاعدة افتراضية أولاً.
      await DbHelper.instance.database;
      // نبدأ كتابة (بدون إكمالها فوراً) عبر guardWrite مع تأخير.
      late Future<void> writeFuture;
      writeFuture = DbHelper.instance.guardWrite(() async {
        // نحاول التبديل أثناء الكتابة — يجب أن يرمي StateError.
        await Future.delayed(const Duration(milliseconds: 20));
      });
      // أثناء الكتابة جارية، نحاول التبديل.
      // ننتظر لحظة قصيرة لضمان بدء guardWrite.
      await Future.delayed(const Duration(milliseconds: 5));
      expect(DbHelper.isWriteInProgress, isTrue);
      try {
        await DbHelper.instance.switchStore('other_store');
        fail('كان يجب أن يرمي StateError');
      } on StateError {
        // متوقع.
      }
      await writeFuture;
      // بعد اكتمال الكتابة، التبديل مسموح.
      await DbHelper.instance.switchStore('default');
      expect(DbHelper.activeStoreId, 'default');
    });

    test(
      'StoreProfileService.switchTo يرمي StoreSwitchBusyException أثناء الكتابة',
      () async {
        await DbHelper.instance.database;
        final writeFuture = DbHelper.instance.guardWrite(() async {
          await Future.delayed(const Duration(milliseconds: 20));
        });
        await Future.delayed(const Duration(milliseconds: 5));
        try {
          await StoreProfileService.switchTo('busy_target');
          fail('كان يجب أن يرمي StoreSwitchBusyException');
        } on StoreSwitchBusyException {
          // متوقع.
        }
        await writeFuture;
      },
    );
  });

  group('deleteProfile يحذف ملف قاعدة المتجر', () {
    test('يحذف fatoora_<id>.db وملفات WAL/SHM المرافقة', () async {
      // ننشئ متجراً، ثم نكتب ملف قاعدة بيانات وهمي يدوياً عند مساره المتوقع،
      // ثم نحذف المتجر ونتحقق أن الملف (و WAL/SHM) حُذف.
      final id = await StoreProfileService.createProfile(name: 'متجر للحذف');
      final dbPath = await _storeDbPath(id);
      final walPath = '$dbPath-wal';
      final shmPath = '$dbPath-shm';
      await File(dbPath).writeAsString('fake db');
      await File(walPath).writeAsString('fake wal');
      await File(shmPath).writeAsString('fake shm');
      expect(await File(dbPath).exists(), isTrue);
      expect(await File(walPath).exists(), isTrue);
      // نعود للافتراضي ثم نحذف المتجر الإضافي.
      await StoreProfileService.switchTo('default');
      final done = await StoreProfileService.deleteProfile(id);
      expect(done, isTrue);
      // الملفات يجب أن تُحذف.
      expect(
        await File(dbPath).exists(),
        isFalse,
        reason: 'ملف قاعدة المتجر حُذف',
      );
      expect(await File(walPath).exists(), isFalse, reason: 'ملف WAL حُذف');
      expect(await File(shmPath).exists(), isFalse, reason: 'ملف SHM حُذف');
    });

    test('يرفض حذف المتجر الافتراضي', () async {
      final done = await StoreProfileService.deleteProfile('default');
      expect(done, isFalse);
    });

    test('يرفض حذف المتجر النشط', () async {
      final id = await StoreProfileService.createProfile(name: 'نشط');
      await StoreProfileService.switchTo(id);
      final done = await StoreProfileService.deleteProfile(id);
      expect(done, isFalse);
      // تنظيف.
      await StoreProfileService.switchTo('default');
      await StoreProfileService.deleteProfile(id);
    });
  });
}

/// مسار ملف قاعدة بيانات متجر محدد (يحاكي منطق StoreProfileService).
Future<String> _storeDbPath(String storeId) async {
  final dbName = storeId == 'default' ? 'fatoora.db' : 'fatoora_$storeId.db';
  return '${await databaseFactory.getDatabasesPath()}/$dbName';
}
