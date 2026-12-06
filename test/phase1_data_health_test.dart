/// اختبارات المرحلة 1 — صحة البيانات والمحاسبة (R5/R6/R10/R12/R19).
///
/// تغطي: عازل PIN التصاعدي ([PinThrottle])، بارامتر البنك في قيود
/// المشتريات وإشعارات الدائن، فحص تفرد أرقام المستندات باستعلام SQL
/// مفهرس، الاستعلامات المجهزة بصفحات، التحديث الجزئي للمزود بدل
/// التحميل الكامل، وتغليف نقاط الكتابة داخل DbHelper نفسه.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/accounting/double_entry.dart';
import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/inventory/inventory_models.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/security/security_policy_engine.dart';
import 'package:fatoora/services/invoices_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

InvoiceDoc _doc({
  required String number,
  DocType type = DocType.invoice,
  String client = 'عميل',
  bool stamped = false,
}) {
  final doc = InvoiceDoc(
    docNumber: number,
    docType: type,
    dateIso: '2026-01-01',
    clientName: client,
    currency: 'SAR',
    vatRate: 15,
    items: [
      InvoiceItem(
        id: InvoiceItem.newId(),
        type: 'صنف تجريبي',
        quantity: 2,
        unitPrice: 100,
      ),
    ],
  );
  if (stamped) {
    doc.zatcaQr = 'qr-data';
    doc.zatcaUuid = 'uuid-1234';
  }
  return doc;
}

