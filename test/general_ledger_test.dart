import 'package:fatoora/accounting/chart_of_accounts.dart';
import 'package:fatoora/accounting/general_ledger.dart';
import 'package:fatoora/models/journal.dart';
import 'package:flutter_test/flutter_test.dart';

JournalEntry _e(
  int id,
  String d,
  String acc, {
  double dr = 0,
  double cr = 0,
  String cur = 'SAR',
}) => JournalEntry(
  id: id,
  dateIso: d,
  account: acc,
  debit: dr,
  credit: cr,
  currency: cur,
  description: 'حركة $id',
);

void main() {
  final all = [
    _e(1, '2026-11-20', 'cash', dr: 1000),
    _e(2, '2026-12-02', 'cash', dr: 500),
    _e(3, '2026-12-05', 'cash', cr: 200),
    _e(4, '2026-12-09', 'cash', cr: 50),
    _e(5, '2026-12-03', 'bank', dr: 999),
    _e(6, '2026-12-03', 'cash', dr: 70, cur: 'USD'),
  ];

  test('افتتاحي + حركة الفترة = الإقفال، والرصيد الجاري صحيح', () {
    final l = AccountLedger.build(
      all,
      account: 'cash',
      normalSide: AccountNormalSide.debit,
      currency: 'SAR',
      fromIso: '2026-12-01',
      toIso: '2026-12-31',
    );
    expect(l.opening, 1000);
    expect(l.rows.map((r) => r.balance), [1500, 1300, 1250]);
    expect(l.totalDebit, 500);
    expect(l.totalCredit, 250);
    expect(l.closing, 1250);
    expect(l.opening + l.periodMovement, l.closing);
    expect(l.sideOf(l.closing), 'مدين');
  });

  test('نهاية الفترة تستبعد ما بعدها، والعملات منفصلة', () {
    final l = AccountLedger.build(
      all,
      account: 'cash',
      normalSide: AccountNormalSide.debit,
      currency: 'SAR',
      fromIso: '2026-12-01',
      toIso: '2026-12-06',
    );
    expect(l.rows.length, 2);
    expect(l.closing, 1300);
    final usd = AccountLedger.build(
      all,
      account: 'cash',
      normalSide: AccountNormalSide.debit,
      currency: 'USD',
    );
    expect(usd.closing, 70);
    expect(AccountLedger.currenciesOf(all, 'cash').first, 'SAR');
  });

  test('حساب دائن بطبيعته: الدائن يزيد الرصيد، والعكس يظهر بجهة معاكسة', () {
    final l = AccountLedger.build(
      [
        _e(1, '2026-12-01', 'payable', cr: 300),
        _e(2, '2026-12-02', 'payable', dr: 500),
      ],
      account: 'payable',
      normalSide: AccountNormalSide.credit,
      currency: 'SAR',
    );
    expect(l.rows.first.balance, 300);
    expect(l.closing, -200);
    expect(l.sideOf(l.closing), 'مدين');
  });

  test('CSV يحمل الإجمالي والتوقيع ويحيّد الصيغ', () {
    final l = AccountLedger.build(
      [
        JournalEntry(
          id: 1,
          dateIso: '2026-12-01',
          account: 'cash',
          debit: 10,
          currency: 'SAR',
          description: '=HYPERLINK("x")',
        ),
      ],
      account: 'cash',
      normalSide: AccountNormalSide.debit,
      currency: 'SAR',
    );
    final csv = l.toCsv('الصندوق');
    expect(csv, contains("'=HYPERLINK"));
    expect(csv, contains('Edited & Created with Fatoorah App'));
    expect(csv, contains('الإجمالي'));
  });
}
