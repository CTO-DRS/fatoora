/// اختبار ترحيل قاعدة البيانات v20 → v21 على SQLite حقيقي (FFI).
///
/// يبني قاعدة بإصدار 20 (كل الجداول حتى voice_notes) ثم يشغل migrateToV21
/// ويتحقق من:
/// - إنشاء كل الـ 17 فهرساً الجديداً
/// - التشغيل المتكرر آمن (idempotent — CREATE INDEX IF NOT EXISTS)
/// - الفهارس تُستخدم فعلاً في الاستعلامات (EXPLAIN QUERY PLAN)
/// - لا فقد لأي بيانات
library;

import 'package:fatoora/database/migrations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const String _now = '2026-12-02T15:00:00.000';

/// يفتح قاعدة بإصدار 20 بعد حذف أي ملف سابق (نفس نمط v18/v15).
Future<Database> _openDb(String path) async {
  try {
    await databaseFactory.deleteDatabase(path);
  } catch (_) {}
  return openDatabase(path, version: 20);
}

/// ينشئ الحد الأدنى من الجداول التي يحتاجها migrateToV21 لإضافة الفهارس.
/// ننشئها بترتيب التصاعد الطبيعي (بدون migrations السابقة) لاختبار
/// v21 بمعزل.
Future<void> _createV20Tables(Database db) async {
  // invoices (الحد الأدنى للأعمدة التي يستهدفها الترحيل).
  await db.execute('''
    CREATE TABLE invoices (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      doc_number TEXT NOT NULL,
      doc_type TEXT NOT NULL,
      date_iso TEXT NOT NULL,
      client_name TEXT NOT NULL DEFAULT '',
      currency TEXT NOT NULL DEFAULT '',
      paid_amount REAL NOT NULL DEFAULT 0,
      vat_rate REAL NOT NULL DEFAULT 0,
      discount REAL NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )
  ''');
  // invoice_items
  await db.execute('''
    CREATE TABLE invoice_items (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      invoice_id INTEGER NOT NULL,
      order_index INTEGER NOT NULL,
      code TEXT NOT NULL DEFAULT '',
      type TEXT NOT NULL DEFAULT '',
      quantity REAL,
      unit_price REAL
    )
  ''');
  // payments
  await db.execute('''
    CREATE TABLE payments (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      invoice_id INTEGER NOT NULL,
      amount REAL NOT NULL,
      date_iso TEXT NOT NULL,
      method TEXT NOT NULL DEFAULT 'cash'
    )
  ''');
  // journal
  await db.execute('''
    CREATE TABLE journal (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      date_iso TEXT NOT NULL,
      account TEXT NOT NULL,
      debit REAL NOT NULL DEFAULT 0,
      credit REAL NOT NULL DEFAULT 0,
      currency TEXT NOT NULL DEFAULT '',
      source_type TEXT NOT NULL DEFAULT '',
      source_id INTEGER NOT NULL DEFAULT 0
    )
  ''');
  // purchases
  await db.execute('''
    CREATE TABLE purchases (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      doc_number TEXT NOT NULL,
      date_iso TEXT NOT NULL,
      supplier_name TEXT NOT NULL DEFAULT ''
    )
  ''');
  // purchase_items
  await db.execute('''
    CREATE TABLE purchase_items (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      purchase_id INTEGER NOT NULL,
      item_key TEXT NOT NULL DEFAULT '',
      quantity REAL NOT NULL DEFAULT 0
    )
  ''');
  // stock_movements
  await db.execute('''
    CREATE TABLE stock_movements (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      item_key TEXT NOT NULL,
      kind TEXT NOT NULL,
      ref_id INTEGER NOT NULL DEFAULT 0,
      qty REAL NOT NULL DEFAULT 0
    )
  ''');
  // expenses
  await db.execute('''
    CREATE TABLE expenses (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      title TEXT NOT NULL,
      amount REAL NOT NULL,
      date_iso TEXT NOT NULL,
      currency TEXT NOT NULL DEFAULT ''
    )
  ''');
  // loyalty_transactions (من v18)
  await db.execute('''
    CREATE TABLE loyalty_transactions (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      customer_name TEXT NOT NULL,
      points REAL NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL
    )
  ''');
  // installments (من v18)
  await db.execute('''
    CREATE TABLE installments (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      invoice_id INTEGER NOT NULL,
      sequence INTEGER NOT NULL DEFAULT 1,
      amount REAL NOT NULL DEFAULT 0
    )
  ''');
}

