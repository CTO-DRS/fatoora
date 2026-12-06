/// اختبار ترحيل قاعدة البيانات v8 → v9 على SQLite حقيقي (sqflite_common_ffi).
///
/// يبني قاعدة بإصدار 8 وبيانات قديمة معيبة كما كانت تُكتب فعلاً:
/// - قيود مصروفات معكوسة (المصروف دائن والصندوق مدين)
/// - قيود مشتريات ناقصة ضريبة المدخلات
/// - مستندات مبيعات بلا قيود أصلاً
/// ثم يشغل migrateToV9 ويتحقق من:
/// - صفر فقدان بيانات (كل الصفوف القديمة موجودة)
/// - إصلاح الاتجاهات والنقص
/// - بذر الدليل الكامل
/// - توازن ميزان المراجعة بعد الترحيل
/// - أعمدة القيود الجديدة تعمل (entry_group وcost_center_id)
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/accounting/trial_balance.dart';
import 'package:fatoora/database/migrations.dart';
import 'package:fatoora/models/journal.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const String _now = '2026-11-28T10:00:00.000';

/// مخطط الإصدار 8 المصغر — الجداول التي يلمسها الترحيل فقط، بأعمدتها
/// الحقيقية كما في db_helper.
Future<Database> _createV8Db(String path) async {
  final db = await openDatabase(path, version: 8);
  await db.execute('''
    CREATE TABLE invoices (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      doc_number TEXT NOT NULL,
      doc_type TEXT NOT NULL DEFAULT 'invoice',
      date_iso TEXT NOT NULL,
      client_name TEXT NOT NULL DEFAULT '',
      currency TEXT NOT NULL DEFAULT '',
      notes TEXT NOT NULL DEFAULT '',
      paid_amount REAL NOT NULL DEFAULT 0,
      vat_rate REAL NOT NULL DEFAULT 0,
      discount REAL NOT NULL DEFAULT 0,
      ref_number TEXT NOT NULL DEFAULT '',
      is_draft INTEGER NOT NULL DEFAULT 0,
      doc_status TEXT NOT NULL DEFAULT 'approved',
      source_doc_id INTEGER,
      due_date_iso TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )
  ''');
  await db.execute('''
    CREATE TABLE invoice_items (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      invoice_id INTEGER NOT NULL,
      code TEXT NOT NULL DEFAULT '',
      reference TEXT NOT NULL DEFAULT '',
      type TEXT NOT NULL DEFAULT '',
      name TEXT NOT NULL DEFAULT '',
      quantity REAL,
      unit_price REAL,
      notes TEXT NOT NULL DEFAULT '',
      unit TEXT NOT NULL DEFAULT '',
      page_no INTEGER NOT NULL DEFAULT 0,
      order_index INTEGER NOT NULL DEFAULT 0
    )
  ''');
  await db.execute('''
    CREATE TABLE payments (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      invoice_id INTEGER NOT NULL,
      amount REAL NOT NULL,
      date_iso TEXT NOT NULL,
      method TEXT NOT NULL DEFAULT 'cash',
      note TEXT NOT NULL DEFAULT '',
      created_at TEXT NOT NULL
    )
  ''');
  await db.execute('''
    CREATE TABLE journal (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      date_iso TEXT NOT NULL,
      account TEXT NOT NULL,
      debit REAL NOT NULL DEFAULT 0,
      credit REAL NOT NULL DEFAULT 0,
      currency TEXT NOT NULL DEFAULT '',
      description TEXT NOT NULL DEFAULT '',
      source_type TEXT NOT NULL DEFAULT 'manual',
      source_id INTEGER,
      created_at TEXT NOT NULL
    )
  ''');
  await db.execute('''
    CREATE TABLE expenses (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      title TEXT NOT NULL,
      amount REAL NOT NULL,
      date_iso TEXT NOT NULL,
      category TEXT NOT NULL DEFAULT '',
      method TEXT NOT NULL DEFAULT 'cash',
      currency TEXT NOT NULL DEFAULT '',
      notes TEXT NOT NULL DEFAULT '',
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )
  ''');
  await db.execute('''
    CREATE TABLE purchases (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      supplier_name TEXT NOT NULL,
      date_iso TEXT NOT NULL,
      doc_number TEXT NOT NULL DEFAULT '',
      ref_number TEXT NOT NULL DEFAULT '',
      currency TEXT NOT NULL DEFAULT '',
      vat_rate REAL NOT NULL DEFAULT 0,
      paid_amount REAL NOT NULL DEFAULT 0,
      notes TEXT NOT NULL DEFAULT '',
      created_at TEXT NOT NULL
    )
  ''');
  await db.execute('''
    CREATE TABLE purchase_items (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      purchase_id INTEGER NOT NULL,
      item_key TEXT NOT NULL DEFAULT '',
      item_name TEXT NOT NULL,
      quantity REAL NOT NULL,
      unit_cost REAL NOT NULL DEFAULT 0
    )
  ''');
  await db.execute('''
    CREATE TABLE audit_log (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      entity TEXT NOT NULL,
      entity_id INTEGER NOT NULL,
      action TEXT NOT NULL,
      summary TEXT NOT NULL DEFAULT '',
      before_json TEXT NOT NULL DEFAULT '',
      after_json TEXT NOT NULL DEFAULT '',
      created_at TEXT NOT NULL
    )
  ''');
  return db;
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test(
    'ترحيل v9: إصلاح المعكوس + استكمال الناقص + بذر الدليل + توازن كامل',
    () async {
      final db = await _createV8Db(':memory:');

      // ---------- بيانات قديمة كما كانت تُكتب فعلاً ----------

      // 1) فاتورة بيع قديمة بلا أي قيد (السلوك القديم لم يقيّد المبيعات).
      final invoiceId = await db.insert('invoices', {
        'doc_number': 'FTR-0001',
        'doc_type': 'invoice',
        'date_iso': '2026-11-01T10:00:00.000',
        'client_name': 'عميل الرياض',
        'currency': 'SAR',
        'paid_amount': 1150.0,
        'vat_rate': 15.0,
        'discount': 0.0,
        'created_at': _now,
        'updated_at': _now,
      });
      await db.insert('invoice_items', {
        'invoice_id': invoiceId,
        'name': 'صنف أ',
        'quantity': 10.0,
        'unit_price': 100.0,
        'order_index': 0,
      });
      // دفعة التحصيل المسجلة (لم تُقيَّد في الدفتر القديم).
      await db.insert('payments', {
        'invoice_id': invoiceId,
        'amount': 1150.0,
        'date_iso': '2026-11-02T10:00:00.000',
        'method': 'cash',
        'created_at': _now,
      });

      // 2) مصروف قديم معكوس: المصروف دائن والصندوق مدين (الخلل القديم).
      await db.insert('journal', {
        'date_iso': '2026-11-03T10:00:00.000',
        'account': 'expenses',
        'debit': 0,
        'credit': 200.0,
        'currency': 'SAR',
        'description': 'مصروف: كهرباء',
        'source_type': 'expense',
        'source_id': 1,
        'created_at': _now,
      });
      await db.insert('journal', {
        'date_iso': '2026-11-03T10:00:00.000',
        'account': 'cash',
        'debit': 200.0,
        'credit': 0,
        'currency': 'SAR',
        'description': 'صرف: كهرباء',
        'source_type': 'expense',
        'source_id': 1,
        'created_at': _now,
      });

      // 3) مشتريات قديمة ناقصة الضريبة (800 + 120 = 920، قيد 800 فقط).
      final purchaseId = await db.insert('purchases', {
        'supplier_name': 'مورد جدة',
        'date_iso': '2026-11-04T10:00:00.000',
        'doc_number': 'PUR-0001',
        'currency': 'SAR',
        'vat_rate': 15.0,
        'paid_amount': 920.0,
        'created_at': _now,
      });
      await db.insert('purchase_items', {
        'purchase_id': purchaseId,
        'item_key': 'item_b',
        'item_name': 'صنف ب',
        'quantity': 8.0,
        'unit_cost': 100.0,
      });
      await db.insert('journal', {
        'date_iso': '2026-11-04T10:00:00.000',
        'account': 'inventory',
        'debit': 800.0,
        'credit': 0,
        'currency': 'SAR',
        'description': 'مشتريات من مورد جدة',
        'source_type': 'purchase',
        'source_id': purchaseId,
        'created_at': _now,
      });
      await db.insert('journal', {
        'date_iso': '2026-11-04T10:00:00.000',
        'account': 'cash',
        'debit': 0,
        'credit': 920.0,
        'currency': 'SAR',
        'description': 'دفع للمورد',
        'source_type': 'purchase',
        'source_id': purchaseId,
        'created_at': _now,
      });

      // عد الصفوف قبل الترحيل — لا فقدان مسموح.
      final beforeCount = (await db.query(
        'journal',
      )).length; // = 3 (مصروف 2 + مشتريات 2؟)

      // ---------- تنفيذ الترحيل ----------
      final summary = await db.transaction(
        (txn) => migrateToV9(txn, nowIso: _now),
      );
      expect(summary, isNotEmpty);

      // ---------- 1) الدليل مبذور كاملاً ----------
      final accounts = await db.query('accounts');
      final keys = accounts.map((r) => '${r['key']}').toSet();
      expect(accounts.length, 35, reason: 'الدليل الافتراضي 35 حساباً');
      expect(keys, containsAll(['cash', 'sales', 'vat_payable', 'capital']));

      // ---------- 2) أعمدة القيود الجديدة ----------
      final journalCols = (await db.rawQuery(
        'PRAGMA table_info(journal)',
      )).map((r) => '${r['name']}').toSet();
      expect(journalCols, contains('entry_group'));
      expect(journalCols, contains('cost_center_id'));
      // الصفوف القديمة صفرية المجموعة — لا بيانات فُقدت.
      final oldExpenseRows = await db.query(
        'journal',
        where: 'source_type = ?',
        whereArgs: ['expense'],
      );
      for (final r in oldExpenseRows) {
        expect('${r['entry_group'] ?? ''}', '');
      }

      // ---------- 3) إصلاح اتجاه المصروفات ----------
      final expenseLeg = oldExpenseRows.firstWhere(
        (r) => '${r['account']}' == 'expenses',
      );
      expect(
        expenseLeg['debit'] as double,
        closeTo(200, 0.001),
        reason: 'المصروف صار مديناً',
      );
      expect(expenseLeg['credit'] as double, 0);
      final cashLeg = oldExpenseRows.firstWhere(
        (r) => '${r['account']}' == 'cash',
      );
      expect(
        cashLeg['credit'] as double,
        closeTo(200, 0.001),
        reason: 'الصندوق صار دائناً',
      );
      expect(cashLeg['debit'] as double, 0);

      // ---------- 4) استكمال قيود المبيعات ----------
      final saleRows = await db.query(
        'journal',
        where: 'source_type = ? AND source_id = ?',
        whereArgs: ['sale', invoiceId],
      );
      expect(saleRows, isNotEmpty, reason: 'الفاتورة القديمة أُقيدت');
      final saleReceivable = saleRows.firstWhere(
        (r) => '${r['account']}' == 'receivable',
      );
      expect(saleReceivable['debit'] as double, closeTo(1150, 0.001));
      final saleSales = saleRows.firstWhere(
        (r) => '${r['account']}' == 'sales',
      );
      expect(saleSales['credit'] as double, closeTo(1000, 0.001));
      final saleVat = saleRows.firstWhere(
        (r) => '${r['account']}' == 'vat_payable',
      );
      expect(saleVat['credit'] as double, closeTo(150, 0.001));
      // مجموعة القيد مستقرة.
      for (final r in saleRows) {
        expect('${r['entry_group']}', 'sale_$invoiceId');
      }

      // ---------- 5) استكمال قيود التحصيل ----------
      final paymentRows = await db.query(
        'journal',
        where: 'source_type = ? AND source_id = ?',
        whereArgs: ['payment', invoiceId],
      );
      expect(paymentRows, isNotEmpty, reason: 'التحصيل أُقيد');
      expect(
        paymentRows.firstWhere((r) => '${r['account']}' == 'cash')['debit'],
        closeTo(1150, 0.001),
      );
      expect(
        paymentRows.firstWhere(
          (r) => '${r['account']}' == 'receivable',
        )['credit'],
        closeTo(1150, 0.001),
      );

      // ---------- 6) استكمال ضريبة المدخلات للمشتريات ----------
      final purchaseVat = await db.query(
        'journal',
        where: "source_type = 'purchase' AND source_id = ? AND account = ?",
        whereArgs: [purchaseId, 'vat_receivable'],
      );
      expect(purchaseVat, isNotEmpty, reason: 'سطر الضريبة أُكمل');
      expect(purchaseVat.first['debit'] as double, closeTo(120, 0.001));

      // ---------- 7) لا فقدان بيانات ----------
      final afterCount = (await db.query('journal')).length;
      expect(afterCount, greaterThanOrEqualTo(beforeCount));
      // كل الصفوف الثلاثة القديمة ما زالت موجودة بمفاتيحها.
      expect(
        await db.query(
          'journal',
          where: "source_type = 'purchase' AND account = 'inventory'",
        ),
        isNotEmpty,
      );

      // ---------- 8) التوازن الكامل بعد الترحيل ----------
      final rows = await db.query('journal');
      final entries = rows.map(JournalEntry.fromMap).toList();
      final tb = buildTrialBalance(entries);
      expect(
        tb.isFullyBalanced,
        isTrue,
        reason: 'الميزان متوازن لكل العملة بعد الإصلاح والاستكمال',
      );
      final sar = tb.totalsFor('SAR');
      expect(sar.isBalanced, isTrue);

      // ---------- 9) توثيق الترحيل في سجل التدقيق ----------
      final audits = await db.query(
        'audit_log',
        where: "action = 'migrate_v9'",
      );
      expect(audits, isNotEmpty);

      // ---------- 10) الترحيل متكرر آمن (idempotent) ----------
      final countBefore = (await db.query('journal')).length;
      await db.transaction((txn) => migrateToV9(txn, nowIso: _now));
      final countAfter = (await db.query('journal')).length;
      expect(countAfter, countBefore, reason: 'التكرار لا يضاعف القيود');
      expect((await db.query('accounts')).length, 35);

      await db.close();
    },
  );

  test('ترحيل قاعدة فارغة ينجح بلا أخطاء (تثبيت جديد)', () async {
    final db = await _createV8Db(':memory:');
    final summary = await db.transaction(
      (txn) => migrateToV9(txn, nowIso: _now),
    );
    expect(summary, isNotEmpty);
    expect((await db.query('accounts')).length, 35);
    expect((await db.query('cost_centers')).length, 0);
    expect((await db.query('journal')).length, 0);
    await db.close();
  });
}
