import 'package:fatoora/database/migrations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _now = '2026-12-15T00:00:00.000';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test(
    'upgrade v27 → v28 → v29 preserves the archive and is idempotent',
    () async {
      final path =
          '${await databaseFactory.getDatabasesPath()}/daily_report_migration_test.db';
      await databaseFactory.deleteDatabase(path);
      final v27 = await openDatabase(
        path,
        version: 27,
        onCreate: (db, _) async {
          await db.execute('''
          CREATE TABLE audit_log (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            entity TEXT NOT NULL,
            entity_id INTEGER NOT NULL,
            action TEXT NOT NULL,
            summary TEXT NOT NULL,
            before_json TEXT NOT NULL,
            after_json TEXT NOT NULL,
            created_at TEXT NOT NULL
          )
        ''');
        },
      );
      await v27.close();

      final v28 = await openDatabase(
        path,
        version: 28,
        onUpgrade: (database, oldVersion, newVersion) async {
          if (oldVersion < 28) {
            await migrateToV28(database, nowIso: _now);
          }
        },
      );
      expect(await v28.getVersion(), 28);
      final columns = await v28.rawQuery('PRAGMA table_info(daily_reports)');
      expect(columns.map((row) => row['name']), contains('expenses_json'));
      expect(columns.map((row) => row['name']), isNot(contains('timezone_id')));
      await migrateToV28(v28, nowIso: _now);
      final audit = await v28.query(
        'audit_log',
        where: 'action = ?',
        whereArgs: ['migrate_v28'],
      );
      expect(audit, hasLength(1));

      final base = <String, Object?>{
        'store_id': 'store-a',
        'store_name': 'متجر أ',
        'report_date_iso': '2026-12-14',
        'currency': 'ر.س',
        'currency_key': 'SAR',
        'created_at': _now,
        'updated_at': _now,
      };
      await v28.insert('daily_reports', base);
      await expectLater(
        v28.insert('daily_reports', base),
        throwsA(isA<DatabaseException>()),
      );
      await v28.insert('daily_reports', {
        ...base,
        'currency': 'USD',
        'currency_key': 'USD',
      });
      await v28.insert('daily_reports', {...base, 'store_id': 'store-b'});
      await v28.close();

      final db = await openDatabase(
        path,
        version: 29,
        onUpgrade: (database, oldVersion, newVersion) async {
          if (oldVersion < 29) {
            await migrateToV29(database, nowIso: _now);
          }
        },
      );
      try {
        expect(await db.getVersion(), 29);
        final upgradedColumns = await db.rawQuery(
          'PRAGMA table_info(daily_reports)',
        );
        expect(
          upgradedColumns.map((row) => row['name']),
          contains('timezone_id'),
        );
        final archived = await db.query('daily_reports');
        expect(archived, hasLength(3));
        expect(archived.map((row) => row['timezone_id']).toSet(), {'system'});

        await migrateToV29(db, nowIso: _now);
        final v29Audit = await db.query(
          'audit_log',
          where: 'action = ?',
          whereArgs: ['migrate_v29'],
        );
        expect(v29Audit, hasLength(1));
        await expectLater(
          db.insert('daily_reports', base),
          throwsA(isA<DatabaseException>()),
        );
        await db.insert('daily_reports', {
          ...base,
          'report_date_iso': '2026-12-15',
          'timezone_id': 'Asia/Riyadh',
        });
      } finally {
        await db.close();
        await databaseFactory.deleteDatabase(path);
      }
    },
  );
}
