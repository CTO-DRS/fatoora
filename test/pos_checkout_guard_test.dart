/// اختبار: حفظ فاتورة إتمام البيع في نقاط البيع ملفوف بـ
/// `DbHelper.guardWrite` عبر `guardSaveInvoice`، بحيث يُرفع عدّاد الكتابة
/// أثناء الحفظ ويُمنع تبديل المتجر.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/services/store_write_guard.dart';

class _SpyDb extends DbHelper {
  _SpyDb() : super.forStub();
  final Completer<int> gate = Completer<int>();
  bool saveInvoiceCalled = false;

  @override
  Future<int> saveInvoice(InvoiceDoc doc) async {
    saveInvoiceCalled = true;
    return gate.future;
  }
}

void main() {
  setUp(() {
    DbHelper.activeStoreId = 'default';
  });

  test(
    'guardSaveInvoice يرفع عدّاد الكتابة ويمنع تبديل المتجر أثناء الحفظ',
    () async {
      expect(DbHelper.isWriteInProgress, isFalse);
      final db = _SpyDb();
      final doc = InvoiceDoc(
        docNumber: 'POS-1',
        dateIso: DateTime.now().toIso8601String(),
        items: [
          InvoiceItem(
            id: InvoiceItem.newId(),
            type: 'صنف بيع',
            quantity: 2,
            unitPrice: 25,
          ),
        ],
      );

      final future = guardSaveInvoice(doc, db: db);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(db.saveInvoiceCalled, isTrue);
      expect(
        DbHelper.isWriteInProgress,
        isTrue,
        reason: 'العدّاد مرفوع أثناء حفظ فاتورة نقطة البيع',
      );
      expect(() => db.switchStore('branch_b'), throwsA(isA<StateError>()));

      db.gate.complete(7);
      final id = await future;
      expect(id, 7);
      expect(DbHelper.isWriteInProgress, isFalse);
    },
  );

  test('guardSaveInvoice يُنقص العدّاد حتى عند فشل saveInvoice', () async {
    final db = _SpyDb();
    final doc = InvoiceDoc(
      docNumber: 'POS-2',
      dateIso: DateTime.now().toIso8601String(),
      items: [
        InvoiceItem(
          id: InvoiceItem.newId(),
          type: 'صنف بيع',
          quantity: 1,
          unitPrice: 5,
        ),
      ],
    );
    final future = guardSaveInvoice(doc, db: db);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(DbHelper.isWriteInProgress, isTrue);
    db.gate.completeError(StateError('فشل مقصود'));
    await expectLater(future, throwsA(isA<StateError>()));
    expect(DbHelper.isWriteInProgress, isFalse);
  });
}