void main() {
  setUpAll(() {
    // بيئة قاعدة معزولة بنفس نمط اختبارات القاعدة الحالية.
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  var dbSeq = 0;

  /// قاعدة معزولة لكل اختبار بمسار فريد — ':memory:' في sqflite_ffi
  /// مفردة مشتركة داخل الملف الواحد فلا تعزل بين الاختبارات.
  Future<DbHelper> freshDb() async {
    dbSeq++;
    final path =
        '${Directory.systemTemp.path}/fatoora_phase1_${dbSeq}_'
        '${DateTime.now().microsecondsSinceEpoch}.db';
    return DbHelper.openForTesting(path: path);
  }

  group('PinThrottle — القفل التصاعدي لمحاولات PIN (R5)', () {
    test('يسمح بأقل من الحد دون أي قفل', () {
      var t = DateTime(2026, 1, 1, 10);
      final throttle = PinThrottle(now: () => t);
      for (var i = 0; i < SecurityPolicyEngine.defaultMaxAttempts - 1; i++) {
        throttle.recordFailure();
      }
      expect(throttle.attempts, SecurityPolicyEngine.defaultMaxAttempts - 1);
      expect(throttle.isLockoutActive, isFalse);
      expect(throttle.canAttemptNow, isTrue);
    });

    test('تدرج التأخيرات: 1د ثم 5د ثم 15د ثم 60د وفق عدد المحاولات', () {
      var t = DateTime(2026, 1, 1, 10);
      final throttle = PinThrottle(now: () => t);
      for (var i = 0; i < 4; i++) {
        throttle.recordFailure(); // المحاولات 1..4 — تحت الحد
      }
      expect(throttle.canAttemptNow, isTrue);

      throttle.recordFailure(); // 5
      expect(throttle.remainingLockout, const Duration(minutes: 1));
      expect(throttle.canAttemptNow, isFalse);

      t = t.add(const Duration(minutes: 1, seconds: 1));
      expect(throttle.canAttemptNow, isTrue);
      throttle.recordFailure(); // 6 — لم تبلغ 7 بعد
      expect(throttle.remainingLockout, const Duration(minutes: 1));

      t = t.add(const Duration(minutes: 1, seconds: 1));
      throttle.recordFailure(); // 7
      expect(throttle.remainingLockout, const Duration(minutes: 5));

      t = t.add(const Duration(minutes: 5, seconds: 1));
      throttle.recordFailure(); // 8
      throttle.recordFailure(); // 9
      t = t.add(const Duration(minutes: 5, seconds: 1));
      throttle.recordFailure(); // 10
      expect(throttle.remainingLockout, const Duration(minutes: 15));

      t = t.add(const Duration(minutes: 15, seconds: 1));
      throttle.recordFailure(); // 11
      throttle.recordFailure(); // 12
      throttle.recordFailure(); // 13
      throttle.recordFailure(); // 14
      t = t.add(const Duration(minutes: 15, seconds: 1));
      throttle.recordFailure(); // 15
      expect(throttle.remainingLockout, const Duration(minutes: 60));
    });

    test('النجاح يصفّر العدّاد ونافذة القفل بالكامل', () {
      final throttle = PinThrottle();
      for (var i = 0; i < 7; i++) {
        throttle.recordFailure();
      }
      expect(throttle.isLockoutActive, isTrue);
      throttle.recordSuccess();
      expect(throttle.attempts, 0);
      expect(throttle.isLockoutActive, isFalse);
      expect(throttle.remainingLockout, Duration.zero);
      expect(throttle.canAttemptNow, isTrue);
    });
  });

  group('بارامتر البنك في خطط القيود (R12)', () {
    test(
      'planPurchase يقيد الدفع على البنك عند isBank=true وعلى الصندوق خلاف ذلك',
      () {
        final bank = PostingPlans.planPurchase(
          dateIso: '2026-01-01',
          currency: 'SAR',
          sourceId: 1,
          subtotal: 100,
          vatAmount: 15,
          total: 115,
          paidAmount: 115,
          isBank: true,
        );
        expect(bank.ok, isTrue);
        expect(bank.entry!.isBalanced, isTrue);
        final bankCredit = bank.entry!.lines
            .where((l) => l.credit > 0)
            .map((l) => l.account);
        expect(bankCredit, contains('bank'));
        expect(bankCredit, isNot(contains('cash')));

        final cash = PostingPlans.planPurchase(
          dateIso: '2026-01-01',
          currency: 'SAR',
          sourceId: 2,
          subtotal: 100,
          vatAmount: 15,
          total: 115,
          paidAmount: 50,
        );
        expect(cash.ok, isTrue);
        expect(
          cash.entry!.lines.where((l) => l.credit > 0).map((l) => l.account),
          contains('cash'),
        );
      },
    );

    test('planCreditNote يرد بنكياً عند isBank=true', () {
      final note = PostingPlans.planCreditNote(
        dateIso: '2026-01-01',
        currency: 'SAR',
        sourceId: 3,
        netTotal: 100,
        vatAmount: 15,
        grandTotal: 115,
        refundedAmount: 115,
        isBank: true,
      );
      expect(note.ok, isTrue);
      expect(note.entry!.isBalanced, isTrue);
      expect(
        note.entry!.lines.where((l) => l.credit > 0).map((l) => l.account),
        contains('bank'),
      );
    });

    test(
      'المشتريات البنكية تُخزن عمود is_bank وتُقيَّد على البنك في الدفتر',
      () async {
        final db = await freshDb();
        final purchase = PurchaseDoc(
          supplierName: 'مورد البنك',
          dateIso: '2026-01-01',
          vatRate: 15,
          paidAmount: 115,
          isBank: true,
          lines: [PurchaseLine(itemName: 'صنف', quantity: 1, unitCost: 100)],
        );
        final id = await db.savePurchase(purchase);
        expect(id, greaterThan(0));

        final bankLines = await db.getJournal(
          account: 'bank',
          sourceType: 'purchase',
        );
        expect(bankLines, isNotEmpty);

        final cashPurchase = PurchaseDoc(
          supplierName: 'مورد النقد',
          dateIso: '2026-01-01',
          vatRate: 15,
          paidAmount: 57.5,
          lines: [PurchaseLine(itemName: 'صنف', quantity: 1, unitCost: 50)],
        );
        await db.savePurchase(cashPurchase);
        final cashLines = await db.getJournal(
          account: 'cash',
          sourceType: 'purchase',
        );
        expect(cashLines, isNotEmpty);

        final loaded = await db.getPurchases();
        expect(loaded.map((p) => p.isBank), contains(true));
        expect(loaded.map((p) => p.isBank), contains(false));
      },
    );
  });

  group('تفرد أرقام المستندات باستعلام مفهرس (R10)', () {
    test(
      'يرفض التطابق حتى مع اختلاف الحالة والحواف ويقبل الأنواع المختلفة',
      () async {
        final db = await freshDb();
        await db.saveInvoice(_doc(number: 'FTR-0001', client: 'أ'));

        // تطابق بعد المسافات وحالة الأحرف — مرفوض.
        await expectLater(
          db.saveInvoice(_doc(number: '  ftr-0001 ', client: 'ب')),
          throwsStateError,
        );

        // رقم آخر من النوع نفسه — مقبول.
        final id = await db.saveInvoice(_doc(number: 'FTR-0002', client: 'ج'));
        expect(id, greaterThan(0));

        // الرقم نفسه لنوع مستند مختلف — مقبول.
        final noteId = await db.saveInvoice(
          _doc(number: 'FTR-0001', type: DocType.creditNote, client: 'د'),
        );
        expect(noteId, greaterThan(0));
      },
    );
  });

  group('الاستعلامات المجهزة بصفحات (R6)', () {
    test(
      'الترقيم والفلترة والبحث والمختومة والأعداد — بلا تكرار ولا فقدان',
      () async {
        final db = await freshDb();
        for (var i = 1; i <= 5; i++) {
          await db.saveInvoice(_doc(number: 'FTR-000$i', client: 'عميل $i'));
        }
        await db.saveInvoice(
          _doc(number: 'JRD-0001', type: DocType.inventory, client: 'جرد'),
        );
        await db.saveInvoice(
          _doc(number: 'FTR-0006', client: 'ختم', stamped: true),
        );

        expect(await db.countInvoices(), 7);
        expect(await db.countInvoices(docType: DocType.invoice), 6);
        expect(await db.countInvoices(stampedOnly: true), 1);

        // صفحات نوع الفاتورة: 2 + 2 + 2 = 6 بلا تكرار.
        final page1 = await db.getInvoicesPage(
          docType: DocType.invoice,
          limit: 2,
          offset: 0,
        );
        final page2 = await db.getInvoicesPage(
          docType: DocType.invoice,
          limit: 2,
          offset: 2,
        );
        final page3 = await db.getInvoicesPage(
          docType: DocType.invoice,
          limit: 2,
          offset: 4,
        );
        expect(page1.length, 2);
        expect(page2.length, 2);
        expect(page3.length, 2);
        final seen = [
          ...page1,
          ...page2,
          ...page3,
        ].map((d) => d.docNumber).toSet();
        expect(seen.length, 6);

        // الأحدث حفظاً أولاً — آخر مستند هو المختوم FTR-0006، وتحمل الصفحة أصنافه.
        expect(page1.first.docNumber, 'FTR-0006');
        expect(page1.first.items, isNotEmpty);

        // المختومة فقط.
        final stampedPage = await db.getInvoicesPage(stampedOnly: true);
        expect(stampedPage.map((d) => d.docNumber).toList(), ['FTR-0006']);

        // بحث باسم العميل ورقم المستند (غير حساس للحالة).
        final byClient = await db.getInvoicesPage(search: 'عميل 3');
        expect(byClient.map((d) => d.docNumber).toList(), ['FTR-0003']);
        final byNumber = await db.getInvoicesPage(search: 'ftr-000');
        expect(byNumber.length, 6);

        // أرقام المستندات (عمود واحد) للاستخدامات الخفيفة.
        final numbers = await db.getInvoiceDocNumbers();
        expect(numbers.length, 7);
        expect(numbers, contains('FTR-0001'));
      },
    );
  });

  group('التحديث الجزئي للمزود بدل التحميل الكامل (R6)', () {
    test('refreshInvoice يجلب المستند المتأثر فقط ويزيل المحذوف', () async {
      final db = await freshDb();
      final provider = InvoicesProvider(db);
      final doc = _doc(number: 'FTR-0001', client: 'أصل');
      final id = await db.saveInvoice(doc);
      doc.id = id;
      await provider.load();
      expect(provider.allInvoices.length, 1);

      // تعديل خارج المزود ثم تحديث جزئي — الذاكرة تعكس القاعدة.
      doc.clientName = 'معدّل';
      await db.saveInvoice(doc);
      await provider.refreshInvoice(id);
      expect(provider.allInvoices.length, 1);
      expect(provider.allInvoices.first.clientName, 'معدّل');

      // حذف خارجي ثم تحديث جزئي — يُزال من الذاكرة.
      await db.deleteInvoice(id);
      await provider.refreshInvoice(id);
      expect(provider.allInvoices, isEmpty);

      // id=null لا تفعل شيئاً بأمان.
      await provider.refreshInvoice(null);
      expect(provider.allInvoices, isEmpty);
    });
  });

  group('تغليف نقاط الكتابة داخل DbHelper (R19)', () {
    test(
      'الكتابة ترفع عدّاد guardWrite — تبديل المتجر مرفوض أثناءها',
      () async {
        final db = await freshDb();
        final write = db.saveSupplier(SupplierRecord(name: 'مورد'));
        expect(DbHelper.isWriteInProgress, isTrue);
        await expectLater(db.switchStore('other'), throwsStateError);
        await write;
        expect(DbHelper.isWriteInProgress, isFalse);
      },
    );
  });
}
