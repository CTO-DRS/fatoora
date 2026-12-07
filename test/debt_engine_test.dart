import 'package:fatoora/debts/debt_engine.dart';
import 'package:fatoora/inventory/inventory_models.dart';
import 'package:fatoora/models/debt.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/models/payment_voucher.dart';
import 'package:fatoora/models/receipt_voucher.dart';
import 'package:flutter_test/flutter_test.dart';

InvoiceDoc _inv(
  int id,
  String client,
  double price,
  double paid,
  String date, {
  String? due,
  String cur = 'ر.س',
}) => InvoiceDoc(
  id: id,
  docNumber: 'FTR-000$id',
  dateIso: date,
  clientName: client,
  currency: cur,
  dueDateIso: due,
  paidAmount: paid,
  items: [InvoiceItem(id: 'i$id', type: 'سلعة', quantity: 1, unitPrice: price)],
);

void main() {
  final now = DateTime(2026, 12, 7);

  test('فواتير غير مسددة تصبح بنوداً بتاريخ استحقاق وتأخر صحيح', () {
    final items = DebtEngine.fromInvoices([
      _inv(1, 'علي', 1000, 400, '2026-10-01', due: '2026-11-01'),
      _inv(2, 'علي', 500, 500, '2026-12-01'),
      _inv(3, 'سارة', 300, 0, '2026-12-05', due: '2026-12-20'),
    ]);
    expect(items.length, 2);
    final a = items.first;
    expect(a.remaining, 600);
    expect(a.overdueDays(now), 36);
    expect(a.bucket(now), DebtBucket.d31to60);
    expect(items.last.isOverdue(now), false);
    expect(items.last.daysUntilDue(now), 13);
  });

  test(
    'أطراف: تجميع بالاسم والعملة وخصم سندات على الحساب فقط غير المربوطة',
    () {
      final items = [
        ...DebtEngine.fromInvoices([
          _inv(1, 'علي', 1000, 0, '2026-10-01', due: '2026-11-01'),
          _inv(2, 'علي', 200, 0, '2026-11-01', due: '2026-12-01'),
        ]),
      ];
      final r1 = ReceiptVoucher(
        number: 'RV-1',
        dateIso: '2026-12-01',
        payerName: 'علي',
        amount: 300,
        currency: 'ر.س',
      );
      final r2 = ReceiptVoucher(
        number: 'RV-2',
        dateIso: '2026-12-01',
        payerName: 'علي',
        amount: 999,
        currency: 'ر.س',
        invoiceId: 1,
      );
      final parties = DebtEngine.parties(items, receipts: [r1, r2]);
      expect(parties.length, 1);
      expect(parties.first.gross, 1200);
      expect(parties.first.balance, 900); // r2 مطبّق أصلاً فلا يُخصم مرتين.
      expect(parties.first.overdueAmount(now), 900);
    },
  );

  test('موردون: مشتريات ناقص سندات الصرف على الحساب', () {
    final p = PurchaseDoc(
      id: 1,
      supplierName: 'مورد',
      dateIso: '2026-11-01',
      docNumber: 'PUR-0001',
      currency: 'ر.س',
      paidAmount: 100,
      lines: [PurchaseLine(itemName: 'x', quantity: 10, unitCost: 50)],
    );
    final v = PaymentVoucher(
      number: 'PV-1',
      dateIso: '2026-12-01',
      payeeName: 'مورد',
      amount: 150,
      currency: 'ر.س',
      account: 'payable',
    );
    final v2 = PaymentVoucher(
      number: 'PV-2',
      dateIso: '2026-12-01',
      payeeName: 'مورد',
      amount: 70,
      currency: 'ر.س',
      account: 'expenses',
    );
    final parties = DebtEngine.parties(
      DebtEngine.fromPurchases([p]),
      payments: [v, v2],
    );
    expect(parties.first.side, DebtSide.payable);
    expect(parties.first.balance, 250); // 500-100-150
  });

  test('ديون يدوية: دفعات جزئية وتسوية كاملة تخرج من القائمة', () {
    final d = Debt(
      id: 1,
      direction: DebtDirection.iOwe,
      party: 'أخي',
      amount: 1000,
      dateIso: '2026-12-01',
      dueIso: '2026-12-05',
      currency: 'ر.س',
    );
    d.payments.add(
      const DebtPayment(debtId: 1, amount: 400, dateIso: '2026-12-03'),
    );
    var it = DebtEngine.fromManual([d]);
    expect(it.single.remaining, 600);
    expect(it.single.isOverdue(now), true);
    d.payments.add(
      const DebtPayment(debtId: 1, amount: 600, dateIso: '2026-12-04'),
    );
    it = DebtEngine.fromManual([d]);
    expect(it, isEmpty);
  });

  test('ملخص وأعمار وعملات منفصلة', () {
    final items = [
      ...DebtEngine.fromInvoices([
        _inv(1, 'أ', 100, 0, '2026-09-01', due: '2026-09-10'),
        _inv(2, 'ب', 200, 0, '2026-12-01', due: '2026-12-10'),
        _inv(3, 'ج', 50, 0, '2026-12-01', due: '2026-12-10', cur: 'USD'),
      ]),
      ...DebtEngine.fromManual([
        Debt(
          id: 9,
          direction: DebtDirection.iOwe,
          party: 'د',
          amount: 70,
          dateIso: '2026-12-01',
          currency: 'ر.س',
        ),
      ]),
    ];
    final parties = DebtEngine.parties(items);
    final s = DebtEngine.summarize(parties, now: now);
    final sar = s.byCurrency['ر.س']!;
    expect(sar.receivable, 300);
    expect(sar.payable, 70);
    expect(sar.net, 230);
    expect(sar.receivableOverdue, 100);
    expect(sar.dueSoonReceivable, 200);
    expect(s.byCurrency['USD']!.receivable, 50);
    final ag = DebtEngine.aging(parties, DebtSide.receivable, 'ر.س', now: now);
    expect(ag[DebtBucket.d61to90], 100); // متأخر 88 يوماً
    expect(ag[DebtBucket.notDue], 200);
  });

  test('نص التذكير يذكر الرصيد والمتأخر والبنود، وCSV يحيّد الصيغ', () {
    final parties = DebtEngine.parties(
      DebtEngine.fromInvoices([
        _inv(1, '=cmd', 100, 0, '2026-10-01', due: '2026-11-01'),
      ]),
    );
    final t = DebtEngine.reminderText(
      parties.first,
      senderName: 'متجري',
      now: now,
    );
    expect(t, contains('100.00'));
    expect(t, contains('متأخر'));
    expect(t, contains('FTR-0001'));
    expect(DebtEngine.toCsv(parties, now: now), contains("'=cmd"));
  });

  test('التحقق من الدين اليدوي', () {
    expect(
      Debt(
        direction: DebtDirection.owedToMe,
        party: ' ',
        amount: 5,
        dateIso: '2026-12-01',
      ).validate(),
      isNotEmpty,
    );
    expect(
      Debt(
        direction: DebtDirection.owedToMe,
        party: 'x',
        amount: 0,
        dateIso: '2026-12-01',
      ).validate(),
      isNotEmpty,
    );
    expect(
      Debt(
        direction: DebtDirection.owedToMe,
        party: 'x',
        amount: 5,
        dateIso: '2026-12-01',
        dueIso: 'bad',
      ).validate(),
      isNotEmpty,
    );
    expect(
      Debt(
        direction: DebtDirection.owedToMe,
        party: 'x',
        amount: 5,
        dateIso: '2026-12-01',
      ).validate(),
      isEmpty,
    );
  });
}
