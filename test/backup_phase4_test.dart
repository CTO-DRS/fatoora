import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/inventory/inventory_models.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/security/crypto_service.dart';
import 'package:fatoora/services/backup_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _helpers = <DbHelper>[];

Future<DbHelper> _openDb() async {
  final helper = await DbHelper.openForTesting();
  _helpers.add(helper);
  return helper;
}

Future<void> _seedBusinessData(DbHelper helper) async {
  final now = DateTime(2026, 11, 27, 12).toIso8601String();
  final invoice = InvoiceDoc(
    docNumber: 'FTR-4101',
    dateIso: now,
    clientName: 'عميل المرحلة الرابعة',
    currency: 'SAR',
    paidAmount: 10,
    vatRate: 15,
    items: [
      InvoiceItem(
        id: 'seed-item',
        code: 'SKU-4101',
        type: 'سكر',
        quantity: 2,
        unitPrice: 10,
        cost: 4,
      ),
    ],
  );
  await helper.saveInvoice(invoice);

  await helper.savePurchase(
    PurchaseDoc(
      docNumber: 'PUR-4101',
      supplierName: 'مورد المرحلة الرابعة',
      dateIso: now,
      currency: 'SAR',
      lines: [PurchaseLine(itemName: 'طحين', quantity: 3, unitCost: 4)],
    ),
  );
  await helper.addStockAdjustment(
    itemKey: 't:سكر',
    itemName: 'سكر',
    delta: 2,
    note: 'جرد اختباري',
  );

  final db = await helper.database;
  await db.insert('expenses', {
    'title': 'مصروف اختباري',
    'category': 'تشغيل',
    'amount': 12.5,
    'date_iso': now,
    'method': 'cash',
    'currency': 'SAR',
    'note': 'مرحلة 4',
    'receipt_path': '',
    'ai_classified': 0,
    'created_at': now,
    'updated_at': now,
  });
  await db.insert('expense_learn', {
    'title_norm': 'مصروف اختباري',
    'category': 'تشغيل',
    'hits': 2,
    'updated_at': now,
  });
  await db.insert('accounts', {
    'key': 'phase4_custom_account',
    'code': '9.9.1',
    'name': 'حساب اختبار مخصص',
    'type': 'expense',
    'parent_key': 'expenses',
    'is_system': 0,
    'is_active': 1,
    'created_at': now,
  });
  await db.insert('cost_centers', {
    'key': 'phase4_center',
    'code': 'CC-4',
    'name': 'مركز اختبار',
    'parent_id': null,
    'is_active': 1,
    'created_at': now,
  });
  await db.insert('recurring_templates', {
    'source_invoice_id': invoice.id,
    'frequency': 'monthly',
    'next_run_iso': DateTime(2026, 12, 27).toIso8601String(),
    'last_run_iso': '',
    'active': 1,
    'created_at': now,
  });
}

