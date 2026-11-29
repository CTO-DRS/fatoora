import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/accounting/double_entry.dart';
import 'package:fatoora/models/journal.dart';

void main() {
  group('بناء القيود المتوازنة: القبول والرفض', () {
    test('قيد متوازن بسيط يُبنى ويحمل مجموعة مستقرة', () {
      final result = buildBalancedEntry(
        dateIso: '2026-11-28T10:00:00.000',
        currency: 'SAR',
        sourceType: JournalSource.manual,
        sourceId: 7,
        description: 'قيد يدوي',
        lines: const [
          JournalLine(account: 'expenses', debit: 250),
          JournalLine(account: 'cash', credit: 250),
        ],
      );
      expect(result.ok, isTrue);
      expect(result.entry!.isBalanced, isTrue);
      // المجموعة المستقرة: source_sourceId.
      expect(result.entry!.entryGroup, 'manual_7');
      // flatten يسقط الأسطر الصفرية ويحمل المجموعة للكل.
      final rows = result.entry!.flatten();
      expect(rows.length, 2);
      for (final r in rows) {
        expect(r.entryGroup, 'manual_7');
        expect(r.currency, 'SAR');
      }
    });

    test('قيد غير متوازن يرفض بصراحة مع ذكر الفرق', () {
      final result = buildBalancedEntry(
        dateIso: '2026-11-28T10:00:00.000',
        currency: 'SAR',
        sourceType: JournalSource.manual,
        lines: const [
          JournalLine(account: 'expenses', debit: 300),
          JournalLine(account: 'cash', credit: 250),
        ],
      );
      expect(result.ok, isFalse);
      expect(result.entry, isNull);
      expect(result.errors, isNotEmpty);
      expect(result.errors.first, contains('غير متوازن'));
    });

    test('قيد فارغ أو بصفر مدين يرفض', () {
      final empty = buildBalancedEntry(
        dateIso: '2026-11-28T10:00:00.000',
        currency: 'SAR',
        sourceType: JournalSource.manual,
        lines: const [],
      );
      expect(empty.ok, isFalse);

      final zeros = buildBalancedEntry(
        dateIso: '2026-11-28T10:00:00.000',
        currency: 'SAR',
        sourceType: JournalSource.manual,
        lines: const [JournalLine(account: 'cash', debit: 0, credit: 0)],
      );
      expect(zeros.ok, isFalse);
    });

    test('سطر يجمع مديناً ودائناً معاً يرفض', () {
      final result = buildBalancedEntry(
        dateIso: '2026-11-28T10:00:00.000',
        currency: 'SAR',
        sourceType: JournalSource.manual,
        lines: const [
          JournalLine(account: 'cash', debit: 100, credit: 100),
          JournalLine(account: 'sales', credit: 100),
        ],
      );
      expect(result.ok, isFalse);
      expect(
        result.errors.any((e) => e.contains('لا يجمع مديناً ودائناً')),
        isTrue,
      );
    });
  });

  group('خطة البيع: الذمم بالإجمالي والمبيعات بالصافي والضريبة', () {
    test('بيع 1000 + ضريبة 15% = 1150 ذمم — مبيعات 1000 وضريبة 150', () {
      final result = PostingPlans.planSale(
        dateIso: '2026-11-28T10:00:00.000',
        currency: 'SAR',
        sourceId: 1,
        netTotal: 1000,
        vatAmount: 150,
        grandTotal: 1150,
      );
      expect(result.ok, isTrue);
      final e = result.entry!;
      expect(e.debitTotal, closeTo(1150, 0.001));
      expect(e.creditTotal, closeTo(1150, 0.001));
      expect(e.entryGroup, 'sale_1');
      final rows = e.flatten();
      // ذمم مدين 1150 + مبيعات دائن 1000 + ضريبة دائنة 150.
      final receivable = rows.firstWhere((r) => r.account == 'receivable');
      expect(receivable.debit, closeTo(1150, 0.001));
      final sales = rows.firstWhere((r) => r.account == 'sales');
      expect(sales.credit, closeTo(1000, 0.001));
      final vat = rows.firstWhere((r) => r.account == 'vat_payable');
      expect(vat.credit, closeTo(150, 0.001));
    });

    test('بيع بلا ضريبة: طرفان فقط', () {
      final result = PostingPlans.planSale(
        dateIso: '2026-11-28T10:00:00.000',
        currency: 'SAR',
        sourceId: 2,
        netTotal: 500,
        vatAmount: 0,
        grandTotal: 500,
      );
      final rows = result.entry!.flatten();
      expect(rows.length, 2);
      expect(result.entry!.isBalanced, isTrue);
    });

    test('تكلفة البضاعة تضيف مدين تكلفة ودائن مخزون متساويين', () {
      final result = PostingPlans.planSale(
        dateIso: '2026-11-28T10:00:00.000',
        currency: 'SAR',
        sourceId: 23,
        netTotal: 100,
        vatAmount: 0,
        grandTotal: 100,
        costOfGoods: 35,
      );
      expect(result.ok, isTrue);
      final rows = result.entry!.flatten();
      expect(rows.firstWhere((row) => row.account == 'cogs').debit, 35);
      expect(rows.firstWhere((row) => row.account == 'inventory').credit, 35);
      expect(result.entry!.debitTotal, closeTo(135, 0.001));
      expect(result.entry!.isBalanced, isTrue);
    });

    test('إجماليات غير متسقة ترفض (الصافي + الضريبة ≠ الإجمالي)', () {
      final result = PostingPlans.planSale(
        dateIso: '2026-11-28T10:00:00.000',
        currency: 'SAR',
        sourceId: 3,
        netTotal: 1000,
        vatAmount: 150,
        grandTotal: 1200, // خطأ مقصود.
      );
      expect(result.ok, isFalse);
      expect(result.errors.first, contains('الإجماليات غير متسقة'));
    });
  });

  group('خطة التحصيل: نقد أو بنك مقابل الذمم', () {
    test('تحصيل نقدي: صندوق مدين — ذمم دائنة بالمبلغ نفسه', () {
      final result = PostingPlans.planPayment(
        dateIso: '2026-11-28T10:00:00.000',
        currency: 'SAR',
        sourceId: 1,
        amount: 400,
        isBank: false,
      );
      expect(result.ok, isTrue);
      final rows = result.entry!.flatten();
      final cash = rows.firstWhere((r) => r.account == 'cash');
      expect(cash.debit, closeTo(400, 0.001));
      final receivable = rows.firstWhere((r) => r.account == 'receivable');
      expect(receivable.credit, closeTo(400, 0.001));
    });

    test('تحصيل بنكي يستخدم حساب البنك', () {
      final result = PostingPlans.planPayment(
        dateIso: '2026-11-28T10:00:00.000',
        currency: 'SAR',
        sourceId: 1,
        amount: 700,
        isBank: true,
      );
      final rows = result.entry!.flatten();
      expect(rows.any((r) => r.account == 'bank' && r.debit > 0), isTrue);
      expect(rows.any((r) => r.account == 'cash'), isFalse);
    });

    test('مبلغ صفر أو سالب يرفض', () {
      expect(
        PostingPlans.planPayment(
          dateIso: '2026-11-28T10:00:00.000',
          currency: 'SAR',
          sourceId: 1,
          amount: 0,
          isBank: false,
        ).ok,
        isFalse,
      );
      expect(
        PostingPlans.planPayment(
          dateIso: '2026-11-28T10:00:00.000',
          currency: 'SAR',
          sourceId: 1,
          amount: -5,
          isBank: false,
        ).ok,
        isFalse,
      );
    });
  });

  group('خطة الشراء: المخزون + ضريبة المدخلات = المدفوع + الذمم', () {
    test('شراء 800 + ضريبة 120 = 920: دُفع 400 ومتبقٍ 520', () {
      final result = PostingPlans.planPurchase(
        dateIso: '2026-11-28T10:00:00.000',
        currency: 'SAR',
        sourceId: 5,
        subtotal: 800,
        vatAmount: 120,
        total: 920,
        paidAmount: 400,
      );
      expect(result.ok, isTrue);
      final e = result.entry!;
      expect(e.debitTotal, closeTo(920, 0.001));
      expect(e.creditTotal, closeTo(920, 0.001));
      final rows = e.flatten();
      expect(
        rows.firstWhere((r) => r.account == 'inventory').debit,
        closeTo(800, 0.001),
      );
      expect(
        rows.firstWhere((r) => r.account == 'vat_receivable').debit,
        closeTo(120, 0.001),
      );
      expect(
        rows.firstWhere((r) => r.account == 'cash').credit,
        closeTo(400, 0.001),
      );
      expect(
        rows.firstWhere((r) => r.account == 'payable').credit,
        closeTo(520, 0.001),
      );
    });

    test('شراء كامل الدفع: لا سطر ذمم', () {
      final result = PostingPlans.planPurchase(
        dateIso: '2026-11-28T10:00:00.000',
        currency: 'SAR',
        sourceId: 6,
        subtotal: 300,
        vatAmount: 0,
        total: 300,
        paidAmount: 300,
      );
      final rows = result.entry!.flatten();
      expect(rows.any((r) => r.account == 'payable'), isFalse);
      expect(result.entry!.isBalanced, isTrue);
    });

    test('مدفوع أكبر من الإجمالي يرفض', () {
      final result = PostingPlans.planPurchase(
        dateIso: '2026-11-28T10:00:00.000',
        currency: 'SAR',
        sourceId: 7,
        subtotal: 300,
        vatAmount: 45,
        total: 345,
        paidAmount: 400,
      );
      expect(result.ok, isFalse);
      expect(result.errors.first, contains('أكبر من الإجمالي'));
    });
  });

  group('خطة المصروف: المصروف مدين والصندوق دائن (إصلاح الاتجاه)', () {
    test('مصروف نقدي 200: مصروفات مدينة — صندوق دائن', () {
      final result = PostingPlans.planExpense(
        dateIso: '2026-11-28T10:00:00.000',
        currency: 'SAR',
        sourceId: 9,
        amount: 200,
        isBank: false,
        description: 'مصروف: كهرباء',
      );
      expect(result.ok, isTrue);
      final rows = result.entry!.flatten();
      final expense = rows.firstWhere((r) => r.account == 'expenses');
      expect(expense.debit, closeTo(200, 0.001));
      expect(expense.credit, 0);
      final cash = rows.firstWhere((r) => r.account == 'cash');
      expect(cash.credit, closeTo(200, 0.001));
      expect(cash.debit, 0);
    });

    test('مصروف بنكي يستخدم البنك', () {
      final result = PostingPlans.planExpense(
        dateIso: '2026-11-28T10:00:00.000',
        currency: 'SAR',
        sourceId: 10,
        amount: 90,
        isBank: true,
      );
      final rows = result.entry!.flatten();
      expect(rows.any((r) => r.account == 'bank' && r.credit > 0), isTrue);
    });

    test('حساب مصروف مخصص (رواتب) يعمل نفس الطريقة', () {
      final result = PostingPlans.planExpense(
        dateIso: '2026-11-28T10:00:00.000',
        currency: 'SAR',
        sourceId: 11,
        amount: 3500,
        isBank: true,
        expenseAccount: 'salaries',
      );
      final rows = result.entry!.flatten();
      expect(
        rows.firstWhere((r) => r.account == 'salaries').debit,
        closeTo(3500, 0.001),
      );
    });
  });

  group('خطة إشعار الدائن: عكس البيع بلا فقد توازن', () {
    test('إشعار كامل نقداً: عوائد + خفض ضريبة مقابل رد نقدي', () {
      final result = PostingPlans.planCreditNote(
        dateIso: '2026-11-28T10:00:00.000',
        currency: 'SAR',
        sourceId: 20,
        netTotal: 500,
        vatAmount: 75,
        grandTotal: 575,
        refundedAmount: 575,
      );
      expect(result.ok, isTrue);
      final e = result.entry!;
      expect(e.isBalanced, isTrue);
      final rows = e.flatten();
      expect(
        rows.firstWhere((r) => r.account == 'sales_returns').debit,
        closeTo(500, 0.001),
      );
      expect(
        rows.firstWhere((r) => r.account == 'vat_payable').debit,
        closeTo(75, 0.001),
      );
      expect(
        rows.firstWhere((r) => r.account == 'cash').credit,
        closeTo(575, 0.001),
      );
      // لا ذمم: رُدّ كل شيء نقداً.
      expect(rows.any((r) => r.account == 'receivable'), isFalse);
    });

    test('إشعار على الذمم فقط: دائن الذمم بالإجمالي', () {
      final result = PostingPlans.planCreditNote(
        dateIso: '2026-11-28T10:00:00.000',
        currency: 'SAR',
        sourceId: 21,
        netTotal: 200,
        vatAmount: 30,
        grandTotal: 230,
        refundedAmount: 0,
      );
      final rows = result.entry!.flatten();
      expect(
        rows.firstWhere((r) => r.account == 'receivable').credit,
        closeTo(230, 0.001),
      );
      expect(result.entry!.isBalanced, isTrue);
    });

    test('المرتجع يعيد تكلفة البضاعة للمخزون ويعكس تكلفة المبيعات', () {
      final result = PostingPlans.planCreditNote(
        dateIso: '2026-11-28T10:00:00.000',
        currency: 'SAR',
        sourceId: 24,
        netTotal: 100,
        vatAmount: 0,
        grandTotal: 100,
        refundedAmount: 0,
        returnedCost: 35,
      );
      expect(result.ok, isTrue);
      final rows = result.entry!.flatten();
      expect(rows.firstWhere((row) => row.account == 'inventory').debit, 35);
      expect(rows.firstWhere((row) => row.account == 'cogs').credit, 35);
      expect(result.entry!.isBalanced, isTrue);
    });

    test('مبلغ مردود أكبر من الإجمالي يرفض', () {
      expect(
        PostingPlans.planCreditNote(
          dateIso: '2026-11-28T10:00:00.000',
          currency: 'SAR',
          sourceId: 22,
          netTotal: 100,
          vatAmount: 15,
          grandTotal: 115,
          refundedAmount: 200,
        ).ok,
        isFalse,
      );
    });
  });

  group('خطة إشعار المدين: بنية البيع نفسها', () {
    test('إشعار مدين يزيد الذمم ويقيّد الإيراد والضريبة', () {
      final result = PostingPlans.planDebitNote(
        dateIso: '2026-11-28T10:00:00.000',
        currency: 'SAR',
        sourceId: 30,
        netTotal: 100,
        vatAmount: 15,
        grandTotal: 115,
      );
      expect(result.ok, isTrue);
      final rows = result.entry!.flatten();
      expect(
        rows.firstWhere((r) => r.account == 'receivable').debit,
        closeTo(115, 0.001),
      );
      // إشعار المدين يرث بنية البيع، والمجموعة مستقرة بالمفتاح sale_sourceId.
      expect(result.entry!.entryGroup, 'sale_30');
    });
  });

  group('قيود متعددة العملات تبقى منفصلة', () {
    test('قيد بالريال وقيد بالدولار لا يختلطان في الفحص', () {
      final sar = PostingPlans.planSale(
        dateIso: '2026-11-28T10:00:00.000',
        currency: 'SAR',
        sourceId: 40,
        netTotal: 100,
        vatAmount: 15,
        grandTotal: 115,
      );
      final usd = PostingPlans.planSale(
        dateIso: '2026-11-28T10:00:00.000',
        currency: 'USD',
        sourceId: 41,
        netTotal: 50,
        vatAmount: 0,
        grandTotal: 50,
      );
      expect(sar.ok && usd.ok, isTrue);
      for (final r in sar.entry!.flatten()) {
        expect(r.currency, 'SAR');
      }
      for (final r in usd.entry!.flatten()) {
        expect(r.currency, 'USD');
      }
    });
  });
}
