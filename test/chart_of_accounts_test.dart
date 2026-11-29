import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/accounting/chart_of_accounts.dart';

void main() {
  group('الدليل الافتراضي: الحسابات القديمة الثمانية محفوظة تماماً', () {
    test('كل مفاتيح LedgerAccount القديمة موجودة بالأنواع الصحيحة', () {
      expect(ChartOfAccountsCatalog.isKnown('cash'), isTrue);
      expect(ChartOfAccountsCatalog.isKnown('bank'), isTrue);
      expect(ChartOfAccountsCatalog.isKnown('receivable'), isTrue);
      expect(ChartOfAccountsCatalog.isKnown('payable'), isTrue);
      expect(ChartOfAccountsCatalog.isKnown('sales'), isTrue);
      expect(ChartOfAccountsCatalog.isKnown('purchases'), isTrue);
      expect(ChartOfAccountsCatalog.isKnown('inventory'), isTrue);
      expect(ChartOfAccountsCatalog.isKnown('expenses'), isTrue);

      // الأنواع المحاسبية الصحيحة للثمانية القديمة.
      expect(
        ChartOfAccountsCatalog.typeOf('cash'),
        AccountType.asset,
      );
      expect(
        ChartOfAccountsCatalog.typeOf('receivable'),
        AccountType.asset,
      );
      expect(
        ChartOfAccountsCatalog.typeOf('payable'),
        AccountType.liability,
      );
      expect(
        ChartOfAccountsCatalog.typeOf('sales'),
        AccountType.revenue,
      );
      expect(
        ChartOfAccountsCatalog.typeOf('purchases'),
        AccountType.expense,
      );
      expect(
        ChartOfAccountsCatalog.typeOf('expenses'),
        AccountType.expense,
      );
    });

    test('الوجهة الطبيعية: الأصول والمصروفات مدينة، والباقي دائنة', () {
      expect(
        ChartOfAccountsCatalog.normalSideOf('cash'),
        AccountNormalSide.debit,
      );
      expect(
        ChartOfAccountsCatalog.normalSideOf('expenses'),
        AccountNormalSide.debit,
      );
      expect(
        ChartOfAccountsCatalog.normalSideOf('sales'),
        AccountNormalSide.credit,
      );
      expect(
        ChartOfAccountsCatalog.normalSideOf('payable'),
        AccountNormalSide.credit,
      );
      // الحسابات المقابلة: عوائد المبيعات مدينة رغم كونها إيراداً.
      expect(
        ChartOfAccountsCatalog.normalSideOf('sales_returns'),
        AccountNormalSide.debit,
      );
      expect(
        ChartOfAccountsCatalog.typeOf('sales_returns'),
        AccountType.revenue,
      );
      // مجمع الإهلاك أصل دائن رغم كونه أصولاً.
      expect(
        ChartOfAccountsCatalog.normalSideOf('accum_depreciation'),
        AccountNormalSide.credit,
      );
    });

    test('الحسابات الجديدة المهمة موجودة: الضريبة ورأس المال والاحتجاز', () {
      expect(ChartOfAccountsCatalog.isKnown('vat_payable'), isTrue);
      expect(ChartOfAccountsCatalog.isKnown('vat_receivable'), isTrue);
      expect(ChartOfAccountsCatalog.isKnown('capital'), isTrue);
      expect(ChartOfAccountsCatalog.isKnown('retained_earnings'), isTrue);
      expect(ChartOfAccountsCatalog.isKnown('owner_draws'), isTrue);
      expect(ChartOfAccountsCatalog.isKnown('cogs'), isTrue);
      expect(ChartOfAccountsCatalog.isKnown('salaries'), isTrue);
    });

    test('الترقيم الهرمي فريد ومنضبط', () {
      final codes = ChartOfAccountsCatalog.defaults.map((a) => a.code);
      expect(codes.toSet().length, codes.length);
      for (final a in ChartOfAccountsCatalog.defaults) {
        expect(
          RegExp(r'^\d+(\.\d+){0,3}$').hasMatch(a.code),
          isTrue,
          reason: 'رقم غير صالح: ${a.code}',
        );
      }
    });

    test('أسماء العرض عربية غير فارغة وغير مكررة بالمفتاح', () {
      final keys = ChartOfAccountsCatalog.defaults.map((a) => a.key);
      expect(keys.toSet().length, keys.length);
      for (final a in ChartOfAccountsCatalog.defaults) {
        expect(a.nameAr.trim(), isNotEmpty, reason: 'اسم فارغ: ${a.key}');
      }
    });
  });

  group('تصنيف الحسابات والرصيد الطبيعي', () {
    test('حساب غير معروف يعود null — لا تخمين أبداً', () {
      expect(ChartOfAccountsCatalog.byKey('unknown_xyz'), isNull);
      expect(ChartOfAccountsCatalog.typeOf('unknown_xyz'), isNull);
      // labelOf يعرض المفتاح نفسه بدل اختراع اسماً.
      expect(ChartOfAccountsCatalog.labelOf('unknown_xyz'), 'unknown_xyz');
    });

    test('الرصيد الطبيعي يحول الصافي باتجاه طبيعة الحساب', () {
      // حساب مدين: مدين 500 دائن 200 → طبيعي موجب 300.
      expect(
        naturalBalance(
          account: 'cash',
          debitTotal: 500,
          creditTotal: 200,
          side: AccountNormalSide.debit,
        ),
        300,
      );
      // حساب دائن: مدين 100 دائن 700 → طبيعي موجب 600.
      expect(
        naturalBalance(
          account: 'sales',
          debitTotal: 100,
          creditTotal: 700,
          side: AccountNormalSide.credit,
        ),
        600,
      );
    });

    test('خيارات الاختيار تشمل الأوراق النشطة فقط وتصفي بالنوع', () {
      final expenses = selectableAccountOptions(type: AccountType.expense);
      expect(expenses.containsKey('expenses'), isTrue);
      expect(expenses.containsKey('salaries'), isTrue);
      expect(expenses.containsKey('sales'), isFalse);
      // الجذور (بلا أب) لا تظهر في الاختيار.
      expect(expenses.containsKey('expense_root'), isFalse);
    });
  });

  group('التحقق من الحسابات المخصصة', () {
    test('حساب صالح يمرر بلا أخطاء', () {
      final errors = ChartOfAccountsCatalog.validateCustom(
        code: '5.3.8',
        name: 'مصروف صيانة',
        type: AccountType.expense,
        parentKey: 'expenses',
      );
      expect(errors, isEmpty);
    });

    test('رقم غير هرمي أو اسم فارغ أو نوع مخالف للأب ترفض بصراحة', () {
      expect(
        ChartOfAccountsCatalog.validateCustom(
          code: 'abc!',
          name: 'اسم',
          type: AccountType.expense,
        ),
        isNotEmpty,
      );
      expect(
        ChartOfAccountsCatalog.validateCustom(
          code: '9.9',
          name: '',
          type: AccountType.revenue,
        ),
        isNotEmpty,
      );
      expect(
        ChartOfAccountsCatalog.validateCustom(
          code: '9.9',
          name: 'حساب',
          type: AccountType.asset,
          parentKey: 'expenses', // أب مصروف — النوع أصول: مخالفة.
        ),
        isNotEmpty,
      );
      expect(
        ChartOfAccountsCatalog.validateCustom(
          code: '9.9',
          name: 'حساب',
          type: AccountType.asset,
          parentKey: 'no_such_parent',
        ),
        isNotEmpty,
      );
    });
  });
}
