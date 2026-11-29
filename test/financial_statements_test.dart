import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/accounting/financial_statements.dart';
import 'package:fatoora/models/journal.dart';

JournalEntry _e({
  required String account,
  double debit = 0,
  double credit = 0,
  String currency = 'SAR',
  String date = '2026-11-20T10:00:00.000',
}) =>
    JournalEntry(
      dateIso: date,
      account: account,
      debit: debit,
      credit: credit,
      currency: currency,
    );

void main() {
  group('قائمة الدخل', () {
    test('مبيعات 1000 ومصروفات 300 → صافي الربح 700 (الضريبة ليست إيراداً)', () {
      // بيع كامل بالضريبة: ذمم مدينة 1150 — مبيعات 1000 وضريبة 150.
      final st = buildIncomeStatement([
        _e(account: 'receivable', debit: 1150),
        _e(account: 'sales', credit: 1000),
        _e(account: 'vat_payable', credit: 150),
        // مصروف: مصروفات مدينة 300 — صندوق دائن 300.
        _e(account: 'expenses', debit: 300),
        _e(account: 'cash', credit: 300),
      ], currency: 'SAR');
      // الإيراد 1000 (الضريبة التزام لا إيراد) والمصروف 300 → صافي 700.
      expect(st.totalRevenue, closeTo(1000, 0.001));
      expect(st.totalExpenses, closeTo(300, 0.001));
      expect(st.netProfit, closeTo(700, 0.001));
      // الضريبة ليست إيراداً ولا مصروفاً — لا تظهر في القائمة.
      expect(
        st.revenueLines.any((l) => l.account == 'vat_payable'),
        isFalse,
      );
    });

    test('عوائد المبيعات تنقص الإيرادات (حساب مقابل يطرح)', () {
      final st = buildIncomeStatement([
        _e(account: 'sales', credit: 1000),
        _e(account: 'sales_returns', debit: 200),
        _e(account: 'receivable', debit: 1200),
      ], currency: 'SAR');
      // الصافي: 1000 − 200 عوائد = 800.
      expect(st.totalRevenue, closeTo(800, 0.001));
      // العوائد تظهر كسطر مقابل ضمن الإيرادات (يطرح عند المجاميع).
      final returns = st.revenueLines.firstWhere(
        (l) => l.account == 'sales_returns',
      );
      expect(returns.isContra, isTrue);
      expect(returns.amount, closeTo(200, 0.001));
    });

    test('العملات لا تخلط: قائمة الريال لا ترى الدولار', () {
      final st = buildIncomeStatement([
        _e(account: 'sales', credit: 1000, currency: 'SAR'),
        _e(account: 'expenses', debit: 100, currency: 'USD'),
        _e(account: 'cash', credit: 100, currency: 'USD'),
      ], currency: 'SAR');
      expect(st.totalRevenue, closeTo(1000, 0.001));
      expect(st.totalExpenses, 0);
      expect(st.entriesCount, 1);
    });

    test('فلترة الفترة تعمل بالنص ISO', () {
      final st = buildIncomeStatement(
        [
          _e(account: 'sales', credit: 500, date: '2026-11-01T10:00:00.000'),
          _e(account: 'sales', credit: 300, date: '2026-11-25T10:00:00.000'),
          _e(account: 'sales', credit: 200, date: '2026-12-05T10:00:00.000'),
        ],
        currency: 'SAR',
        fromIso: '2026-11-01T00:00:00.000',
        toIso: '2026-11-30T23:59:59.999',
      );
      expect(st.totalRevenue, closeTo(800, 0.001));
    });

    test('حساب غير مصنف يظهر في قسم مستقل بلا تخمين', () {
      final st = buildIncomeStatement([
        _e(account: 'sales', credit: 500),
        _e(account: 'mystery_account', debit: 50),
      ], currency: 'SAR');
      expect(st.hasUnclassified, isTrue);
      expect(st.unclassified.first.account, 'mystery_account');
      // غير المصنف لا يدخل المصروفات ولا الإيرادات.
      expect(st.totalExpenses, 0);
    });
  });

  group('الميزانية العمومية', () {
    test('دورة كاملة متوازنة: بيع + تحصيل + شراء + مصروف', () {
      final entries = [
        // بيع 1150 (مبيعات 1000 + ضريبة 150) على الذمم.
        _e(account: 'receivable', debit: 1150),
        _e(account: 'sales', credit: 1000),
        _e(account: 'vat_payable', credit: 150),
        // تحصيل 1150.
        _e(account: 'cash', debit: 1150),
        _e(account: 'receivable', credit: 1150),
        // شراء مخزون 300 نقداً.
        _e(account: 'inventory', debit: 300),
        _e(account: 'cash', credit: 300),
        // مصروف 100 نقداً.
        _e(account: 'expenses', debit: 100),
        _e(account: 'cash', credit: 100),
      ];
      final bs = buildBalanceSheet(entries, currency: 'SAR');
      // الأصول: ذمم 1150-1150=0، صندوق 1150-300-100=750، مخزون 300 → 1050.
      expect(bs.totalAssets, closeTo(1050, 0.001));
      // الالتزامات: ضريبة 150.
      expect(bs.totalLiabilities, closeTo(150, 0.001));
      // حقوق الملكية الحسابية: صفر — لكن ناتج الفترة 1000-100=900.
      expect(bs.totalEquityAccounts, 0);
      expect(bs.netIncomeToDate, closeTo(900, 0.001));
      expect(bs.totalEquity, closeTo(900, 0.001));
      // الميزانية متوازنة: 1050 = 150 + 900.
      expect(bs.isBalanced, isTrue);
      expect(bs.balanceDifference.abs(), closeTo(0, 0.001));
    });

    test('فحص التوازن يكشف القيود الناقصة بصراحة (لا تسوية صمتاً)', () {
      // حركة مكتوبة ناقصة: صندوق مدينة 500 بلا طرف مقابل كامل.
      final bs = buildBalanceSheet([
        _e(account: 'cash', debit: 500),
        _e(account: 'sales', credit: 300),
      ], currency: 'SAR');
      expect(bs.isBalanced, isFalse);
      // الفرق = 500 - (0 + 300) = 200 يُعرض ولا يُخفى.
      expect(bs.balanceDifference, closeTo(200, 0.001));
    });

    test('الميزانية حتى تاريخ تحسب ناتج الفترة المتراكم فقط', () {
      final entries = [
        _e(account: 'sales', credit: 400, date: '2026-10-10T10:00:00.000'),
        _e(account: 'receivable', debit: 400, date: '2026-10-10T10:00:00.000'),
        _e(account: 'expenses', debit: 100, date: '2026-11-05T10:00:00.000'),
        _e(account: 'cash', credit: 100, date: '2026-11-05T10:00:00.000'),
        // حركة بعد التاريخ لا تدخل.
        _e(account: 'sales', credit: 999, date: '2026-12-01T10:00:00.000'),
        _e(account: 'receivable', debit: 999, date: '2026-12-01T10:00:00.000'),
      ];
      final bs = buildBalanceSheet(
        entries,
        currency: 'SAR',
        toIso: '2026-11-30T23:59:59.999',
      );
      expect(bs.netIncomeToDate, closeTo(300, 0.001));
      expect(bs.hasActivityToDate, isTrue);
      // الذمم حتى نوفمبر: 400 مدينة.
      expect(
        bs.assetLines.firstWhere((l) => l.account == 'receivable').amount,
        closeTo(400, 0.001),
      );
    });

    test('لا حركات → الميزانية فارغة وليست متوازنة صفر بزور', () {
      final bs = buildBalanceSheet(const [], currency: 'SAR');
      expect(bs.isEmpty, isTrue);
      expect(bs.hasActivityToDate, isFalse);
    });
  });

  group('استخراج العملات', () {
    test('ترتيب مستقر بلا تكرار', () {
      final currencies = currenciesIn([
        _e(account: 'cash', debit: 1, currency: 'SAR'),
        _e(account: 'cash', debit: 2, currency: 'USD'),
        _e(account: 'cash', debit: 3, currency: 'SAR'),
        _e(account: 'cash', debit: 4, currency: ''),
      ]);
      expect(currencies, ['SAR', 'USD', '']);
    });
  });
}
