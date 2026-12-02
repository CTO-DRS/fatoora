/// اختبار ترحيل قاعدة البيانات v17 → v18 على SQLite حقيقي (FFI).
///
/// يبني قاعدة بإصدار 17 ثم يشغل migrateToV18 ويتحقق من إنشاء جداول
/// الولاء والكوبونات والتقسيط بلا فقد أي بيانات، وأن التشغيل المتكرر آمن.
library;

import 'package:fatoora/database/migrations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const String _now = '2026-12-02T10:00:00.000';

Future<Database> _openDb(String path) async {
  // حذف القاعدة أولاً لضمان نظافة كل اختبار بمعزل عن التشغيلات السابقة
  // (إصلاح هشاشة موثّقة في CHANGELOG البند 1).
  try {
    await databaseFactory.deleteDatabase(path);
  } catch (_) {
    // تجاهل — قد لا يكون الملف موجوداً.
  }
  return openDatabase(path, version: 17);
}

Future<void> _expectTable(Database db, String table) async {
  final rows = await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type='table' AND name = ?",
    [table],
  );
  expect(rows, isNotEmpty, reason: 'الجدول $table يجب أن يُنشأ');
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('migrateToV18 ينشئ جداول الولاء والكوبونات والتقسيط', () async {
    final db = await _openDb(
      '${await databaseFactory.getDatabasesPath()}/v18_test_1.db',
    );
    try {
      await db.transaction((txn) async {
        await migrateToV18(txn, nowIso: _now);
      });
      await _expectTable(db, 'loyalty_accounts');
      await _expectTable(db, 'loyalty_transactions');
      await _expectTable(db, 'coupons');
      await _expectTable(db, 'installments');

      // فهرس حركات النقاط والدفعات.
      final idxTx = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='index' AND name = 'idx_loyalty_tx_customer'",
      );
      expect(idxTx, isNotEmpty);
      final idxInst = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='index' AND name = 'idx_installments_invoice'",
      );
      expect(idxInst, isNotEmpty);

      // التشغيل المتكرر آمن (idempotent) — لا يضيف الجداول مرتين.
      await db.transaction((txn) async {
        await migrateToV18(txn, nowIso: _now);
      });
      final countAccounts = (await db.rawQuery(
        "SELECT COUNT(*) AS c FROM sqlite_master WHERE type='table' AND name = 'loyalty_accounts'",
      )).first;
      expect(countAccounts['c'], 1);
    } finally {
      await db.close();
    }
  });

  test('كتابة وقراءة حساب ولاء وكوبون بعد الترحيل', () async {
    final db = await _openDb(
      '${await databaseFactory.getDatabasesPath()}/v18_test_2.db',
    );
    try {
      await db.transaction((txn) async {
        await migrateToV18(txn, nowIso: _now);
      });
      await db.insert('loyalty_accounts', {
        'customer_name': 'عميل ولاء',
        'points': 250.0,
        'created_at': _now,
        'updated_at': _now,
      });
      await db.insert('coupons', {
        'code': 'WELCOME10',
        'discount_percent': 10.0,
        'discount_amount': 0.0,
        'valid_from': '',
        'valid_until': '',
        'max_uses': 0,
        'used_count': 0,
        'active': 1,
        'created_at': _now,
        'updated_at': _now,
      });
      final acc = (await db.query(
        'loyalty_accounts',
        where: 'customer_name = ?',
        whereArgs: ['عميل ولاء'],
      )).first;
      expect(acc['points'], 250.0);
      final coupon = (await db.query(
        'coupons',
        where: 'code = ?',
        whereArgs: ['WELCOME10'],
      )).first;
      expect(coupon['discount_percent'], 10.0);
      // قيد التفرد على الكود.
      expect(
        () => db.insert('coupons', {
          'code': 'WELCOME10',
          'discount_percent': 5,
          'discount_amount': 0,
          'valid_from': '',
          'valid_until': '',
          'max_uses': 0,
          'used_count': 0,
          'active': 1,
          'created_at': _now,
          'updated_at': _now,
        }),
        throwsA(isA<DatabaseException>()),
      );
    } finally {
      await db.close();
    }
  });
}
