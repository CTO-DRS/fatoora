import 'package:fatoora/branding.dart';
import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/models/payment.dart';
import 'package:fatoora/models/payment_voucher.dart';
import 'package:fatoora/models/receipt_voucher.dart';
import 'package:fatoora/screens/vouchers_report_screen.dart';
import 'package:fatoora/services/settings_provider.dart';
import 'package:fatoora/services/voucher_report.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

ReceiptVoucher _r(
  String n,
  String d,
  double a, {
  String who = 'أ',
  PaymentMethod m = PaymentMethod.cash,
  String cur = 'ر.س',
}) => ReceiptVoucher(
  number: n,
  dateIso: d,
  payerName: who,
  amount: a,
  method: m,
  currency: cur,
);
PaymentVoucher _p(
  String n,
  String d,
  double a, {
  String who = 'م',
  PaymentMethod m = PaymentMethod.cash,
}) =>
    PaymentVoucher(number: n, dateIso: d, payeeName: who, amount: a, method: m);

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
    await t.pump();
  }
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('الإجماليات والفترة والتجميع', () {
    final rep = VoucherReport.build(
      receipts: [
        _r('RV-1', '2026-11-30', 999),
        _r('RV-2', '2026-12-01', 100, who: 'نور'),
        _r(
          'RV-3',
          '2026-12-05',
          300,
          who: 'نور',
          m: PaymentMethod.bankTransfer,
        ),
        _r('RV-4', '2026-12-06', 50, cur: 'USD'),
      ],
      payments: [
        _p('PV-1', '2026-12-02', 120, who: 'كهرباء'),
        _p('PV-2', '2027-01-01', 5),
      ],
      currency: 'ر.س',
      from: DateTime(2026, 12, 1),
      to: DateTime(2026, 12, 31),
    );
    expect(rep.receiptsTotal, 400);
    expect(rep.receiptCount, 2);
    expect(rep.paymentsTotal, 120);
    expect(rep.net, 280);
    expect(rep.otherCurrency, 1);
    expect(rep.receiptsByMethod[PaymentMethod.bankTransfer], 300);
    expect(VoucherReport.top(rep.byPayer).first.key, 'نور');
    expect(rep.byPayee['كهرباء'], 120);
    expect(rep.months.single.month, '2026-12');
    expect(rep.months.single.net, 280);
  });

  test('بلا حدود تشمل الكل، وفارغ لا ينهار', () {
    final all = VoucherReport.build(
      receipts: [_r('RV-1', '2026-11-30', 10), _r('RV-2', '2026-12-01', 5)],
      payments: const [],
      currency: 'ر.س',
    );
    expect(all.receiptsTotal, 15);
    expect(all.months.map((m) => m.month), ['2026-11', '2026-12']);
    final empty = VoucherReport.build(
      receipts: const [],
      payments: const [],
      currency: 'ر.س',
    );
    expect(empty.net, 0);
    expect(empty.toCsv(), contains('تقرير السندات'));
  });

  test('CSV التقرير يحمل التوقيع الثابت وأقسامه', () {
    final csv = VoucherReport.build(
      receipts: [_r('RV-1', '2026-12-01', 100, who: 'نور, وشركاه')],
      payments: [_p('PV-1', '2026-12-02', 40)],
      currency: 'ر.س',
    ).toCsv();
    expect(csv, contains('"نور, وشركاه",100.00'));
    expect(csv, contains('الصافي,,60.00'));
    expect(csv, contains(kInvoiceSignatureLine1));
    expect(csv, contains(kInvoiceSignatureLine2));
  });

  testWidgets('الشاشة: تعرض إجماليات الفترة وتبدّل الفترة', (tester) async {
    await tester.runAsync(() async {
      final h = await DbHelper.openForTesting();
      DbHelper.setInstanceForTesting(h);
      final today = DateTime.now().toIso8601String().substring(0, 10);
      await h.saveReceiptVoucher(_r('RV-0001', today, 200));
      await h.savePaymentVoucher(_p('PV-0001', today, 50));
      await h.saveReceiptVoucher(_r('RV-0002', '2020-01-15', 1000));
    });
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => SettingsProvider(),
        child: const MaterialApp(home: VouchersReportScreen()),
      ),
    );
    await _settle(tester);
    expect(find.byKey(const Key('vreport_receipts')), findsOneWidget);
    expect(
      (tester.widget(find.byKey(const Key('vreport_receipts'))) as Text).data,
      contains('200'),
    );
    expect(
      (tester.widget(find.byKey(const Key('vreport_net'))) as Text).data,
      contains('150'),
    );
    await tester.tap(find.byKey(const Key('vreport_all')));
    await _settle(tester);
    expect(
      (tester.widget(find.byKey(const Key('vreport_receipts'))) as Text).data,
      contains('1,200'),
    );
  });
}
