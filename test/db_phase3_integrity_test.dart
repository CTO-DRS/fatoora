import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/database/migrations.dart';
import 'package:fatoora/inventory/inventory_models.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _helpers = <DbHelper>[];

Future<DbHelper> _openDb() async {
  final helper = await DbHelper.openForTesting();
  _helpers.add(helper);
  return helper;
}

InvoiceDoc _invoice({
  String number = '',
  double paid = 0,
  DocType type = DocType.invoice,
}) => InvoiceDoc(
  docNumber: number,
  docType: type,
  dateIso: DateTime.now().toIso8601String(),
  clientName: 'عميل الاختبار',
  currency: 'SAR',
  paidAmount: paid,
  items: [
    InvoiceItem(
      id: InvoiceItem.newId(),
      code: 'S-1',
      type: 'سكر',
      quantity: 10,
      unitPrice: 10,
      cost: 2,
    ),
  ],
);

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
    'السداد السريع يصبح دفعة وقيدًا متوازنين، والحذف والاستعادة يعيدان بناءهما',
    () async {
      final helper = await _openDb();
      final doc = _invoice(paid: 30);
      final id = await helper.saveInvoice(doc);

      expect(doc.docNumber, 'FTR-0001');
      final db = await helper.database;
      final payments = await db.query(
        'payments',
        where: 'invoice_id = ?',
        whereArgs: [id],
      );
      expect(payments, hasLength(1));
      expect(payments.single['amount'], 30.0);

      final saleRows = await db.query(
        'journal',
        where: 'source_type = ? AND source_id = ?',
        whereArgs: ['sale', id],
      );
      expect(
        saleRows.any((row) => row['account'] == 'cogs' && row['debit'] == 20.0),
        isTrue,
      );
      expect(
        saleRows.any(
          (row) => row['account'] == 'inventory' && row['credit'] == 20.0,
        ),
        isTrue,
      );
      expect(
        saleRows.fold<double>(
          0,
          (sum, row) => sum + (row['debit'] as num).toDouble(),
        ),
        closeTo(
          saleRows.fold<double>(
            0,
            (sum, row) => sum + (row['credit'] as num).toDouble(),
          ),
          0.001,
        ),
      );
      final paymentRows = await db.query(
        'journal',
        where: 'source_type = ? AND source_id = ?',
        whereArgs: ['payment', id],
      );
      expect(paymentRows, hasLength(2));
      expect(
        paymentRows.fold<double>(
          0,
          (sum, row) => sum + (row['debit'] as num).toDouble(),
        ),
        closeTo(30, 0.001),
      );

      doc.docStatus = DocStatus.cancelled;
      await expectLater(helper.saveInvoice(doc), throwsA(isA<StateError>()));
      doc.docStatus = DocStatus.none;

      await helper.deleteInvoice(id);
      expect(
        await db.query('journal', where: 'source_id = ?', whereArgs: [id]),
        isEmpty,
      );
      await helper.restoreInvoice(doc);
      expect(doc.id, id);
      expect(
        await db.query('payments', where: 'invoice_id = ?', whereArgs: [id]),
        hasLength(1),
      );
      expect(
        await db.query('journal', where: 'source_id = ?', whereArgs: [id]),
        isNotEmpty,
      );

      doc.docType = DocType.quotation;
      await helper.saveInvoice(doc);
      expect(
        await db.query('payments', where: 'invoice_id = ?', whereArgs: [id]),
        isEmpty,
      );
      expect(
        await db.query('journal', where: 'source_id = ?', whereArgs: [id]),
        isEmpty,
      );
    },
  );

  test('متوسط التكلفة وآخرها يعاد اشتقاقهما بعد التعديل والحذف', () async {
    final helper = await _openDb();
    final db = await helper.database;
    final now = DateTime.now();
    final first = PurchaseDoc(
      supplierName: 'مورد أ',
      dateIso: now.subtract(const Duration(days: 3)).toIso8601String(),
      currency: 'SAR',
      lines: [PurchaseLine(itemName: 'سكر', quantity: 2, unitCost: 10)],
    );
    final firstId = await helper.savePurchase(first);
    final second = PurchaseDoc(
      supplierName: 'مورد ب',
      dateIso: now.subtract(const Duration(days: 1)).toIso8601String(),
      currency: 'SAR',
      lines: [PurchaseLine(itemName: 'سكر', quantity: 1, unitCost: 20)],
    );
    final secondId = await helper.savePurchase(second);
    final key = stockKeyFor(name: 'سكر');

    Future<Map<String, Object?>> catalog() async => (await db.query(
      'catalog_items',
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    )).single;

    expect((await catalog())['avg_cost'], closeTo(40 / 3, 0.001));
    expect((await catalog())['last_cost'], 20.0);

    second.id = secondId;
    second.lines
      ..clear()
      ..add(PurchaseLine(itemName: 'سكر', quantity: 3, unitCost: 30));
    await helper.savePurchase(second);
    expect((await catalog())['avg_cost'], 22.0);
    expect((await catalog())['last_cost'], 30.0);

    await helper.deletePurchase(secondId);
    expect((await catalog())['avg_cost'], 10.0);
    expect((await catalog())['last_cost'], 10.0);
    expect(
      await db.query(
        'stock_movements',
        where: "kind = 'purchase' AND ref_id = ?",
        whereArgs: [secondId],
      ),
      isEmpty,
    );
    expect(
      await db.query(
        'journal',
        where: "source_type = 'purchase' AND source_id = ?",
        whereArgs: [secondId],
      ),
      isEmpty,
    );
    expect(
      await db.query(
        'journal',
        where: "source_type = 'purchase' AND source_id = ?",
        whereArgs: [firstId],
      ),
      isNotEmpty,
    );
  });

  test(
    'ترقيم المستندات يمنع الرقم المكرر ويخصص الرقم التالي داخل الحفظ',
    () async {
      final helper = await _openDb();
      final first = _invoice();
      await helper.saveInvoice(first);
      final second = _invoice();
      await helper.saveInvoice(second);
      expect(first.docNumber, 'FTR-0001');
      expect(second.docNumber, 'FTR-0002');

      final db = await helper.database;
      final now = DateTime.now().toIso8601String();
      await expectLater(
        db.insert('invoices', {
          'doc_number': 'ftr-0001',
          'doc_type': 'invoice',
          'date_iso': now,
          'created_at': now,
          'updated_at': now,
        }),
        throwsA(isA<DatabaseException>()),
      );

      await expectLater(
        helper.saveInvoice(_invoice(number: ' ftr-0001 ')),
        throwsA(isA<StateError>()),
      );

      final purchase = PurchaseDoc(
        supplierName: 'مورد',
        dateIso: DateTime.now().toIso8601String(),
        lines: [PurchaseLine(itemName: 'سكر', quantity: 1, unitCost: 1)],
      );
      await helper.savePurchase(purchase);
      expect(purchase.docNumber, 'PUR-0001');
      await expectLater(
        db.insert('purchases', {
          'supplier_name': 'مورد مباشر',
          'date_iso': now,
          'doc_number': 'pur-0001',
          'created_at': now,
        }),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        helper.savePurchase(
          PurchaseDoc(
            supplierName: 'مورد آخر',
            dateIso: DateTime.now().toIso8601String(),
            docNumber: 'pur-0001',
            lines: [PurchaseLine(itemName: 'طحين', quantity: 1, unitCost: 2)],
          ),
        ),
        throwsA(isA<StateError>()),
      );
    },
  );

  test('الحفظ المتزامن يخصص أرقام فواتير فريدة داخل المعاملة', () async {
    final helper = await _openDb();
    final docs = List.generate(8, (_) => _invoice());
    await Future.wait(docs.map(helper.saveInvoice));

    expect(docs.map((doc) => doc.docNumber).toSet(), hasLength(docs.length));
    expect(
      docs.map((doc) => doc.docNumber).toSet(),
      containsAll(
        List.generate(8, (i) => 'FTR-${(i + 1).toString().padLeft(4, '0')}'),
      ),
    );
  });

  test(
    'ترحيل v10 يحول مبلغ السداد السريع القديم إلى دفعة وقيد دون تكرار',
    () async {
      final helper = await _openDb();
      final db = await helper.database;
      const now = '2026-11-28T10:00:00.000';
      final invoiceId = await db.insert('invoices', {
        'doc_number': 'OLD-FAST-1',
        'doc_type': 'invoice',
        'date_iso': now,
        'client_name': 'عميل قديم',
        'currency': 'SAR',
        'paid_amount': 25.0,
        'created_at': now,
        'updated_at': now,
      });
      await db.insert('invoice_items', {
        'invoice_id': invoiceId,
        'order_index': 0,
        'type': 'سكر',
        'quantity': 5.0,
        'unit_price': 10.0,
      });

      await db.transaction((txn) => migrateToV10(txn, nowIso: now));
      expect(
        await db.query(
          'payments',
          where: 'invoice_id = ?',
          whereArgs: [invoiceId],
        ),
        hasLength(1),
      );
      expect(
        await db.query(
          'journal',
          where: "source_type = 'payment' AND source_id = ?",
          whereArgs: [invoiceId],
        ),
        hasLength(2),
      );
      await db.transaction((txn) => migrateToV10(txn, nowIso: now));
      expect(
        await db.query(
          'payments',
          where: 'invoice_id = ?',
          whereArgs: [invoiceId],
        ),
        hasLength(1),
      );
      expect(
        await db.query(
          'journal',
          where: "source_type = 'payment' AND source_id = ?",
          whereArgs: [invoiceId],
        ),
        hasLength(2),
      );
    },
  );
}
