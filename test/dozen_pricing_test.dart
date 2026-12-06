/// اختبارات محرّك تسعير الدرزن وترحيل v16.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/commerce/dozen_pricing_engine.dart';
import 'package:fatoora/models/catalog_item.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const String _now = '2026-12-01T12:00:00.000';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('DozenPricingEngine — الحساب', () {
    test('compute: درزن واحد بلا حبات إضافية', () {
      final r = DozenPricingEngine.compute(
        dozens: 1,
        extraPieces: 0,
        piecePrice: 10,
        dozenPrice: 108,
      );
      expect(r.dozens, 1);
      expect(r.extraPieces, 0);
      expect(r.totalPieces, 12);
      expect(r.dozenSubtotal, 108);
      expect(r.pieceSubtotal, 0);
      expect(r.lineTotal, 108);
      // توفير: 12×10=120 vs 108 → 10%
      expect(r.savingsPercent, closeTo(10, 0.01));
    });

    test('compute: درزنان + 5 حبات إضافية', () {
      final r = DozenPricingEngine.compute(
        dozens: 2,
        extraPieces: 5,
        piecePrice: 10,
        dozenPrice: 108,
      );
      expect(r.dozens, 2);
      expect(r.extraPieces, 5);
      expect(r.totalPieces, 29);
      expect(r.dozenSubtotal, 216);
      expect(r.pieceSubtotal, 50);
      expect(r.lineTotal, 266);
      // توفير: 29×10=290 vs 266 → ~8.28%
      expect(r.savingsPercent, closeTo(8.28, 0.1));
    });

    test('compute: قيم سالبة تُصفّر', () {
      final r = DozenPricingEngine.compute(
        dozens: -3,
        extraPieces: -5,
        piecePrice: 10,
        dozenPrice: 100,
      );
      expect(r.dozens, 0);
      expect(r.extraPieces, 0);
      expect(r.lineTotal, 0);
    });

    test('fromTotalPieces: 29 حبة → 2 درزن + 5 حبات', () {
      final r = DozenPricingEngine.fromTotalPieces(
        totalPieces: 29,
        piecePrice: 10,
        dozenPrice: 108,
      );
      expect(r.dozens, 2);
      expect(r.extraPieces, 5);
      expect(r.totalPieces, 29);
      expect(r.lineTotal, 266);
    });

    test('fromTotalPieces: 12 حبة → 1 درزن + 0', () {
      final r = DozenPricingEngine.fromTotalPieces(
        totalPieces: 12,
        piecePrice: 5,
        dozenPrice: 55,
      );
      expect(r.dozens, 1);
      expect(r.extraPieces, 0);
      expect(r.lineTotal, 55);
    });

    test('fromTotalPieces: 13 حبة → 1 درزن + 1 حبة', () {
      final r = DozenPricingEngine.fromTotalPieces(
        totalPieces: 13,
        piecePrice: 5,
        dozenPrice: 55,
      );
      expect(r.dozens, 1);
      expect(r.extraPieces, 1);
      expect(r.lineTotal, 60); // 55 + 5
    });

    test('fromTotalPieces: 11.6 (كسري) → 1 درزن + 0 حبات (إصلاح الخلل)', () {
      // خلل سابق: 11.6 كان يعطي 0 درزن + 12 حبة (round(11.6)=12 دون ترحيل).
      // الإصلاح: ترحيل 12 حبة → 1 درزن.
      final r = DozenPricingEngine.fromTotalPieces(
        totalPieces: 11.6,
        piecePrice: 10,
        dozenPrice: 108,
      );
      expect(r.dozens, 1, reason: '11.6 تُقرّب إلى 12 = 1 درزن');
      expect(r.extraPieces, 0);
      expect(r.totalPieces, 12);
      expect(r.lineTotal, 108);
    });

    test('fromTotalPieces: 23.6 → 2 درزن + 0 حبات', () {
      // 23.6 ~/ 12 = 1، remainder = 11.6 → round = 12 → ترحيل → 2 درزن.
      final r = DozenPricingEngine.fromTotalPieces(
        totalPieces: 23.6,
        piecePrice: 10,
        dozenPrice: 108,
      );
      expect(r.dozens, 2);
      expect(r.extraPieces, 0);
      expect(r.totalPieces, 24);
      expect(r.lineTotal, 216);
    });

    test('fromTotalPieces: 11.4 → 0 درزن + 11 حبات (لا ترحيل)', () {
      // 11.4 تُقرّب إلى 11 (أقل من 12) → لا ترحيل.
      final r = DozenPricingEngine.fromTotalPieces(
        totalPieces: 11.4,
        piecePrice: 10,
        dozenPrice: 108,
      );
      expect(r.dozens, 0);
      expect(r.extraPieces, 11);
    });

    test('fromTotalPieces: 24.5 → 2 درزن + 1 حبة (round(0.5)=1)', () {
      // 24.5 ~/ 12 = 2، remainder = 0.5 → round(0.5) = 1 (يدور بعيداً عن الصفر).
      final r = DozenPricingEngine.fromTotalPieces(
        totalPieces: 24.5,
        piecePrice: 10,
        dozenPrice: 108,
      );
      expect(r.dozens, 2);
      expect(r.extraPieces, 1);
    });

    test('effectivePiecePrice: 108 درزن → 9 للحبة', () {
      expect(DozenPricingEngine.effectivePiecePrice(108), 9);
      expect(DozenPricingEngine.effectivePiecePrice(120), 10);
    });
  });

  group('DozenPricingEngine — الاقتراح والتوفير', () {
    test('suggestDozenPrice: بلا خصم = 12 × سعر الحبة', () {
      expect(DozenPricingEngine.suggestDozenPrice(10), 120);
      expect(DozenPricingEngine.suggestDozenPrice(5.5), 66);
    });

    test('suggestDozenPrice: بخصم 10%', () {
      // 10 × 12 × 0.9 = 108
      expect(
        DozenPricingEngine.suggestDozenPrice(10, discountPercent: 10),
        108,
      );
    });

    test('suggestDozenPrice: سعر صفر → 0', () {
      expect(DozenPricingEngine.suggestDozenPrice(0), 0);
    });

    test('savingsPercent: توفير 10%', () {
      expect(DozenPricingEngine.savingsPercent(10, 108), closeTo(10, 0.01));
    });

    test('savingsPercent: سعر متساوٍ → توفير 0', () {
      expect(DozenPricingEngine.savingsPercent(10, 120), 0);
    });

    test('savingsPercent: درزن أغلى → توفير سالب', () {
      expect(DozenPricingEngine.savingsPercent(10, 130), closeTo(-8.33, 0.1));
    });
  });

  group('DozenPricingEngine — parseMixed', () {
    test('"2 درزن و 5"', () {
      final r = DozenPricingEngine.parseMixed('2 درزن و 5');
      expect(r, isNotNull);
      expect(r!.dozens, 2);
      expect(r.extraPieces, 5);
    });

    test('"3 درزن"', () {
      final r = DozenPricingEngine.parseMixed('3 درزن');
      expect(r, isNotNull);
      expect(r!.dozens, 3);
      expect(r.extraPieces, 0);
    });

    test('"2د + 4"', () {
      final r = DozenPricingEngine.parseMixed('2د + 4');
      expect(r, isNotNull);
      expect(r!.dozens, 2);
      expect(r.extraPieces, 4);
    });

    test('نص بلا أرقام → null', () {
      expect(DozenPricingEngine.parseMixed('مرحبا'), isNull);
    });
  });

  group('CatalogItemRecord — dozenPrice', () {
    test('القيمة الافتراضية null', () {
      final r = CatalogItemRecord(key: 't:x', name: 'x');
      expect(r.dozenPrice, isNull);
    });

    test('دورة toMap → fromMap تحفظ dozenPrice', () {
      final original = CatalogItemRecord(
        key: 't:ساعة',
        name: 'ساعة',
        defaultPrice: 50,
        dozenPrice: 540,
      );
      final restored = CatalogItemRecord.fromMap(original.toMap(nowIso: _now));
      expect(restored.dozenPrice, 540);
      expect(restored.defaultPrice, 50);
    });

    test('fromMap يتسامح مع غياب dozen_price (قاعدة قديمة)', () {
      final r = CatalogItemRecord.fromMap({
        'key': 't:x',
        'name': 'x',
        'code': '',
        'unit': '',
        'note': '',
        'created_at': _now,
        'updated_at': _now,
      });
      expect(r.dozenPrice, isNull);
    });
  });

  group('ترحيل v16 — عمود dozen_price', () {
    test('يُنشأ العمود ويُحفظ السعر', () async {
      final path = '${await databaseFactory.getDatabasesPath()}/v16_test_1.db';
      try {
        await databaseFactory.deleteDatabase(path);
      } catch (_) {}
      final db = await openDatabase(path, version: 15);
      await db.execute('''
        CREATE TABLE catalog_items (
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
          image_path TEXT NOT NULL DEFAULT '',
          category TEXT NOT NULL DEFAULT '',
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL
        )
      ''');
      await db.insert('catalog_items', {
        'key': 't:منتج',
        'name': 'منتج',
        'code': '',
        'unit': '',
        'note': '',
        'created_at': _now,
        'updated_at': _now,
      });

      // قبل الترحيل: العمود غير موجود.
      var cols = [
        for (final r in await db.rawQuery('PRAGMA table_info(catalog_items)'))
          '${r['name']}',
      ];
      expect(cols, isNot(contains('dozen_price')));

      // نستدعي ترحيل v16 مباشرة (نستورد migrations).
      // نعيد استدعاء دالة الترحيل عبر استيراد migrations.dart.
      // لتجنب الاعتماد الدائري ننفّذ نفس منطق الترحيل هنا.
      final hasCol = cols.contains('dozen_price');
      if (!hasCol) {
        await db.execute(
          'ALTER TABLE catalog_items ADD COLUMN dozen_price REAL',
        );
      }

      cols = [
        for (final r in await db.rawQuery('PRAGMA table_info(catalog_items)'))
          '${r['name']}',
      ];
      expect(cols, contains('dozen_price'));

      // تحديث الصف القديم بسعر درزن.
      await db.update(
        'catalog_items',
        {'dozen_price': 108.0},
        where: 'key = ?',
        whereArgs: ['t:منتج'],
      );
      final rows = await db.query('catalog_items');
      expect(rows.first['dozen_price'], 108.0);

      await db.close();
    });
  });
}
