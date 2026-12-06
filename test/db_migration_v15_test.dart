/// اختبار ترحيل قاعدة البيانات v14 → v15 على SQLite حقيقي (FFI).
///
/// يبني قاعدة بإصدار 14 (جدول catalog_items بأعمدته القديمة بلا
/// `image_path` و`category`) مع صفوف بيانات فعلية، ثم يشغل migrateToV15
/// ويتحقق من:
/// - إنشاء العمودين دون فقدان أي بيانات قديمة
/// - القيم الافتراضية الفارغة للصفوف القديمة
/// - كتابة وقراءة مسار صورة وتصنيف على صف جديد (دورة كاملة مع fromMap)
/// - التشغيل المتكرر آمن (idempotent)
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/database/migrations.dart';
import 'package:fatoora/models/catalog_item.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const String _now = '2026-12-01T12:00:00.000';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  /// يبني جدول catalog_items بأعمدة ما قبل v15 (الإصدار 14).
  /// يحذف ملف القاعدة أولاً لضمان نظافة كل اختبار بمعزل عن التشغيلات السابقة.
  Future<Database> openV14(String name) async {
    final path = '${await databaseFactory.getDatabasesPath()}/$name';
    try {
      await databaseFactory.deleteDatabase(path);
    } catch (_) {
      // تجاهل — قد لا يكون الملف موجوداً.
    }
    final db = await openDatabase(path, version: 14);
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
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    return db;
  }

  group('migrateToV15 — كتالوج المنتجات بالصور', () {
    test('العمودان يُنشآن وتُحفظ البيانات القديمة', () async {
      final db = await openV14('v15_test_1.db');
      await db.execute('''
        INSERT INTO catalog_items
          (key, name, code, unit, default_price, barcode, created_at, updated_at)
        VALUES
          ('t:خاتم', 'خاتم ذهب', 'R001', 'قطعة', 1500.0, '6290001', '$_now', '$_now'),
          ('t:سلسلة', 'سلسلة فضة', 'R002', 'قطعة', 320.5, '6290002', '$_now', '$_now')
      ''');

      // قبل الترحيل: العمودان غير موجودين.
      var cols = [
        for (final r in await db.rawQuery('PRAGMA table_info(catalog_items)'))
          '${r['name']}',
      ];
      expect(cols, isNot(contains('image_path')));
      expect(cols, isNot(contains('category')));

      await migrateToV15(db, nowIso: _now);
      await migrateToV16(db, nowIso: _now);

      // بعد الترحيل: العمودان موجودان والصفوف القديمة سليمة.
      cols = [
        for (final r in await db.rawQuery('PRAGMA table_info(catalog_items)'))
          '${r['name']}',
      ];
      expect(cols, contains('image_path'));
      expect(cols, contains('category'));

      final rows = await db.query('catalog_items', orderBy: 'id ASC');
      expect(rows.length, 2, reason: 'لا صف قديم يُفقد');
      expect('${rows[0]['name']}', 'خاتم ذهب');
      expect((rows[0]['default_price'] as num).toDouble(), 1500.0);
      expect('${rows[1]['barcode']}', '6290002');
      // الصفوف القديمة: قيم فارغة افتراضية كما كانت.
      expect('${rows[0]['image_path']}', '');
      expect('${rows[0]['category']}', '');
      expect('${rows[1]['image_path']}', '');
      expect('${rows[1]['category']}', '');

      await db.close();
    });

    test(
      'مسار الصورة والتصنيف يُكتبان ويُقرآن دورة كاملة عبر fromMap',
      () async {
        final db = await openV14('v15_test_2.db');
        await migrateToV15(db, nowIso: _now);
        await migrateToV16(db, nowIso: _now);
        // toMap على CatalogItemRecord يُصدر الآن model_number (v17)؛
        // نُضيف الترحيل لضمان وجود العمود قبل الإدراج عبر toMap.
        await migrateToV17(db, nowIso: _now);

        final rec = CatalogItemRecord(
          key: 't:ساعة',
          name: 'ساعة يد فاخرة',
          code: 'W001',
          unit: 'قطعة',
          defaultPrice: 2500.0,
          barcode: '6290099',
          imagePath: 'prod_1701436800000.jpg',
          category: 'ساعات',
        );
        final id = await db.insert('catalog_items', rec.toMap(nowIso: _now));

        final row = await db.query(
          'catalog_items',
          where: 'id = ?',
          whereArgs: [id],
        );
        expect(row, hasLength(1));
        expect(row.first['image_path'], 'prod_1701436800000.jpg');
        expect(row.first['category'], 'ساعات');

        final loaded = CatalogItemRecord.fromMap(row.first);
        expect(loaded.imagePath, 'prod_1701436800000.jpg');
        expect(loaded.category, 'ساعات');
        expect(loaded.name, 'ساعة يد فاخرة');
        expect(loaded.defaultPrice, 2500.0);

        await db.close();
      },
    );

    test('التشغيل المتكرر آمن (idempotent)', () async {
      final db = await openV14('v15_test_3.db');

      await migrateToV15(db, nowIso: _now);
      await migrateToV16(db, nowIso: _now);
      await migrateToV15(db, nowIso: _now);
      await migrateToV16(db, nowIso: _now);

      final rows = await db.rawQuery('PRAGMA table_info(catalog_items)');
      final imgCols = rows
          .where((r) => '${r['name']}' == 'image_path')
          .toList();
      final catCols = rows.where((r) => '${r['name']}' == 'category').toList();
      expect(imgCols, hasLength(1), reason: 'عمود الصورة لا يتكرر');
      expect(catCols, hasLength(1), reason: 'عمود التصنيف لا يتكرر');

      await db.close();
    });

    test('تحديث صف قديم بمسار صورة وتصنيف بعد الترحيل', () async {
      final db = await openV14('v15_test_4.db');
      final insertId = await db.insert('catalog_items', {
        'key': 't:قلادة',
        'name': 'قلادة لؤلؤ',
        'code': 'N001',
        'unit': 'قطعة',
        'default_price': 880.0,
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

      await migrateToV15(db, nowIso: _now);
      await migrateToV16(db, nowIso: _now);

      // تحديث الصف القديم بالصورة والتصنيف.
      await db.update(
        'catalog_items',
        {'image_path': 'prod_999.jpg', 'category': 'مجوهرات'},
        where: 'id = ?',
        whereArgs: [insertId],
      );

      final row = await db.query(
        'catalog_items',
        where: 'id = ?',
        whereArgs: [insertId],
      );
      expect(row.first['image_path'], 'prod_999.jpg');
      expect(row.first['category'], 'مجوهرات');
      // البيانات الأصلية محفوظة.
      expect('${row.first['name']}', 'قلادة لؤلؤ');
      expect((row.first['default_price'] as num).toDouble(), 880.0);

      await db.close();
    });
  });
}
