import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/accounting/trial_balance.dart';
import 'package:fatoora/models/journal.dart';

JournalEntry _e({
  required String account,
  double debit = 0,
  double credit = 0,
  String currency = 'SAR',
  String date = '2026-11-20T10:00:00.000',
  String source = JournalSource.manual,
}) =>
    JournalEntry(
      dateIso: date,
      account: account,
      debit: debit,
      credit: credit,
      currency: currency,
      sourceType: source,
    );

void main() {
  group('بناء ميزان المراجعة', () {
    test('بيع متوازن: ذمم مدين مقابل مبيعات دائن', () {
      final report = buildTrialBalance([
        _e(account: LedgerAccount.receivable, debit: 1150),
        _e(account: LedgerAccount.sales, credit: 1150),
      ]);
      expect(report.rows.length, 2);
      final t = report.totalsFor('SAR');
      expect(t.debitTotal, closeTo(1150, 0.001));
      expect(t.creditTotal, closeTo(1150, 0.001));
      expect(t.isBalanced, isTrue);
      expect(report.isFullyBalanced, isTrue);
      expect(report.unbalancedCurrencies, isEmpty);
    });

    test('الصافي لكل صف: مدين موجب ودائن سالب', () {
      final report = buildTrialBalance([
        _e(account: LedgerAccount.cash, debit: 500),
        _e(account: LedgerAccount.cash, debit: 300),
        _e(account: LedgerAccount.cash, credit: 100),
      ]);
      final row = report.rows.single;
      expect(row.debitTotal, 800);
      expect(row.creditTotal, 100);
      expect(row.net, 700);
      expect(row.balanceSideLabel, 'مدين');
      expect(row.netAbs, 700);
    });

    test('العملات لا تُخلط: صفوف منفصلة وتوازن مستقل', () {
      final report = buildTrialBalance([
        // SAR متوازنة.
        _e(account: LedgerAccount.receivable, debit: 100, currency: 'SAR'),
        _e(account: LedgerAccount.sales, credit: 100, currency: 'SAR'),
        // USD متوازنة بقيمة مختلفة.
        _e(account: LedgerAccount.receivable, debit: 50, currency: 'USD'),
        _e(account: LedgerAccount.sales, credit: 50, currency: 'USD'),
      ]);
      expect(report.currencies, containsAll(['SAR', 'USD']));
      expect(report.rowsFor('SAR').length, 2);
      expect(report.rowsFor('USD').length, 2);
      // المجموع لكل عملة مستقل — لا جمع عبر العملات.
      expect(report.totalsFor('SAR').debitTotal, 100);
      expect(report.totalsFor('USD').debitTotal, 50);
      expect(report.isFullyBalanced, isTrue);
    });

    test('عملة غير متوازنة تُرصد في التحذير ولا تُسوّى صمتاً', () {
      final report = buildTrialBalance([
        _e(account: LedgerAccount.expenses, debit: 200),
        // الدائن ناقص 50 — خطأ كتابة مقصود في الاختبار.
        _e(account: LedgerAccount.cash, credit: 150),
      ]);
      final t = report.totalsFor('SAR');
      expect(t.isBalanced, isFalse);
      expect(t.difference, closeTo(50, 0.001));
      expect(report.unbalancedCurrencies, ['SAR']);
      expect(report.isFullyBalanced, isFalse);
    });

    test('عملة بلا عملة (فارغة) تعامل كعملة مستقلة', () {
      final report = buildTrialBalance([
        _e(account: LedgerAccount.inventory, debit: 80, currency: ''),
        _e(account: LedgerAccount.payable, credit: 80, currency: ''),
        _e(account: LedgerAccount.cash, debit: 10, currency: 'SAR'),
        _e(account: LedgerAccount.sales, credit: 10, currency: 'SAR'),
      ]);
      expect(report.currencies, contains(''));
      expect(report.totalsFor('').isBalanced, isTrue);
      expect(report.totalsFor('SAR').isBalanced, isTrue);
    });

    test('دفتر فارغ يعيد ميزاناً فارغاً', () {
      final report = buildTrialBalance(const []);
      expect(report.rows, isEmpty);
      expect(report.currencies, isEmpty);
      expect(report.isFullyBalanced, isTrue); // لا شيء غير متوازن.
    });

    test('قيم صفرية لا تنشئ صفوفاً', () {
      final report = buildTrialBalance([
        _e(account: LedgerAccount.cash), // لا مدين ولا دائن.
      ]);
      expect(report.rows, isEmpty);
    });
  });

  group('فلترة الفترة', () {
    test('من/إلى تحصران الحركات نصياً على صيغة ISO', () {
      final entries = [
        _e(account: 'a', debit: 1, date: '2026-01-05T00:00:00.000'),
        _e(account: 'b', debit: 2, date: '2026-02-05T00:00:00.000'),
        _e(account: 'c', debit: 3, date: '2026-03-05T00:00:00.000'),
      ];
      final feb = buildTrialBalance(
        entries,
        fromIso: '2026-02-01T00:00:00.000',
        toIso: '2026-03-01T00:00:00.000',
      );
      expect(feb.rows.length, 1);
      expect(feb.rows.single.account, 'b');
      // حدود مفتوحة من جهة واحدة تعمل أيضاً.
      final since = buildTrialBalance(
        entries,
        fromIso: '2026-02-01T00:00:00.000',
      );
      expect(since.rows.map((r) => r.account), ['b', 'c']);
    });

    test('حدود مساوية للحركة تُدخلها (فلترة شاملة من الطرفين)', () {
      final report = buildTrialBalance(
        [_e(account: 'a', debit: 9, date: '2026-02-05T00:00:00.000')],
        fromIso: '2026-02-05T00:00:00.000',
        toIso: '2026-02-05T00:00:00.000',
      );
      expect(report.rows.length, 1);
    });
  });

  group('الترتيب والتسميات', () {
    test('الصفوف مرتبة بالحساب ثم العملة', () {
      final report = buildTrialBalance([
        _e(account: LedgerAccount.sales, credit: 1, currency: 'USD'),
        _e(account: LedgerAccount.cash, debit: 1, currency: 'USD'),
        _e(account: LedgerAccount.cash, debit: 1, currency: 'SAR'),
      ]);
      expect(
        report.rows.map((r) => '${r.account}/${r.currency}'),
        [
          'cash/SAR',
          'cash/USD',
          'sales/USD',
        ],
      );
    });

    test('الحساب المخصص (نص غير معروف) يظهر كما هو', () {
      final report = buildTrialBalance([
        _e(account: 'حساب تجريبي', debit: 5),
      ]);
      expect(report.rows.single.label, 'حساب تجريبي');
      expect(report.rows.single.entriesCount, 1);
    });

    test('التسميات العربية للحسابات المعروفة', () {
      final report = buildTrialBalance([
        _e(account: LedgerAccount.receivable, debit: 5),
      ]);
      expect(report.rows.single.label, 'ذمم العملاء');
    });
  });

  group('التوازن الحدي', () {
    test('فرق أقل من نصف سنت يعد متوازناً (تسامح الفواصل)', () {
      final report = buildTrialBalance([
        _e(account: 'a', debit: 100.001),
        _e(account: 'b', credit: 100.002),
      ]);
      // الفرق 0.001 ≤ 0.005.
      expect(report.totalsFor('SAR').isBalanced, isTrue);
    });

    test('فرق يتجاوز نصف سنت يعد غير متوازن', () {
      final report = buildTrialBalance([
        _e(account: 'a', debit: 100.02),
        _e(account: 'b', credit: 100.0),
      ]);
      expect(report.totalsFor('SAR').isBalanced, isFalse);
    });
  });
}
