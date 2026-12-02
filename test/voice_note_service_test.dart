/// اختبار ترحيل v19 → v20 وخدمة الملاحظات الصوتية على SQLite حقيقي.
///
/// يبني قاعدة بجدول v19 (فواتير بأعمدة v19)، يشغل migrateToV20
/// ويتحقق من إنشاء جدول voice_notes والفهرس والتكرار الآمن، ثم
/// يمارس VoiceNoteService كاملاً (إضافة/قراءة/حذف عبر guardWrite
/// على DbHelper.forStub مع فتح قاعدة مؤقتة).
library;

import 'package:fatoora/database/migrations.dart';
import 'package:fatoora/services/voice_note_service.dart';
import 'package:fatoora/voice/voice_note_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const String _now = '2026-12-02T10:00:00.000';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Future<String> freshPath(String name) async =>
      '${await databaseFactory.getDatabasesPath()}/'
      '${name}_${DateTime.now().microsecondsSinceEpoch}.db';

  Future<Database> openV19WithVoiceSchema(String path) async {
    final db = await openDatabase(path, version: 19);
    await db.execute('''
      CREATE TABLE invoices (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        doc_number TEXT NOT NULL,
        customer_signature TEXT NOT NULL DEFAULT ''
      )
    ''');
    return db;
  }

  test('migrateToV20 ينشئ جدول voice_notes والفهرس ويحفظ القديم',
      () async {
    final path = await freshPath('v20_test');
    final db = await openV19WithVoiceSchema(path);
    try {
      await db.insert('invoices', {
        'doc_number': 'FTR-0001',
        'customer_signature': '',
      });
      await db.transaction((txn) async {
        await migrateToV20(txn, nowIso: _now);
      });
      final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name='voice_notes'",
      );
      expect(tables, isNotEmpty);
      final idx = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='index' AND name='idx_voice_notes_ref'",
      );
      expect(idx, isNotEmpty);
      // البيانات القديمة سليمة والجدول الجديد فارغ.
      expect((await db.query('invoices')).length, 1);
      expect((await db.query('voice_notes')), isEmpty);
      // التشغيل المتكرر آمن.
      await db.transaction((txn) async {
        await migrateToV20(txn, nowIso: _now);
      });
      final cols = await db.rawQuery('PRAGMA table_info(voice_notes)');
      final names = cols.map((c) => c['name']).toSet();
      expect(
        names,
        containsAll(['id', 'ref_type', 'ref_key', 'text', 'created_at']),
      );
      expect(kDbVersion, greaterThanOrEqualTo(20));
    } finally {
      await db.close();
      try {
        await databaseFactory.deleteDatabase(path);
      } catch (_) {}
    }
  });

  test('VoiceNoteService دورة كاملة على SQLite حقيقي عبر guardWrite',
      () async {
    final path = await freshPath('v20_service');
    final db = await openV19WithVoiceSchema(path);
    await db.transaction((txn) async {
      await migrateToV20(txn, nowIso: _now);
    });
    final service = VoiceNoteService(openDb: () async => db);
    try {
      // إضافة عميل.
      final a = await service.addText(
        refType: VoiceNoteRefType.customer,
        refKey: 'مؤسسة النخيل',
        text: 'يتصل غداً بعد العصر',
        now: DateTime(2026, 12, 1, 10),
      );
      expect(a, isNotNull);
      expect(a!.id, isNotNull);
      // إضافة ثانية أحدث.
      final b = await service.addText(
        refType: VoiceNoteRefType.customer,
        refKey: 'مؤسسة النخيل',
        text: 'وافق على الخصم',
        now: DateTime(2026, 12, 2, 9),
      );
      expect(b, isNotNull);
      // عميل آخر ومستند آخر لا يختلطان.
      final c = await service.addText(
        refType: VoiceNoteRefType.invoice,
        refKey: 'مؤسسة النخيل',
        text: 'مستند تجريبي',
        now: DateTime(2026, 12, 2, 11),
      );
      expect(c, isNotNull);

      final forCustomer = await service.loadFor(
        VoiceNoteRefType.customer,
        'مؤسسة النخيل',
      );
      expect(forCustomer.length, 2);
      // الأحدث أولاً.
      expect(forCustomer.first.text, 'وافق على الخصم');

      final forInvoice = await service.loadFor(
        VoiceNoteRefType.invoice,
        'مؤسسة النخيل',
      );
      expect(forInvoice.length, 1);
      expect(forInvoice.first.text, 'مستند تجريبي');

      // نص فارغ أو مفتاح فارغ يُرفض صامتاً.
      expect(
        await service.addText(
          refType: VoiceNoteRefType.customer,
          refKey: 'عميل',
          text: '   ',
        ),
        isNull,
      );
      expect(
        await service.addText(
          refType: VoiceNoteRefType.customer,
          refKey: '  ',
          text: 'نص',
        ),
        isNull,
      );

      // الحذف يعيد true ويُزيل السجل فعلاً.
      expect(await service.delete(a.id!), isTrue);
      final afterDelete = await service.loadFor(
        VoiceNoteRefType.customer,
        'مؤسسة النخيل',
      );
      expect(afterDelete.length, 1);
      expect(await service.delete(a.id!), isFalse);
    } finally {
      await db.close();
      try {
        await databaseFactory.deleteDatabase(path);
      } catch (_) {}
    }
  });

  test('فشل القراءة على جدول غائب يعود فارغاً بلا استثناء', () async {
    final path = await freshPath('v20_missing');
    final db = await openDatabase(path, version: 19);
    final service = VoiceNoteService(openDb: () async => db);
    try {
      expect(await service.loadFor(VoiceNoteRefType.customer, 'عميل'), isEmpty);
      expect(
        await service.addText(
          refType: VoiceNoteRefType.customer,
          refKey: 'عميل',
          text: 'نص',
        ),
        isNull,
      );
    } finally {
      await db.close();
      try {
        await databaseFactory.deleteDatabase(path);
      } catch (_) {}
    }
  });
}
