/// اختبار ترحيل قاعدة البيانات v12 → v13 على SQLite حقيقي (FFI).
///
/// يبني قاعدة بإصدار 12 (جدول المستندات بأعمدته القديمة بلا أعمدة ZATCA)
/// مع صفوف بيانات فعلية، ثم يشغل migrateToV13 ويتحقق من:
/// - إنشاء كل أعمدة ZATCA العشرة دون فقدان أي بيانات قديمة
/// - القيم الافتراضية الفارغة للصفوف القديمة
/// - كتابة وقراءة قيم ختم جديدة على صف جديد (دورة كاملة مع fromMap)
/// - التشغيل المتكرر آمن (idempotent)
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/database/migrations.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const String _now = '2026-11-30T10:00:00.000';

Future<Database> _createV12Db(String path) async {
  // حذف القاعدة أولاً لضمان نظافة كل اختبار بمعزل عن التشغيلات السابقة
  // (إصلاح هشاشة موثّقة في CHANGELOG البند 1: اختبارات v13/v14 كانت
  // تعتمد على نظافة مجلد sqflite_common_ffi بين التشغيلات).
  try {
    await databaseFactory.deleteDatabase(path);
  } catch (_) {
    // تجاهل — قد لا يكون الملف موجوداً.
  }
  final db = await openDatabase(path, version: 12);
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
      doc_status TEXT NOT NULL DEFAULT 'none',
      source_doc_id INTEGER,
      due_date_iso TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )
  ''');
  return db;
}

Future<void> _expectColumn(Database db, String column) async {
  final rows = await db.rawQuery('PRAGMA table_info(invoices)');
  final names = [for (final r in rows) '${r['name']}'];
  expect(names, contains(column), reason: 'العمود $column يجب أن يُنشأ');
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('migrateToV13 يضيف أعمدة ZATCA ويحفظ البيانات القديمة', () async {
    final db = await _createV12Db(
      '${await databaseFactory.getDatabasesPath()}/v13_test_1.db',
    );
    try {
      await db.insert('invoices', {
        'doc_number': 'FTR-0001',
        'doc_type': 'invoice',
        'date_iso': '2026-11-29T09:00:00.000',
        'client_name': 'عميل قديم',
        'currency': 'ر.س',
        'vat_rate': 15.0,
        'paid_amount': 115.0,
        'doc_status': 'approved',
        'created_at': _now,
        'updated_at': _now,
      });

      await db.transaction((txn) async {
        await migrateToV13(txn, nowIso: _now);
      });

      const columns = [
        'zatca_uuid',
        'zatca_qr',
        'zatca_hash',
        'zatca_signature',
        'zatca_public_key',
        'zatca_stamp',
        'zatca_xml',
        'zatca_stamped_at',
        'zatca_report_status',
        'zatca_report_at',
      ];
      for (final c in columns) {
        await _expectColumn(db, c);
      }

      // الصف القديم سليم وبأعمدة ZATCA فارغة افتراضياً.
      final oldRow = (await db.query(
        'invoices',
        where: 'doc_number = ?',
        whereArgs: ['FTR-0001'],
      )).first;
      expect(oldRow['client_name'], 'عميل قديم');
      expect('${oldRow['zatca_uuid']}', isEmpty);
      expect('${oldRow['zatca_qr']}', isEmpty);

      // التشغيل المتكرر آمن ولا يضيف الأعمدة مرتين.
      await db.transaction((txn) async {
        await migrateToV13(txn, nowIso: _now);
      });
      final count = (await db.rawQuery(
        "SELECT COUNT(*) AS c FROM pragma_table_info('invoices') "
        "WHERE name = 'zatca_qr'",
      )).first;
      expect(count['c'], 1);
    } finally {
      await db.close();
    }
  });

  test('دورة كاملة: صف جديد بقيم ختم يقرأ عبر InvoiceDoc.fromMap', () async {
    final db = await _createV12Db(
      '${await databaseFactory.getDatabasesPath()}/v13_test_2.db',
    );
    try {
      await db.transaction((txn) async {
        await migrateToV13(txn, nowIso: _now);
      });
      final doc = InvoiceDoc(
        docNumber: 'FTR-0002',
        docType: DocType.invoice,
        dateIso: '2026-11-30T08:30:00.000',
        clientName: 'عميل الختم',
        currency: 'ر.س',
        vatRate: 15,
        zatcaUuid: '11111111-2222-3333-4444-555555555555',
        zatcaQr: 'ARBase64QRPayload==',
        zatcaHash: 'hRa6vTK5uM/Z7c4efaJoLT6/xocvqsh55fv17lI6ZTQ=',
        zatcaSignature: 'sig-b64',
        zatcaPublicKey: 'pub-b64',
        zatcaStamp: 'stamp-b64',
        zatcaXml: '<Invoice/>',
        zatcaStampedAt: '2026-11-30T08:31:00.000Z',
        items: [
          InvoiceItem(
            id: 'i1',
            type: 'صنف',
            quantity: 1,
            unitPrice: 10,
          ),
        ],
      );
      final map = doc.toMap(nowIso: _now);
      final id = await db.insert('invoices', map);
      final rows = await db.query(
        'invoices',
        where: 'id = ?',
        whereArgs: [id],
      );
      final restored = InvoiceDoc.fromMap(rows.first, const []);
      expect(restored.isZatcaStamped, isTrue);
      expect(restored.zatcaUuid, '11111111-2222-3333-4444-555555555555');
      expect(restored.zatcaQr, 'ARBase64QRPayload==');
      expect(restored.zatcaHash, 'hRa6vTK5uM/Z7c4efaJoLT6/xocvqsh55fv17lI6ZTQ=');
      expect(restored.isZatcaReported, isFalse);
    } finally {
      await db.close();
    }
  });
}
