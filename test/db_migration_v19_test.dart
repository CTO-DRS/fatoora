/// اختبار ترحيل قاعدة البيانات v18 → v19 على SQLite حقيقي (FFI).
///
/// يبني قاعدة بإصدار 18 ثم يشغل migrateToV19 ويتحقق من إضافة عمود
/// توقيع العميل بلا فقد أي بيانات، وأن التشغيل المتكرر آمن، وأن
/// دورة toMap/fromMap تعمل على القاعدة المرحّلة.
library;

import 'package:fatoora/database/migrations.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const String _now = '2026-12-02T10:00:00.000';

/// جدول فواتير بأعمدة v18 (قبل إضافة توقيع العميل).
const String _legacyInvoicesTable = '''
CREATE TABLE invoices (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  doc_number TEXT NOT NULL,
  doc_type TEXT NOT NULL,
  date_iso TEXT NOT NULL,
  client_name TEXT NOT NULL DEFAULT '',
  currency TEXT NOT NULL DEFAULT '',
  notes TEXT NOT NULL DEFAULT '',
  paid_amount REAL NOT NULL DEFAULT 0,
  vat_rate REAL NOT NULL DEFAULT 0,
  discount REAL NOT NULL DEFAULT 0,
  ref_number TEXT NOT NULL DEFAULT '',
  is_draft INTEGER NOT NULL DEFAULT 0,
  doc_status TEXT NOT NULL DEFAULT 'none',
  source_doc_id INTEGER,
  due_date_iso TEXT,
  zatca_uuid TEXT NOT NULL DEFAULT '',
  zatca_qr TEXT NOT NULL DEFAULT '',
  zatca_hash TEXT NOT NULL DEFAULT '',
  zatca_signature TEXT NOT NULL DEFAULT '',
  zatca_public_key TEXT NOT NULL DEFAULT '',
  zatca_stamp TEXT NOT NULL DEFAULT '',
  zatca_xml TEXT NOT NULL DEFAULT '',
  zatca_stamped_at TEXT NOT NULL DEFAULT '',
  zatca_report_status TEXT NOT NULL DEFAULT '',
  zatca_report_at TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL DEFAULT '',
  updated_at TEXT NOT NULL DEFAULT ''
)
''';

Future<Database> openV18(String path) => openDatabase(path, version: 18);

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Future<String> freshPath(String name) async =>
      '${await databaseFactory.getDatabasesPath()}/'
      '${name}_${DateTime.now().microsecondsSinceEpoch}.db';

  test(
    'migrateToV19 يضيف عمود customer_signature ويحفظ البيانات القديمة',
    () async {
      final path = await freshPath('v19_test');
      final db = await openV18(path);
      try {
        await db.execute(_legacyInvoicesTable);
        await db.insert('invoices', {
          'doc_number': 'FTR-0001',
          'doc_type': 'invoice',
          'date_iso': '2026-11-01T09:00:00.000',
          'client_name': 'عميل قديم',
          'paid_amount': 115.0,
          'vat_rate': 15,
          'created_at': _now,
          'updated_at': _now,
        });

        await db.transaction((txn) async {
          await migrateToV19(txn, nowIso: _now);
        });

        final cols = await db.rawQuery('PRAGMA table_info(invoices)');
        final names = cols.map((c) => c['name']).toSet();
        expect(
          names.contains('customer_signature'),
          isTrue,
          reason: 'عمود التوقيع يجب أن يُنشأ',
        );
        final rows = await db.query('invoices');
        expect(rows.length, 1);
        expect(rows.first['client_name'], 'عميل قديم');
        expect(rows.first['doc_number'], 'FTR-0001');
        expect(rows.first['customer_signature'], '');

        // التشغيل المتكرر آمن (idempotent).
        await db.transaction((txn) async {
          await migrateToV19(txn, nowIso: _now);
        });
        final cols2 = await db.rawQuery('PRAGMA table_info(invoices)');
        expect(
          cols2.where((c) => c['name'] == 'customer_signature').length,
          1,
          reason: 'التشغيل المتكرر لا يضيف العمود مرتين',
        );
      } finally {
        await db.close();
        try {
          await databaseFactory.deleteDatabase(path);
        } catch (_) {}
      }
    },
  );

  test(
    'دورة كاملة: كتابة فاتورة بتوقيع وقراءتها عبر fromMap على v19',
    () async {
      final path = await freshPath('v19_round');
      final db = await openV18(path);
      try {
        await db.execute(_legacyInvoicesTable);
        await db.transaction((txn) async {
          await migrateToV19(txn, nowIso: _now);
        });

        final doc = InvoiceDoc(
          docNumber: 'FTR-0042',
          docType: DocType.invoice,
          dateIso: '2026-12-01T10:00:00.000',
          clientName: 'مؤسسة الاختبار',
          currency: 'ر.س',
          vatRate: 15,
          customerSignature: 'sig_42.png',
        );
        await db.insert('invoices', doc.toMap(nowIso: _now));
        final rows = await db.query(
          'invoices',
          where: 'doc_number = ?',
          whereArgs: ['FTR-0042'],
          limit: 1,
        );
        expect(rows, isNotEmpty);
        final loaded = InvoiceDoc.fromMap(
          Map<String, Object?>.from(rows.first),
          [],
        );
        expect(loaded.customerSignature, 'sig_42.png');
        expect(loaded.clientName, 'مؤسسة الاختبار');

        await db.update(
          'invoices',
          {'customer_signature': 'sig_new.png'},
          where: 'doc_number = ?',
          whereArgs: ['FTR-0042'],
        );
        final rows2 = await db.query(
          'invoices',
          where: 'doc_number = ?',
          whereArgs: ['FTR-0042'],
          limit: 1,
        );
        expect(
          InvoiceDoc.fromMap(
            Map<String, Object?>.from(rows2.first),
            [],
          ).customerSignature,
          'sig_new.png',
        );
      } finally {
        await db.close();
        try {
          await databaseFactory.deleteDatabase(path);
        } catch (_) {}
      }
    },
  );

  test('إصدار قاعدة البيانات تقدم إلى 19 على الأقل', () {
    // kDbVersion يتقدم كل دفعة — الحد الأدنى هنا ثابت تاريخياً.
    expect(kDbVersion, greaterThanOrEqualTo(19));
  });
}
