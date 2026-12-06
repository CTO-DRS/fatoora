/// اختبار ترحيل قاعدة البيانات v16 → v17 على SQLite حقيقي (FFI).
///
/// يبني قاعدة بإصدار 16 (جدول catalog_items بأعمدته حتى v16 بلا
/// `model_number`) مع صفوف بيانات فعلية، ثم يشغل migrateToV17 ويتحقق من:
/// - إنشاء عمود `model_number` دون فقدان أي بيانات قديمة
/// - القيمة الافتراضية الفارغة للصفوف القديمة
/// - كتابة وقراءة رقم موديل على صف جديد (دورة كاملة مع fromMap)
/// - التشغيل المتكرر آمن (idempotent)
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/database/migrations.dart';
import 'package:fatoora/models/catalog_item.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const String _now = '2026-12-02T09:00:00.000';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  /// يبني جدول catalog_items بأعمدة ما قبل v17 (حتى v16، بلا model_number).
  Future<Database> openV16(String name) async {
    final path = '${await databaseFactory.getDatabasesPath()}/$name';
    try {
      await databaseFactory.deleteDatabase(path);
    } catch (_) {
      // تجاهل — قد لا يكون الملف موجوداً.
    }
    final db = await openDatabase(path, version: 16);
    await db.execute('''
      CREATE TABLE IF NOT EXISTS catalog_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        key TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        code TEXT NOT NULL DEFAULT '',
        unit TEXT NOT NULL DEFAULT '',
        default_price REAL,
        note TEXT NOT NULL DEFAULT '',
        min_stock REAL NOT NULL DEFAULT 0,
        lead_days INTEGER NOT NULL DEFAULT 0,
        pack_size REAL NOT NULL DEFAULT 0,
        last_cost REAL,
        avg_cost REAL,
        barcode TEXT NOT NULL DEFAULT '',
        sale_unit TEXT NOT NULL DEFAULT '',
        purchase_unit TEXT NOT NULL DEFAULT '',
        wholesale_price REAL,
        dozen_price REAL,
        image_path TEXT NOT NULL DEFAULT '',
        category TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    return db;
  }

  group('migrateToV17 — رقم الموديل لكتالوج الأصناف', () {
    test('العمود يُنشأ وتُحفظ البيانات القديمة', () async {
      final db = await openV16('v17_test_1.db');
      await db.execute('''
        INSERT INTO catalog_items
          (key, name, code, unit, default_price, barcode, category, created_at, updated_at)
        VALUES
          ('t:قميص', 'قميص أبيض', 'SH001', 'قطعة', 120.0, '6291001', 'ملابس', '$_now', '$_now'),
          ('t:بنطلون', 'بنطلون جينز', 'PA001', 'قطعة', 180.0, '6291002', 'ملابس', '$_now', '$_now')
      ''');

      // قبل الترحيل: العمود غير موجود.
      var cols = [
        for (final r in await db.rawQuery('PRAGMA table_info(catalog_items)'))
          '${r['name']}',
      ];
      expect(cols, isNot(contains('model_number')));

      await migrateToV17(db, nowIso: _now);

      // بعد الترحيل: العمود موجود والصفوف القديمة سليمة.
      cols = [
        for (final r in await db.rawQuery('PRAGMA table_info(catalog_items)'))
          '${r['name']}',
      ];
      expect(cols, contains('model_number'));

      final rows = await db.query('catalog_items', orderBy: 'id ASC');
      expect(rows.length, 2, reason: 'لا صف قديم يُفقد');
      expect('${rows[0]['name']}', 'قميص أبيض');
      expect((rows[0]['default_price'] as num).toDouble(), 120.0);
      expect('${rows[1]['barcode']}', '6291002');
      // الصفوف القديمة: قيمة فارغة افتراضية كما كانت.
      expect('${rows[0]['model_number']}', '');
      expect('${rows[1]['model_number']}', '');

      await db.close();
    });

    test('رقم الموديل يُكتب ويُقرأ دورة كاملة عبر fromMap', () async {
      final db = await openV16('v17_test_2.db');
      await migrateToV17(db, nowIso: _now);

      final rec = CatalogItemRecord(
        key: 't:حذاء',
        name: 'حذاء رياضي',
        code: 'SHO001',
        unit: 'قطعة',
        defaultPrice: 350.0,
        barcode: '6291099',
        category: 'أحذية',
        modelNumber: 'RUN-2026-A',
      );
      final id = await db.insert('catalog_items', rec.toMap(nowIso: _now));

      final row = await db.query(
        'catalog_items',
        where: 'id = ?',
        whereArgs: [id],
      );
      expect(row, hasLength(1));
      expect(row.first['model_number'], 'RUN-2026-A');

      final loaded = CatalogItemRecord.fromMap(row.first);
      expect(loaded.modelNumber, 'RUN-2026-A');
      expect(loaded.name, 'حذاء رياضي');
      expect(loaded.category, 'أحذية');
      expect(loaded.defaultPrice, 350.0);

      await db.close();
    });

    test('التشغيل المتكرر آمن (idempotent)', () async {
      final db = await openV16('v17_test_3.db');
      await migrateToV17(db, nowIso: _now);
      await migrateToV17(db, nowIso: _now);

      final rows = await db.rawQuery('PRAGMA table_info(catalog_items)');
      final modelCols = rows
          .where((r) => '${r['name']}' == 'model_number')
          .toList();
      expect(modelCols, hasLength(1), reason: 'عمود رقم الموديل لا يتكرر');

      await db.close();
    });

    test('تحديث صف قديم برقم موديل بعد الترحيل', () async {
      final db = await openV16('v17_test_4.db');
      final insertId = await db.insert('catalog_items', {
        'key': 't:جاكيت',
        'name': 'جاكيت جلد',
        'code': 'JK001',
        'unit': 'قطعة',
        'default_price': 620.0,
        'note': '',
        'min_stock': 0,
        'lead_days': 0,
        'pack_size': 0,
        'barcode': '',
        'sale_unit': '',
        'purchase_unit': '',
        'created_at': _now,
        'updated_at': _now,
      });

      await migrateToV17(db, nowIso: _now);

      await db.update(
        'catalog_items',
        {'model_number': 'LJ-2026-7'},
        where: 'id = ?',
        whereArgs: [insertId],
      );

      final row = await db.query(
        'catalog_items',
        where: 'id = ?',
        whereArgs: [insertId],
      );
      expect(row.first['model_number'], 'LJ-2026-7');
      // البيانات الأصلية محفوظة.
      expect('${row.first['name']}', 'جاكيت جلد');
      expect((row.first['default_price'] as num).toDouble(), 620.0);

      await db.close();
    });
  });
}
