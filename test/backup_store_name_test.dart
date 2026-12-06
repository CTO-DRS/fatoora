/// اختبارات: النسخة الاحتياطية تحمل اسم قاعدة بيانات المتجر النشط
/// ومعرّف المتجر، وتمييز النسخ من متجر مختلف.
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/database/migrations.dart' show kDbVersion;
import 'package:fatoora/services/backup_service.dart';

void main() {
  group('النسخة الاحتياطية تحمل اسم قاعدة المتجر', () {
    test(
      'buildFullBackupJson يضمّن database_name و store_id للمتجر الافتراضي',
      () {
        DbHelper.activeStoreId = 'default';
        final tables = <String, List<Map<String, Object?>>>{
          for (final t in DbHelper.backupTableNames) t: [],
        };
        final json = BackupService.buildFullBackupJson(
          tables,
          defaultCurrency: 'SAR',
        );
        expect(json['database_name'], 'fatoora.db');
        expect(json['store_id'], 'default');
        expect(json['database_version'], isNotNull);
      },
    );

    test('متجر إضافي يحمل اسمه في النسخة', () {
      DbHelper.activeStoreId = 'branch_jeddah';
      final tables = <String, List<Map<String, Object?>>>{
        for (final t in DbHelper.backupTableNames) t: [],
      };
      final json = BackupService.buildFullBackupJson(
        tables,
        defaultCurrency: 'SAR',
      );
      expect(json['database_name'], 'fatoora_branch_jeddah.db');
      expect(json['store_id'], 'branch_jeddah');
      DbHelper.activeStoreId = 'default';
    });

    test('parseBackup يستخرج sourceStoreId و sourceDatabaseName', () {
      DbHelper.activeStoreId = 'storeA';
      final tables = <String, List<Map<String, Object?>>>{
        for (final t in DbHelper.backupTableNames) t: [],
      };
      final json = BackupService.buildFullBackupJson(
        tables,
        defaultCurrency: 'SAR',
      );
      final data = BackupService.parseBackup(jsonEncode(json));
      expect(data.sourceStoreId, 'storeA');
      expect(data.sourceDatabaseName, 'fatoora_storeA.db');
      // المتجر النشط A → نفس المتجر.
      expect(data.isFromDifferentStore, isFalse);

      // نبدّل للمتجر B → نسخة من متجر مختلف.
      DbHelper.activeStoreId = 'storeB';
      expect(data.isFromDifferentStore, isTrue);
      DbHelper.activeStoreId = 'default';
    });

    test(
      'نسخة قديمة بلا store_id: isFromDifferentStore خاطئ (لا نعرف المصدر)',
      () {
        final legacy = <String, Object?>{
          'app': 'fatoora',
          'schema_version': BackupService.schemaVersion,
          'database_version': kDbVersion,
          'exported_at': '2026-12-01T12:00:00.000',
          'business_tables': {
            for (final t in DbHelper.backupTableNames)
              t: <Map<String, Object?>>[],
          },
          'settings': {'default_currency': 'SAR'},
          // لا database_name ولا store_id.
        };
        final data = BackupService.parseBackup(jsonEncode(legacy));
        expect(data.sourceStoreId, '');
        expect(data.sourceDatabaseName, '');
        expect(
          data.isFromDifferentStore,
          isFalse,
          reason: 'نسخة قديمة لا نعرف مصدرها فلا ننبه',
        );
      },
    );
  });
}
