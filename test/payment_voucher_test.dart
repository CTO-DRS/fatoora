import 'dart:io';

import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/database/migrations.dart' show kDbVersion, migrateToV24;
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/models/payment.dart';
import 'package:fatoora/models/payment_voucher.dart';
import 'package:fatoora/models/receipt_voucher.dart';
import 'package:fatoora/screens/payment_vouchers_screen.dart';
import 'package:fatoora/services/payment_voucher_pdf_service.dart';
import 'package:fatoora/services/settings_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _helpers = <DbHelper>[];

Future<DbHelper> _open() async {
  final h = await DbHelper.openForTesting();
  _helpers.add(h);
  return h;
}

PaymentVoucher _v(
  String number, {
  double amount = 250,
  PaymentMethod method = PaymentMethod.cash,
  String account = 'expenses',
}) => PaymentVoucher(
  number: number,
  dateIso: '2026-12-07',
  payeeName: 'مورد الأمل',
  amount: amount,
  method: method,
  purpose: 'دفعة',
  account: account,
);

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  tearDown(() async {
    for (final h in _helpers) {
      await (await h.database).close();
    }
    _helpers.clear();
  });

  test('المخطط v24 وجدول سندات الصرف ضمن النسخ الاحتياطي', () {
    expect(kDbVersion, greaterThanOrEqualTo(24));
    expect(DbHelper.backupTableNames, contains('payment_vouchers'));
  });

  test('التحقق: مستفيد ومبلغ ونوع صرف', () {
    expect(_v('PV-0001').validate(), isEmpty);
    expect(_v('PV-0001', amount: 0).validate(), isNotEmpty);
    expect(_v('PV-0001', account: 'x').validate(), isNotEmpty);
    expect(
      PaymentVoucher(
        number: 'PV-0001',
        dateIso: '2026-12-07',
        payeeName: ' ',
        amount: 5,
      ).validate(),
      contains('اسم المستفيد مطلوب'),
    );
  });

  test('ترقيم PV وقيد متوازن: مصروف من الصندوق وسداد مورد من البنك', () async {
    final h = await _open();
    expect(await h.nextPaymentVoucherNumber(), 'PV-0001');
    final a = await h.savePaymentVoucher(_v('PV-0001'));
    expect(await h.nextPaymentVoucherNumber(), 'PV-0002');
    final b = await h.savePaymentVoucher(
      _v(
        'PV-0002',
        amount: 400,
        method: PaymentMethod.bankTransfer,
        account: 'payable',
      ),
    );
    final ja = await h.getJournal(
      sourceType: 'payment_voucher',
      sourceId: a.id,
    );
    expect(ja.fold<double>(0, (s, e) => s + e.debit), 250);
    expect(ja.fold<double>(0, (s, e) => s + e.credit), 250);
    expect(ja.any((e) => e.account == 'expenses' && e.debit == 250), isTrue);
    expect(ja.any((e) => e.account == 'cash' && e.credit == 250), isTrue);
    final jb = await h.getJournal(
      sourceType: 'payment_voucher',
      sourceId: b.id,
    );
    expect(jb.any((e) => e.account == 'payable' && e.debit == 400), isTrue);
    expect(jb.any((e) => e.account == 'bank' && e.credit == 400), isTrue);
    expect(await h.getPaymentVouchers(), hasLength(2));
  });

  test('سند غير صالح أو رقم مكرر لا يترك قيداً', () async {
    final h = await _open();
    await expectLater(
      h.savePaymentVoucher(_v('PV-0001', amount: 0)),
      throwsArgumentError,
    );
    await h.savePaymentVoucher(_v('PV-0001'));
    await expectLater(h.savePaymentVoucher(_v('PV-0001')), throwsA(anything));
    expect(await h.getPaymentVouchers(), hasLength(1));
    final j = await h.getJournal(sourceType: 'payment_voucher');
    expect(j, hasLength(2));
  });

  test('النسخة الاحتياطية تحمل سندات الصرف', () async {
    final h = await _open();
    await h.savePaymentVoucher(_v('PV-0001'));
    final snap = await h.readBackupSnapshot();
    expect(snap['payment_vouchers'], hasLength(1));
  });

  test('حفظ فاتورة بنفس المعرّف لا يمحو قيود سندي القبض والصرف', () async {
    final h = await _open();
    final pv = await h.savePaymentVoucher(_v('PV-0001'));
    final rv = await h.saveReceiptVoucher(
      ReceiptVoucher(
        number: 'RV-0001',
        dateIso: '2026-12-07',
        payerName: 'عميل',
        amount: 80,
      ),
    );
    final id = await h.saveInvoice(
      InvoiceDoc(
        docNumber: 'INV-1',
        docType: DocType.invoice,
        dateIso: '2026-12-01',
        clientName: 'عميل',
        currency: 'ر.س',
        items: [
          InvoiceItem(
            id: 'i',
            code: 'A',
            type: 'صنف',
            quantity: 1,
            unitPrice: 100,
          ),
        ],
        paidAmount: 50,
      ),
    );
    expect(id, pv.id); // المعرّفات متقاطعة عمداً في هذا السيناريو
    final doc = (await h.getInvoice(id))!;
    await h.saveInvoice(doc); // إعادة الحفظ تعيد بناء قيود الفاتورة
    expect(
      await h.getJournal(sourceType: 'payment_voucher', sourceId: pv.id),
      hasLength(2),
    );
    expect(
      await h.getJournal(sourceType: 'receipt_voucher', sourceId: rv.id),
      hasLength(2),
    );
  });

  test(
    'ترحيل v24 يعيد وسم قيود سند القبض فقط ولا يمس دفعات الفواتير',
    () async {
      final h = await _open();
      final db = await h.database;
      Future<void> line(String g, String desc, int src) =>
          db.insert('journal', {
            'date_iso': '2026-12-01',
            'account': 'cash',
            'debit': 10.0,
            'credit': 0.0,
            'currency': 'ر.س',
            'description': desc,
            'source_type': 'payment',
            'source_id': src,
            'entry_group': g,
            'created_at': '2026-12-01',
          });
      await line('g1', 'سند قبض RV-0001 من س', 1);
      await line('g1', 'خفض ذمم العميل', 1);
      await line('g2', 'تحصيل من عميل (INV-1)', 1);
      await migrateToV24(db, nowIso: '2026-12-07T00:00:00');
      final rv = await db.query(
        'journal',
        where: "source_type='receipt_voucher'",
      );
      final pay = await db.query('journal', where: "source_type='payment'");
      expect(rv, hasLength(2));
      expect(pay.where((r) => r['entry_group'] == 'g2'), hasLength(1));
    },
  );

  test('PDF سند الصرف يُبنى ويحمل التوقيع الثابت', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final bytes = await PaymentVoucherPdfService.build(
      _v('PV-0001', amount: 1250.5),
      org: const OrgInfo(name: 'متجر النور', phone: '0551234567'),
    );
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(bytes.length, greaterThan(2000));
    expect(
      File('lib/services/payment_voucher_pdf_service.dart').readAsStringSync(),
      contains('pdfFooterSignature('),
    );
    expect(
      PaymentVoucherPdfService.fileName(_v('PV-0007')),
      'سند صرف PV-0007.pdf',
    );
  });

  testWidgets('شاشة سندات الصرف: ترفض الحفظ بلا مستفيد ومبلغ', (tester) async {
    await tester.runAsync(() async {
      final h = await _open();
      DbHelper.setInstanceForTesting(h);
    });
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => SettingsProvider(),
        child: const MaterialApp(home: PaymentVouchersScreen()),
      ),
    );
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('voucher_new')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('voucher_acc_payable')), findsOneWidget);
    await tester.tap(find.byKey(const Key('voucher_save')));
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();
    expect(find.text('اسم المستفيد مطلوب'), findsOneWidget);
  });

  group('تعديل وحذف السندات وعكس أثرها', () {
    test(
      'سند صرف: حذف يزيل القيد والصف، وتعديل يعيد القيد بالمبلغ الجديد',
      () async {
        final h = await _open();
        final a = await h.savePaymentVoucher(_v('PV-0001'));
        final edited = await h.updatePaymentVoucher(
          a,
          _v('PV-0001', amount: 90, method: PaymentMethod.bankTransfer),
        );
        final list = await h.getPaymentVouchers();
        expect(list, hasLength(1));
        expect(list.single.amount, 90);
        final j = await h.getJournal(
          sourceType: 'payment_voucher',
          sourceId: edited.id,
        );
        expect(j.fold<double>(0, (s, e) => s + e.credit), 90);
        expect(j.any((e) => e.account == 'bank'), isTrue);
        expect((await h.getJournal(sourceType: 'payment_voucher')).length, 2);
        await h.deletePaymentVoucher(edited);
        expect(await h.getPaymentVouchers(), isEmpty);
        expect(await h.getJournal(sourceType: 'payment_voucher'), isEmpty);
      },
    );

    test('سند قبض مستقل: حذف يزيل قيده', () async {
      final h = await _open();
      final r = await h.saveReceiptVoucher(
        ReceiptVoucher(
          number: 'RV-0001',
          dateIso: '2026-12-07',
          payerName: 'عميل',
          amount: 60,
        ),
      );
      expect(await h.getJournal(sourceType: 'receipt_voucher'), hasLength(2));
      await h.deleteReceiptVoucher(r);
      expect(await h.getReceiptVouchers(), isEmpty);
      expect(await h.getJournal(sourceType: 'receipt_voucher'), isEmpty);
    });

    test(
      'سند قبض مسجّل على فاتورة: الحذف يعيد المتبقي، والتعديل يعيد التسجيل',
      () async {
        final h = await _open();
        final id = await h.saveInvoice(
          InvoiceDoc(
            docNumber: 'INV-5',
            docType: DocType.invoice,
            dateIso: '2026-12-01',
            clientName: 'عميل',
            currency: 'ر.س',
            items: [
              InvoiceItem(
                id: 'i',
                code: 'A',
                type: 'صنف',
                quantity: 1,
                unitPrice: 300,
              ),
            ],
          ),
        );
        ReceiptVoucher rv(double amt) => ReceiptVoucher(
          number: 'RV-0001',
          dateIso: '2026-12-07',
          payerName: 'عميل',
          amount: amt,
          invoiceRef: 'INV-5',
        );
        final r = await h.saveReceiptVoucher(rv(100), applyToInvoice: true);
        expect(r.invoiceId, id);
        expect((await h.getInvoice(id))!.remaining, 200);
        final e = await h.updateReceiptVoucher(
          r,
          rv(250),
          applyToInvoice: true,
        );
        expect((await h.getInvoice(id))!.remaining, 50);
        expect(e.invoiceId, id);
        // تعديل فاشل (يتجاوز المتبقي) يستعيد السند القديم كما كان
        await expectLater(
          h.updateReceiptVoucher(e, rv(999), applyToInvoice: true),
          throwsArgumentError,
        );
        expect((await h.getInvoice(id))!.remaining, 50);
        expect(await h.getReceiptVouchers(), hasLength(1));
        final cur = (await h.getReceiptVouchers()).single;
        await h.deleteReceiptVoucher(cur);
        final doc = (await h.getInvoice(id))!;
        expect(doc.remaining, 300);
        expect(doc.payments, isEmpty);
        expect(await h.getReceiptVouchers(), isEmpty);
      },
    );

    test('المستحق لمورد يُخفَّض بسندات صرفه فقط', () async {
      final h = await _open();
      expect(await h.getSupplierPayable('مورد الأمل'), 0);
      await h.savePaymentVoucher(_v('PV-0001', account: 'payable'));
      await h.savePaymentVoucher(_v('PV-0002', amount: 10));
      expect(await h.getSupplierPayable(' مورد الأمل '), -250);
      expect(await h.getSupplierPayable('غيره'), 0);
    });
  });

  testWidgets('القائمة: بحث وإجمالي، ثم حذف بتأكيد يعكس القيد', (tester) async {
    late DbHelper h;
    await tester.runAsync(() async {
      h = await _open();
      DbHelper.setInstanceForTesting(h);
      await h.savePaymentVoucher(_v('PV-0001', amount: 100));
      await h.savePaymentVoucher(
        PaymentVoucher(
          number: 'PV-0002',
          dateIso: '2026-12-07',
          payeeName: 'شركة الكهرباء',
          amount: 50,
        ),
      );
    });
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => SettingsProvider(),
        child: const MaterialApp(home: PaymentVouchersScreen()),
      ),
    );
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();
    expect(find.textContaining('PV-0001'), findsOneWidget);
    expect(find.textContaining('PV-0002'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('voucher_search')), 'الكهرباء');
    await tester.pump();
    expect(find.textContaining('PV-0001'), findsNothing);
    expect(find.textContaining('PV-0002'), findsOneWidget);
    await tester.tap(find.textContaining('PV-0002'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('voucher_act_delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('voucher_delete_confirm')));
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump();
    final left = await tester.runAsync(() => h.getPaymentVouchers());
    expect(left!.map((e) => e.number), ['PV-0001']);
    final j = await tester.runAsync(
      () => h.getJournal(sourceType: 'payment_voucher'),
    );
    expect(j, hasLength(2));
  });
}
