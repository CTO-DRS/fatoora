/// اختبار ترحيل قاعدة البيانات v13 → v14 على SQLite حقيقي (FFI).
///
/// يبني قاعدة بإصدار 13 (جدول المصروفات بأعمدته القديمة بلا عمود
/// `cost_center_id`) مع صفوف بيانات فعلية، ثم يشغل migrateToV14 ويتحقق من:
/// - إنشاء العمود دون فقدان أي بيانات قديمة
/// - القيمة الفارغة (NULL) للصفوف القديمة — بلا مركز كما كانت
/// - كتابة وقراءة مركز تكلفة على صف جديد (دورة كاملة مع fromMap)
/// - التشغيل المتكرر آمن (idempotent)
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/database/migrations.dart';
import 'package:fatoora/models/expense.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const String _now = '2026-11-30T12:00:00.000';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('migrateToV14 — ربط المصروف بمركز التكلفة', () {
    /// يفتح قاعدة بإصدار 13 بعد حذف أي ملف سابق لضمان نظافة كل اختبار
    /// (إصلاح هشاشة موثّقة في CHANGELOG البند 1).
    Future<Database> openV13(String name) async {
      final path = '${await databaseFactory.getDatabasesPath()}/$name';
      try {
        await databaseFactory.deleteDatabase(path);
      } catch (_) {
        // تجاهل — قد لا يكون الملف موجوداً.
      }
      return openDatabase(path, version: 13);
    }

    test('العمود يُنشأ وتُحفظ البيانات القديمة', () async {
      final db = await openV13('v14_test_1.db');
      await db.execute('''
        CREATE TABLE expenses (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          title TEXT NOT NULL,
          category TEXT NOT NULL DEFAULT 'أخرى',
          amount REAL NOT NULL,
          date_iso TEXT NOT NULL,
          method TEXT NOT NULL DEFAULT 'cash',
          currency TEXT NOT NULL DEFAULT '',
          note TEXT NOT NULL DEFAULT '',
          receipt_path TEXT NOT NULL DEFAULT '',
          ai_classified INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL
        )
      ''');
      await db.execute('''
        INSERT INTO expenses
          (title, category, amount, date_iso, method, currency, note,
           receipt_path, ai_classified, created_at, updated_at)
        VALUES
          ('فاتورة كهرباء يناير', 'كهرباء ومياه', 320.5, '2026-01-15',
           'cash', 'SAR', '', '', 0, '$_now', '$_now'),
          ('إيجار الفرع الرئيسي', 'إيجارات', 4500, '2026-01-01',
           'bankTransfer', 'SAR', 'دفعة الربع الأول', '', 0, '$_now', '$_now')
      ''');

      // قبل الترحيل: العمود غير موجود.
      var cols = [
        for (final r in await db.rawQuery('PRAGMA table_info(expenses)'))
          '${r['name']}',
      ];
      expect(cols, isNot(contains('cost_center_id')));

      await migrateToV14(db, nowIso: _now);

      // بعد الترحيل: العمود موجود والصفوف القديمة سليمة.
      cols = [
        for (final r in await db.rawQuery('PRAGMA table_info(expenses)'))
          '${r['name']}',
      ];
      expect(cols, contains('cost_center_id'));

      final rows = await db.query('expenses', orderBy: 'id ASC');
      expect(rows.length, 2, reason: 'لا صف قديم يُفقد');
      expect('${rows[0]['title']}', 'فاتورة كهرباء يناير');
      expect((rows[0]['amount'] as num).toDouble(), 320.5);
      expect('${rows[1]['note']}', 'دفعة الربع الأول');
      // الصفوف القديمة: القيمة فارغة (بلا مركز) كما كانت.
      expect(rows[0]['cost_center_id'], isNull);
      expect(rows[1]['cost_center_id'], isNull);

      await db.close();
    });

    test('القيمة الجديدة تُكتب وتُقرأ دورة كاملة عبر fromMap', () async {
      final db = await openV13('v14_test_2.db');
      await db.execute('''
        CREATE TABLE expenses (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          title TEXT NOT NULL,
          category TEXT NOT NULL DEFAULT 'أخرى',
          amount REAL NOT NULL,
          date_iso TEXT NOT NULL,
          method TEXT NOT NULL DEFAULT 'cash',
          currency TEXT NOT NULL DEFAULT '',
          note TEXT NOT NULL DEFAULT '',
          receipt_path TEXT NOT NULL DEFAULT '',
          ai_classified INTEGER NOT NULL DEFAULT 0,
          cost_center_id INTEGER,
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL
        )
      ''');

      final map = ExpenseRecord(
        title: 'وقود سيارة التوصيل',
        category: 'وقود',
        amount: 180.25,
        dateIso: '2026-02-01',
        method: ExpenseMethod.card,
        currency: 'SAR',
        costCenterId: 7,
        createdAtIso: _now,
      ).toMap(nowIso: _now);
      final id = await db.insert('expenses', map);

      final row = await db.query('expenses', where: 'id = ?', whereArgs: [id]);
      expect(row, hasLength(1));
      expect(row.first['cost_center_id'], 7);

      final record = ExpenseRecord.fromMap(row.first);
      expect(record.costCenterId, 7);
      expect(record.title, 'وقود سيارة التوصيل');
      expect(record.amount, 180.25);

      await db.close();
    });

    test('التشغيل المتكرر آمن (idempotent)', () async {
      final db = await openV13('v14_test_3.db');
      await db.execute('''
        CREATE TABLE expenses (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          title TEXT NOT NULL,
          category TEXT NOT NULL DEFAULT 'أخرى',
          amount REAL NOT NULL,
          date_iso TEXT NOT NULL,
          method TEXT NOT NULL DEFAULT 'cash',
          currency TEXT NOT NULL DEFAULT '',
          note TEXT NOT NULL DEFAULT '',
          receipt_path TEXT NOT NULL DEFAULT '',
          ai_classified INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL
        )
      ''');

      await migrateToV14(db, nowIso: _now);
      await migrateToV14(db, nowIso: _now);

      final rows = await db.rawQuery('PRAGMA table_info(expenses)');
      final ccCols = rows
          .where((r) => '${r['name']}' == 'cost_center_id')
          .toList();
      expect(
        ccCols,
        hasLength(1),
        reason: 'العمود لا يتكرر مهما تكرر الاستدعاء',
      );

      await db.close();
    });
  });
}