/// يتحقق أن فهرساً موجود في sqlite_master.
Future<void> _expectIndex(Database db, String name) async {
  final rows = await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type='index' AND name = ?",
    [name],
  );
  expect(rows, isNotEmpty, reason: 'الفهرس $name يجب أن يُنشأ');
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('migrateToV21 — فهارس الأداء', () {
    test('ينشئ كل الـ 17 فهرساً الجديدا', () async {
      final db = await _openDb(
        '${await databaseFactory.getDatabasesPath()}/v21_test_1.db',
      );
      try {
        await _createV20Tables(db);
        await db.transaction((txn) async {
          await migrateToV21(txn, nowIso: _now);
        });

        // CRITICAL (5).
        await _expectIndex(db, 'idx_invoices_doc_type');
        await _expectIndex(db, 'idx_invoices_updated_at');
        await _expectIndex(db, 'idx_purchase_items_item_key');
        await _expectIndex(db, 'idx_stock_kind_ref');
        await _expectIndex(db, 'idx_stock_item_kind_qty');

        // HIGH (7).
        await _expectIndex(db, 'idx_invoice_items_invoice_order');
        await _expectIndex(db, 'idx_payments_invoice_date');
        await _expectIndex(db, 'idx_journal_source_id');
        await _expectIndex(db, 'idx_journal_account_date');
        await _expectIndex(db, 'idx_purchases_date');
        await _expectIndex(db, 'idx_invoices_client_name');
        await _expectIndex(db, 'idx_invoices_date_iso');

        // MEDIUM (5).
        await _expectIndex(db, 'idx_invoice_items_type');
        await _expectIndex(db, 'idx_loyalty_tx_customer_created');
        await _expectIndex(db, 'idx_installments_invoice_seq');
        await _expectIndex(db, 'idx_purchases_supplier_name');
        await _expectIndex(db, 'idx_expenses_date_currency');
      } finally {
        await db.close();
      }
    });

    test('التشغيل المتكرر آمن (idempotent)', () async {
      final db = await _openDb(
        '${await databaseFactory.getDatabasesPath()}/v21_test_2.db',
      );
      try {
        await _createV20Tables(db);
        // تشغيل أول.
        await db.transaction((txn) async {
          await migrateToV21(txn, nowIso: _now);
        });
        // تشغيل ثاني — لا استثناء.
        await db.transaction((txn) async {
          await migrateToV21(txn, nowIso: _now);
        });
        // الفهارس ما زالت موجودة.
        await _expectIndex(db, 'idx_invoices_doc_type');
        await _expectIndex(db, 'idx_invoices_updated_at');
      } finally {
        await db.close();
      }
    });

    test('لا فقد للبيانات بعد الترحيل', () async {
      final db = await _openDb(
        '${await databaseFactory.getDatabasesPath()}/v21_test_3.db',
      );
      try {
        await _createV20Tables(db);
        // إدراج بيانات قبل الترحيل.
        await db.insert('invoices', {
          'doc_number': 'FTR-0001',
          'doc_type': 'invoice',
          'date_iso': '2026-12-01T10:00:00.000',
          'client_name': 'عميل',
          'currency': 'ر.س',
          'paid_amount': 100.0,
          'vat_rate': 15.0,
          'discount': 0,
          'created_at': _now,
          'updated_at': _now,
        });
        await db.insert('invoice_items', {
          'invoice_id': 1,
          'order_index': 0,
          'code': 'D-001',
          'type': 'صنف',
          'quantity': 2,
          'unit_price': 50.0,
        });

        // تشغيل الترحيل.
        await db.transaction((txn) async {
          await migrateToV21(txn, nowIso: _now);
        });

        // البيانات ما زالت موجودة.
        final invoices = await db.query('invoices');
        expect(invoices.length, 1);
        expect(invoices.first['doc_number'], 'FTR-0001');
        expect(invoices.first['client_name'], 'عميل');

        final items = await db.query('invoice_items');
        expect(items.length, 1);
        expect(items.first['type'], 'صنف');
        expect(items.first['quantity'], 2.0);
      } finally {
        await db.close();
      }
    });

    test('فهرس updated_at يُستخدم في ORDER BY', () async {
      final db = await _openDb(
        '${await databaseFactory.getDatabasesPath()}/v21_test_4.db',
      );
      try {
        await _createV20Tables(db);
        await db.transaction((txn) async {
          await migrateToV21(txn, nowIso: _now);
        });
        // إدراج صفوف.
        for (var i = 0; i < 5; i++) {
          await db.insert('invoices', {
            'doc_number': 'FTR-000$i',
            'doc_type': 'invoice',
            'date_iso': '2026-12-0${i + 1}T10:00:00.000',
            'client_name': 'عميل $i',
            'currency': 'ر.س',
            'paid_amount': 100.0 * i,
            'vat_rate': 15.0,
            'discount': 0,
            'created_at': _now,
            'updated_at': '2026-12-0${i + 1}T10:00:00.000',
          });
        }
        // EXPLAIN QUERY PLAN لاستعلام بـ ORDER BY updated_at DESC, id DESC.
        final plan = await db.rawQuery(
          'EXPLAIN QUERY PLAN '
          'SELECT * FROM invoices ORDER BY updated_at DESC, id DESC',
        );
        final planText = plan
            .map((r) => '${r['detail']}')
            .join('\n')
            .toUpperCase();
        // يجب أن يستخدم فهرساً (SEARCH/SCAN ... USING INDEX أو USING COVERING INDEX).
        // ملاحظة: SCAN ... USING INDEX يعني مسح الفهرس بترتيبه (ممتاز لـ ORDER BY)،
        // لا مسح الجدول كاملاً (SCAN TABLE بلا USING INDEX).
        expect(
          planText.contains('USING INDEX') ||
              planText.contains('USING COVERING INDEX'),
          isTrue,
          reason: 'الاستعلام يجب أن يستخدم فهرساً. PLAN: $planText',
        );
      } finally {
        await db.close();
      }
    });

    test('فهرس doc_type يُستخدم في WHERE', () async {
      final db = await _openDb(
        '${await databaseFactory.getDatabasesPath()}/v21_test_5.db',
      );
      try {
        await _createV20Tables(db);
        await db.transaction((txn) async {
          await migrateToV21(txn, nowIso: _now);
        });
        await db.insert('invoices', {
          'doc_number': 'FTR-0001',
          'doc_type': 'invoice',
          'date_iso': _now,
          'client_name': '',
          'currency': '',
          'paid_amount': 0,
          'vat_rate': 0,
          'discount': 0,
          'created_at': _now,
          'updated_at': _now,
        });
        final plan = await db.rawQuery(
          'EXPLAIN QUERY PLAN '
          "SELECT * FROM invoices WHERE doc_type = 'invoice'",
        );
        final planText = plan
            .map((r) => '${r['detail']}')
            .join('\n')
            .toUpperCase();
        expect(
          planText.contains('USING INDEX') ||
              planText.contains('USING COVERING INDEX'),
          isTrue,
          reason: 'فلترة doc_type يجب أن تستخدم فهرساً. PLAN: $planText',
        );
      } finally {
        await db.close();
      }
    });

    test('فهرس stock_item_kind_qty يُستخدم في SUM', () async {
      final db = await _openDb(
        '${await databaseFactory.getDatabasesPath()}/v21_test_6.db',
      );
      try {
        await _createV20Tables(db);
        await db.transaction((txn) async {
          await migrateToV21(txn, nowIso: _now);
        });
        await db.insert('stock_movements', {
          'item_key': 'D-001',
          'kind': 'purchase',
          'ref_id': 1,
          'qty': 10.0,
        });
        final plan = await db.rawQuery(
          'EXPLAIN QUERY PLAN '
          "SELECT SUM(qty) FROM stock_movements "
          "WHERE item_key = 'D-001' AND qty > 0 AND kind = 'purchase'",
        );
        final planText = plan
            .map((r) => '${r['detail']}')
            .join('\n')
            .toUpperCase();
        expect(
          planText.contains('USING INDEX') ||
              planText.contains('USING COVERING INDEX'),
          isTrue,
          reason:
              'SUM(qty) بفلترة item_key+kind يجب أن يستخدم فهرساً. '
              'PLAN: $planText',
        );
      } finally {
        await db.close();
      }
    });

    test('فهرس invoice_items_invoice_order يُستخدم في JOIN+ORDER', () async {
      final db = await _openDb(
        '${await databaseFactory.getDatabasesPath()}/v21_test_7.db',
      );
      try {
        await _createV20Tables(db);
        await db.transaction((txn) async {
          await migrateToV21(txn, nowIso: _now);
        });
        await db.insert('invoices', {
          'doc_number': 'FTR-0001',
          'doc_type': 'invoice',
          'date_iso': _now,
          'client_name': '',
          'currency': '',
          'paid_amount': 0,
          'vat_rate': 0,
          'discount': 0,
          'created_at': _now,
          'updated_at': _now,
        });
        for (var i = 0; i < 3; i++) {
          await db.insert('invoice_items', {
            'invoice_id': 1,
            'order_index': i,
            'code': 'D-00$i',
            'type': 'صنف $i',
            'quantity': 1,
            'unit_price': 10.0,
          });
        }
        final plan = await db.rawQuery(
          'EXPLAIN QUERY PLAN '
          'SELECT * FROM invoice_items WHERE invoice_id = 1 '
          'ORDER BY invoice_id, order_index',
        );
        final planText = plan
            .map((r) => '${r['detail']}')
            .join('\n')
            .toUpperCase();
        expect(
          planText.contains('USING INDEX') ||
              planText.contains('USING COVERING INDEX'),
          isTrue,
          reason:
              'JOIN invoice_items بـ ORDER BY invoice_id, order_index '
              'يجب أن يستخدم فهرساً. PLAN: $planText',
        );
      } finally {
        await db.close();
      }
    });
  });
}
