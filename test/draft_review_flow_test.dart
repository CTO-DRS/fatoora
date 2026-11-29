import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/services/editor_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late DbHelper db;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    db = await DbHelper.openForTesting();
  });

  tearDown(() async {
    await (await db.database).close();
  });

  test('الحفظ العادي يحافظ على المسودة، ثم الاعتماد الصريح يزيلها', () async {
    final doc = InvoiceDoc(
      docNumber: '',
      dateIso: '2026-11-29T00:00:00',
      clientName: 'عميل الاختبار',
      currency: 'SAR',
      isDraft: true,
      items: [
        InvoiceItem(
          id: InvoiceItem.newId(),
          type: 'صنف الاختبار',
          quantity: 2,
          unitPrice: 10,
        ),
      ],
    );
    final editor = EditorProvider(doc: doc, db: db, defaultCurrency: 'SAR');

    final draftSave = await editor.save();
    expect(draftSave.status, EditorSaveStatus.saved);
    var docs = await db.getAllInvoices();
    expect(docs.single.isDraft, isTrue);

    editor.setDraft(false);
    final approvedSave = await editor.save();
    expect(approvedSave.status, EditorSaveStatus.saved);
    docs = await db.getAllInvoices();
    expect(docs.single.isDraft, isFalse);
    editor.dispose();
  });
}