Future<File> _writeTempFile(String name, List<int> bytes) async {
  final dir = await Directory.systemTemp.createTemp('fatoora-phase4-');
  addTearDown(() => dir.delete(recursive: true));
  final file = File('${dir.path}/$name');
  await file.writeAsBytes(bytes, flush: true);
  return file;
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  tearDown(() async {
    for (final helper in _helpers) {
      await (await helper.database).close();
    }
    _helpers.clear();
  });

  test(
    'نسخة كاملة round-trip تحفظ جميع جداول الأعمال وروابطها ومعرّفاتها',
    () async {
      final helper = await _openDb();
      await _seedBusinessData(helper);
      final before = await helper.readBackupSnapshot();
      expect(before.keys.toSet(), DbHelper.backupTableNames.toSet());
      // الجداول التي يبذرها الاختبار يجب أن تكون مأهولة؛ جداول v18
      // (الولاء والكوبونات والتقسيط) فارغة افتراضياً فلا يبذرها الاختبار.
      const seededTables = [
        'invoices',
        'invoice_items',
        'payments',
        'purchases',
        'purchase_items',
        'stock_movements',
        'expenses',
        'expense_learn',
        'accounts',
        'cost_centers',
        'recurring_templates',
      ];
      for (final t in seededTables) {
        expect(before[t], isNotEmpty, reason: 'الجدول $t يجب أن يكون مأهولاً');
      }

      final raw = jsonEncode(
        BackupService.buildFullBackupJson(before, defaultCurrency: 'ر.س'),
      );
      final parsed = BackupService.parseBackup(raw);
      expect(parsed.hasFullSnapshot, isTrue);
      expect(parsed.docs, hasLength(1));
      expect(parsed.docs.single.payments, hasLength(1));
      expect(parsed.defaultCurrency, 'ر.س');

      final file = await _writeTempFile('round-trip.json', utf8.encode(raw));
      final db = await helper.database;
      await db.update('expenses', {'amount': 999.0});
      await db.insert('expenses', {
        'title': 'بيانات مؤقتة',
        'amount': 1.0,
        'date_iso': '2026-11-28',
        'created_at': '2026-11-28',
        'updated_at': '2026-11-28',
      });

      final result = await BackupService.importFromJson(file.path, db: helper);
      expect(result.documentCount, 1);
      expect(result.defaultCurrency, 'ر.س');
      expect(await helper.readBackupSnapshot(), before);
    },
  );

  test('الاستعادة مع نسخة أمان تنجح وتستبدل البيانات', () async {
    final helper = await _openDb();
    await _seedBusinessData(helper);
    final before = await helper.readBackupSnapshot();
    final raw = jsonEncode(
      BackupService.buildFullBackupJson(before, defaultCurrency: 'SAR'),
    );
    final file = await _writeTempFile('safety.json', utf8.encode(raw));
    final db = await helper.database;
    await db.update('expenses', {'amount': 777.0});

    final result = await BackupService.importFromJson(
      file.path,
      db: helper,
      safetyCopy: true,
    );
    expect(result.documentCount, 1);
    // مسار النسخة اختياري (قد يتعذر الحفظ في بيئة الاختبار) لكن الاستعادة تتم.
    expect(await helper.readBackupSnapshot(), before);
  });

  test('الملف JSON التالف لا يغيّر أي سجل قائم', () async {
    final helper = await _openDb();
    await _seedBusinessData(helper);
    final before = await helper.readBackupSnapshot();
    final file = await _writeTempFile(
      'corrupt.json',
      utf8.encode('{"app":"fatoora","schema_version":5,"business_tables":['),
    );

    await expectLater(
      BackupService.importFromJson(file.path, db: helper),
      throwsA(isA<FormatException>()),
    );
    expect(await helper.readBackupSnapshot(), before);
  });

  test('النسخة غير المتوافقة مع قيود البيانات تُرفض قبل الاستبدال', () async {
    final helper = await _openDb();
    await _seedBusinessData(helper);
    final before = await helper.readBackupSnapshot();
    final payload = BackupService.buildFullBackupJson(
      before,
      defaultCurrency: 'SAR',
    );
    final tables = Map<String, Object?>.from(
      payload['business_tables']! as Map,
    );
    final invoices = [
      for (final row in tables['invoices']! as List)
        Map<String, Object?>.from(row as Map),
    ];
    invoices.add({
      ...invoices.single,
      'id': (invoices.single['id'] as int) + 900,
    });
    tables['invoices'] = invoices;
    payload['business_tables'] = tables;
    final file = await _writeTempFile(
      'duplicate-doc.json',
      utf8.encode(jsonEncode(payload)),
    );

    await expectLater(
      BackupService.importFromJson(file.path, db: helper),
      throwsA(isA<FormatException>()),
    );
    expect(await helper.readBackupSnapshot(), before);
  });

  test(
    'كلمة المرور الخاطئة والملف المشفر المتلاعب به يفشلان دون فقد سجلات',
    () async {
      final helper = await _openDb();
      await _seedBusinessData(helper);
      final before = await helper.readBackupSnapshot();
      final raw = jsonEncode(
        BackupService.buildFullBackupJson(before, defaultCurrency: 'SAR'),
      );
      final encrypted = await CryptoService.encryptText(
        raw,
        'correct-horse-77',
      );
      final file = await _writeTempFile('encrypted.ftrenc', encrypted);

      await expectLater(
        BackupService.importEncrypted(file.path, 'wrong-password', db: helper),
        throwsA(isA<FormatException>()),
      );
      expect(await helper.readBackupSnapshot(), before);

      final corrupted = Uint8List.fromList(encrypted);
      corrupted[35] ^= 0x01;
      await file.writeAsBytes(corrupted, flush: true);
      await expectLater(
        BackupService.importEncrypted(
          file.path,
          'correct-horse-77',
          db: helper,
        ),
        throwsA(isA<FormatException>()),
      );
      expect(await helper.readBackupSnapshot(), before);
    },
  );

  test(
    'تعذّر إدراج صف بعد بدء الاستعادة يتراجع عن الاستبدال بالكامل',
    () async {
      final helper = await _openDb();
      await _seedBusinessData(helper);
      final before = await helper.readBackupSnapshot();
      final db = await helper.database;
      await db.execute('''
        CREATE TRIGGER phase4_force_restore_failure
        BEFORE INSERT ON expenses
        BEGIN
          SELECT RAISE(ABORT, 'phase4 restore failure');
        END
      ''');

      await expectLater(
        helper.replaceAllBackupTables(before),
        throwsA(isA<DatabaseException>()),
      );
      expect(await helper.readBackupSnapshot(), before);
    },
  );

  test('قراءة النسخ القديمة 2 و3 و4 مستمرة دون اعتبارها لقطة كاملة', () {
    for (final version in [2, 3, 4]) {
      final old = jsonEncode({
        'app': 'fatoora',
        'schema_version': version,
        'invoices': [
          {
            'doc_number': 'OLD-$version',
            'doc_type': 'invoice',
            'date_iso': '2026-01-01T00:00:00.000',
            'client_name': 'عميل قديم',
            'currency': 'SAR',
            'notes': '',
            'paid_amount': 0,
            if (version >= 3) 'vat_rate': 15,
            if (version >= 3) 'discount': 2,
            'items': [],
          },
        ],
      });
      final parsed = BackupService.parseBackup(old);
      expect(parsed.docs, hasLength(1));
      expect(parsed.hasFullSnapshot, isFalse);
      expect(parsed.docs.single.docNumber, 'OLD-$version');
    }
  });
}
