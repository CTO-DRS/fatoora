import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/database/migrations.dart' show kDbVersion;
import 'dart:io';

import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/models/payment.dart';
import 'package:fatoora/screens/receipt_vouchers_screen.dart';
import 'package:fatoora/services/receipt_voucher_pdf_service.dart';
import 'package:fatoora/services/settings_provider.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:fatoora/models/receipt_voucher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _helpers = <DbHelper>[];

Future<DbHelper> _open() async {
  final h = await DbHelper.openForTesting();
  _helpers.add(h);
  return h;
}

ReceiptVoucher _v(
  String number, {
  double amount = 150,
  PaymentMethod method = PaymentMethod.cash,
  String payer = 'مؤسسة النور',
  String invoiceRef = '',
}) => ReceiptVoucher(
  number: number,
  dateIso: '2026-12-07',
  payerName: payer,
  amount: amount,
  method: method,
  purpose: 'دفعة على الحساب',
  invoiceRef: invoiceRef,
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

  test('المخطط v23 وجدول السندات ضمن النسخ الاحتياطي', () {
    expect(kDbVersion, greaterThanOrEqualTo(23));
    expect(DbHelper.backupTableNames, contains('receipt_vouchers'));
  });

  test('التحقق: دافع ومبلغ وتاريخ', () {
    expect(_v('RV-1').validate(), isEmpty);
    expect(_v('RV-1', amount: 0).validate(), isNotEmpty);
    expect(_v('RV-1', amount: -5).validate(), isNotEmpty);
    expect(_v('RV-1', payer: '  ').validate(), isNotEmpty);
    expect(
      ReceiptVoucher(
        number: 'x',
        dateIso: 'bad',
        payerName: 'a',
        amount: 1,
      ).validate(),
      isNotEmpty,
    );
  });

  test('ترقيم متسلسل، حفظ، وقيد محاسبي متوازن بنفس المعاملة', () async {
    final h = await _open();
    expect(await h.nextReceiptNumber(), 'RV-0001');
    final a = await h.saveReceiptVoucher(_v(await h.nextReceiptNumber()));
    expect(a.id, isNotNull);
    expect(await h.nextReceiptNumber(), 'RV-0002');
    final b = await h.saveReceiptVoucher(
      _v('RV-0002', amount: 300, method: PaymentMethod.bankTransfer),
    );
    final list = await h.getReceiptVouchers();
    expect(list.map((e) => e.number), containsAll(['RV-0001', 'RV-0002']));
    expect(list.first.payerName, 'مؤسسة النور');

    final ja = await h.getJournal(
      sourceType: 'receipt_voucher',
      sourceId: a.id,
    );
    expect(ja.fold<double>(0, (s, e) => s + e.debit), 150);
    expect(ja.fold<double>(0, (s, e) => s + e.credit), 150);
    expect(ja.any((e) => e.account == 'cash' && e.debit == 150), isTrue);
    final jb = await h.getJournal(
      sourceType: 'receipt_voucher',
      sourceId: b.id,
    );
    expect(jb.any((e) => e.account == 'bank' && e.debit == 300), isTrue);
    expect(jb.any((e) => e.account == 'receivable' && e.credit == 300), isTrue);
  });

  test('سند غير صالح لا يُحفظ ولا يقيّد شيئاً، ورقم مكرر يُرفض', () async {
    final h = await _open();
    await expectLater(
      h.saveReceiptVoucher(_v('RV-0001', amount: 0)),
      throwsArgumentError,
    );
    expect(await h.getReceiptVouchers(), isEmpty);
    await h.saveReceiptVoucher(_v('RV-0001'));
    final before = (await h.getJournal()).length;
    await expectLater(h.saveReceiptVoucher(_v('RV-0001')), throwsA(anything));
    expect((await h.getReceiptVouchers()).length, 1);
    expect((await h.getJournal()).length, before);
  });

  test('النسخة الاحتياطية تحمل السندات', () async {
    final h = await _open();
    await h.saveReceiptVoucher(_v('RV-0001'));
    final snap = await h.readBackupSnapshot();
    expect(snap['receipt_vouchers'], hasLength(1));
  });

  test('PDF السند يُبنى صالحاً ويحمل التوقيع الثابت', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final bytes = await ReceiptVoucherPdfService.build(
      _v('RV-0001', amount: 1250.5),
      org: const OrgInfo(name: 'متجر النور', phone: '0551234567'),
    );
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(bytes.length, greaterThan(2000));
    final src = File(
      'lib/services/receipt_voucher_pdf_service.dart',
    ).readAsStringSync();
    expect(src, contains('pdfFooterSignature('));
    expect(
      ReceiptVoucherPdfService.fileName(_v('RV-0007')),
      'سند قبض RV-0007.pdf',
    );
  });

  testWidgets('شاشة السندات: تفتح النموذج وترفض الحفظ بلا دافع ومبلغ', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final h = await _open();
      DbHelper.setInstanceForTesting(h);
    });
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => SettingsProvider(),
        child: const MaterialApp(home: ReceiptVouchersScreen()),
      ),
    );
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();
    expect(find.byKey(const Key('voucher_new')), findsOneWidget);
    await tester.tap(find.byKey(const Key('voucher_new')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('voucher_save')));
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();
    expect(find.text('اسم الدافع مطلوب'), findsOneWidget);
    DbHelper.clearInstanceForTesting();
  });

  group('ربط السند بدفعة الفاتورة (اختياري)', () {
    Future<int> mkInvoice(DbHelper h) => h.saveInvoice(
      InvoiceDoc(
        docNumber: 'INV-900',
        docType: DocType.invoice,
        dateIso: '2026-12-01',
        clientName: 'مؤسسة النور',
        currency: 'ر.س',
        items: [
          InvoiceItem(
            id: 'i',
            code: 'A',
            type: 'صنف',
            quantity: 1,
            unitPrice: 500,
          ),
        ],
      ),
    );

    test('مفعّل: يسجل دفعة ويخفض المتبقي بلا قيد مزدوج', () async {
      final h = await _open();
      final id = await mkInvoice(h);
      await h.saveReceiptVoucher(
        _v('RV-0001', amount: 200, invoiceRef: 'INV-900'),
        applyToInvoice: true,
      );
      final doc = await h.getInvoice(id);
      expect(doc!.paidAmount, 200);
      expect(doc.remaining, 300);
      expect(doc.payments.single.note, 'سند قبض RV-0001');
      final pj = await h.getJournal(sourceType: 'payment', sourceId: id);
      // معرّف السند والفاتورة متطابقان هنا (1)، فالتكرار كان سيظهر 400.
      expect(pj.fold<double>(0, (s, e) => s + e.debit), 200);
    });

    test('غير مفعّل: السند مستقل والفاتورة لا تتغير', () async {
      final h = await _open();
      final id = await mkInvoice(h);
      final v = await h.saveReceiptVoucher(
        _v('RV-0001', amount: 200, invoiceRef: 'INV-900'),
      );
      expect((await h.getInvoice(id))!.paidAmount, 0);
      expect(
        await h.getJournal(sourceType: 'receipt_voucher', sourceId: v.id),
        isNotEmpty,
      );
    });

    test(
      'رفض: فاتورة غير موجودة أو مبلغ يتجاوز المتبقي، ولا يبقى سند',
      () async {
        final h = await _open();
        final id = await mkInvoice(h);
        await expectLater(
          h.saveReceiptVoucher(
            _v('RV-0001', invoiceRef: 'NOPE'),
            applyToInvoice: true,
          ),
          throwsArgumentError,
        );
        await expectLater(
          h.saveReceiptVoucher(
            _v('RV-0001', amount: 900, invoiceRef: 'INV-900'),
            applyToInvoice: true,
          ),
          throwsArgumentError,
        );
        expect(await h.getReceiptVouchers(), isEmpty);
        expect((await h.getInvoice(id))!.paidAmount, 0);
      },
    );
  });
}
