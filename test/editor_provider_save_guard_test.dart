/// اختبار: حفظ الفاتورة الرئيسي في `EditorProvider.save` ملفوف بـ
/// `DbHelper.guardWrite`، بحيث يُرفع عدّاد الكتابة أثناء الحفظ ويُمنع
/// تبديل المتجر حتى اكتماله.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/services/editor_provider.dart';

/// فئة وهمية ترث DbHelper (عبر منشئ الاختبار) وتُعطّل `saveInvoice` حتى
/// يُكمل الاختبار البوابة — فيُلاحَظ أن عدّاد الكتابة مرتفع أثناءها.
class _SpyDb extends DbHelper {
  _SpyDb() : super.forStub();
  final Completer<int> gate = Completer<int>();
  bool saveInvoiceCalled = false;

  @override
  Future<int> saveInvoice(InvoiceDoc doc) async {
    saveInvoiceCalled = true;
    return gate.future;
  }

  @override
  Future<List<InvoiceDoc>> getAllInvoices() async => const [];
}

void main() {
  setUp(() {
    DbHelper.activeStoreId = 'default';
  });

  test(
    'EditorProvider.save يرفع عدّاد الكتابة ويمنع تبديل المتجر أثناء الحفظ',
    () async {
      expect(
        DbHelper.isWriteInProgress,
        isFalse,
        reason: 'العدّاد صفري قبل الحفظ',
      );
      final db = _SpyDb();
      final doc = InvoiceDoc(
        docNumber: 'GUARD-1',
        dateIso: DateTime.now().toIso8601String(),
        items: [
          InvoiceItem(
            id: InvoiceItem.newId(),
            type: 'صنف اختبار',
            quantity: 1,
            unitPrice: 10,
          ),
        ],
      );
      final editor = EditorProvider(doc: doc, db: db);

      // نُطلق الحفظ دون انتظاره — سيصل إلى saveInvoice ويبقى معلقاً عند البوابة.
      final result = editor.save(confirmWarnings: (_) async => true);
      // نمنح الحلقة الزمنة للوصول إلى داخل guardWrite.
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(db.saveInvoiceCalled, isTrue, reason: 'استُدعي saveInvoice');
      expect(
        DbHelper.isWriteInProgress,
        isTrue,
        reason: 'العدّاد مرفوع أثناء الحفظ',
      );
      // تبديل المتجر أثناء الكتابة يجب أن يُرفض.
      expect(
        () => db.switchStore('other_store'),
        throwsA(isA<StateError>()),
        reason: 'switchStore يرمي أثناء كتابة جارية',
      );

      // نُكمل البوابة فينتهي الحفظ ويُنقص العدّاد.
      db.gate.complete(42);
      final r = await result;
      expect(r.isSaved, isTrue);
      expect(doc.id, 42);
      expect(
        DbHelper.isWriteInProgress,
        isFalse,
        reason: 'العدّاد صفري بعد الحفظ',
      );
      editor.dispose();
    },
  );

  test('EditorProvider.save يُنقص العدّاد حتى عند فشل saveInvoice', () async {
    final db = _SpyDb();
    final doc = InvoiceDoc(
      docNumber: 'GUARD-2',
      dateIso: DateTime.now().toIso8601String(),
      items: [
        InvoiceItem(
          id: InvoiceItem.newId(),
          type: 'صنف اختبار',
          quantity: 1,
          unitPrice: 10,
        ),
      ],
    );
    final editor = EditorProvider(doc: doc, db: db);
    // نُفشل الحفظ عمداً بإكمال البوابة بقيمة ثم رمي لاحق… أبسط: نُغلق البوابة بخطأ.
    final result = editor.save(confirmWarnings: (_) async => true);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(DbHelper.isWriteInProgress, isTrue);
    db.gate.completeError(StateError('فشل مقصود'));
    final r = await result;
    expect(r.isSaved, isFalse, reason: 'الحفظ فشل');
    expect(
      DbHelper.isWriteInProgress,
      isFalse,
      reason: 'العدّاد نُقص حتى بعد الفشل',
    );
    editor.dispose();
  });
}
