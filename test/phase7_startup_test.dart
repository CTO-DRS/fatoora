import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/models/invoice.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test(
    'كشف بيانات الأعمال لا يحسب دليل الحسابات الافتراضي سجلاً قائماً',
    () async {
      final db = await DbHelper.openForTesting();
      addTearDown(() async => (await db.database).close());

      expect(await db.hasBusinessData(), isFalse);

      await (await db.database).insert('audit_log', {
        'entity': 'customer',
        'entity_id': 1,
        'action': 'create',
        'summary': 'إنشاء سجل عميل',
        'before_json': '',
        'after_json': '',
        'created_at': DateTime(2026, 1, 1).toIso8601String(),
      });
      expect(await db.hasBusinessData(), isTrue);

      await db.saveInvoice(
        InvoiceDoc(
          docNumber: '',
          docType: DocType.invoice,
          dateIso: DateTime(2026, 1, 1).toIso8601String(),
          clientName: 'عميل قائم',
          currency: 'ر.س',
          items: const [],
        ),
      );

      expect(await db.hasBusinessData(), isTrue);
    },
  );
}
