import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/accounting/manual_entry.dart';
import 'package:fatoora/models/journal.dart';

/// اختبارات الإدخال اليدوي للقيود (v0.3.3): تحليل المبالغ العربية،
/// بناء القيد المتوازن عبر المحرك الأم، ورفض الحالات الخاطئة
/// برسائل عربية مرقمة.

ManualEntryLine _line({
  String account = '',
  ManualSide side = ManualSide.debit,
  String amount = '',
  int? costCenterId,
  String note = '',
}) => ManualEntryLine(
  account: account,
  side: side,
  amountText: amount,
  costCenterId: costCenterId,
  note: note,
);

void main() {
  group('parseAmountText — تحليل المبالغ', () {
    test('أرقام لاتينية بفاصلة عشرية', () {
      expect(parseAmountText('1250.50'), 1250.5);
    });

    test('أرقام عربية-هندية بفاصلة عشرية عربية', () {
      expect(parseAmountText('١٢٥٠٫٥٠'), 1250.5);
    });

    test('فاصلة الآلاف اللاتينية مع علامة عشرية', () {
      expect(parseAmountText('1,250.50'), 1250.5);
    });

    test('فاصل الآلاف العربي والمسافات', () {
      expect(parseAmountText('١٬٢٥٠'), 1250);
      expect(parseAmountText('  2 500.75  '), 2500.75);
    });

    test('نص فارغ أو غير رقمي يعود null', () {
      expect(parseAmountText(''), isNull);
      expect(parseAmountText('abc'), isNull);
      expect(parseAmountText('12.5.6'), isNull);
    });

    test('القيم السالبة مرفوضة (null لا رقم سالب)', () {
      expect(parseAmountText('-5'), isNull);
    });
  });

  group('ManualEntryDraft — مجاميع حية', () {
    test('مجاميع المدين والدائن والفرق', () {
      final draft = ManualEntryDraft(
        dateIso: '2026-11-30',
        currency: 'ر.س',
        description: 'تسوية',
        lines: [
          _line(account: 'cash', amount: '١٠٠٫٥٠'),
          _line(account: 'sales', side: ManualSide.credit, amount: '100.50'),
        ],
      );
      expect(draft.debitSum, closeTo(100.5, 0.001));
      expect(draft.creditSum, closeTo(100.5, 0.001));
      expect(draft.diff, closeTo(0, 0.001));
      expect(draft.isBalanced, isTrue);
    });

    test('النصوص غير الصالحة لا تُسهم في المجاميع', () {
      final draft = ManualEntryDraft(
        dateIso: '2026-11-30',
        currency: '',
        description: '',
        lines: [
          _line(account: 'cash', amount: '50'),
          _line(account: 'bank', amount: 'نص غير رقمي'),
        ],
      );
      expect(draft.debitSum, closeTo(50, 0.001));
    });
  });

  group('build — بناء القيد النهائي', () {
    test('قيد متوازن يبنى بمصدر manual ومجموعة فريدة', () {
      final draft = ManualEntryDraft(
        dateIso: '2026-11-30',
        currency: 'ر.س',
        description: 'قيد افتتاحي',
        lines: [
          _line(
            account: 'bank',
            amount: '1,000.00',
            costCenterId: 3,
            note: 'إيداع رأس مال',
          ),
          _line(account: 'capital', side: ManualSide.credit, amount: '١٠٠٠'),
        ],
      );
      final result = draft.build(entryGroup: 'manual_123');
      expect(result.ok, isTrue);
      final entry = result.entry!;
      expect(entry.isBalanced, isTrue);
      expect(entry.sourceType, JournalSource.manual);
      expect(entry.entryGroup, 'manual_123');
      expect(entry.currency, 'ر.س');
      expect(entry.debitTotal, closeTo(1000, 0.001));
      expect(entry.creditTotal, closeTo(1000, 0.001));
      final flat = entry.flatten();
      expect(flat.length, 2);
      expect(flat.first.costCenterId, 3);
      expect(flat.first.description, 'إيداع رأس مال');
    });

    test('الأسطر الفارغة تُسقط ولا تمنع البناء', () {
      final draft = ManualEntryDraft(
        dateIso: '2026-11-30',
        currency: '',
        description: '',
        lines: [
          _line(account: 'cash', amount: '100'),
          _line(), // سطر أضيف وترك فارغاً
          _line(account: 'sales', side: ManualSide.credit, amount: '100'),
        ],
      );
      final result = draft.build(entryGroup: 'manual_x');
      expect(result.ok, isTrue);
      expect(result.entry!.flatten().length, 2);
    });

    test('قيد غير متوازن يُرفض برسالة المحرك الأم', () {
      final draft = ManualEntryDraft(
        dateIso: '2026-11-30',
        currency: 'ر.س',
        description: '',
        lines: [
          _line(account: 'cash', amount: '100'),
          _line(account: 'sales', side: ManualSide.credit, amount: '90'),
        ],
      );
      final result = draft.build(entryGroup: 'manual_x');
      expect(result.ok, isFalse);
      expect(result.entry, isNull);
      expect(result.errors.join(' '), contains('غير متوازن'));
    });

    test('حساب بلا مبلغ يعود بخطأ مرقم', () {
      final draft = ManualEntryDraft(
        dateIso: '2026-11-30',
        currency: '',
        description: '',
        lines: [_line(account: 'cash', amount: '')],
      );
      final result = draft.build(entryGroup: 'manual_x');
      expect(result.errors.first, contains('السطر 1'));
      expect(result.errors.first, contains('المبلغ'));
    });

    test('مبلغ بلا حساب يعود بخطأ مرقم', () {
      final draft = ManualEntryDraft(
        dateIso: '2026-11-30',
        currency: '',
        description: '',
        lines: [_line(side: ManualSide.credit, amount: '50')],
      );
      final result = draft.build(entryGroup: 'manual_x');
      expect(result.errors.first, contains('اختر الحساب'));
    });

    test('مبلغ نصي غير صالح يعود بخطأ مرقم', () {
      final draft = ManualEntryDraft(
        dateIso: '2026-11-30',
        currency: '',
        description: '',
        lines: [_line(account: 'cash', amount: '٥٠.٣.١')],
      );
      final result = draft.build(entryGroup: 'manual_x');
      expect(result.errors.first, contains('المبلغ غير صالح'));
    });

    test('مبلغ صفر يُرفض برسالة واضحة', () {
      final draft = ManualEntryDraft(
        dateIso: '2026-11-30',
        currency: '',
        description: '',
        lines: [_line(account: 'cash', amount: '0')],
      );
      final result = draft.build(entryGroup: 'manual_x');
      expect(result.errors.first, contains('أكبر من صفر'));
    });

    test('مسودة كلها أسطر فارغة تُرفض', () {
      final draft = ManualEntryDraft(
        dateIso: '2026-11-30',
        currency: '',
        description: '',
        lines: [_line(), _line()],
      );
      final result = draft.build(entryGroup: 'manual_x');
      expect(result.errors.first, contains('أسطر فارغة'));
    });
  });
}
