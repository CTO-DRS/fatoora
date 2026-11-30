/// اختبارات ربط المصروف بمركز التكلفة (v0.3.4): نقية بالكامل.
///
/// تغطي:
/// - نموذج المصروف: تكوين ونسخ وترحيل (toMap/fromMap) بمركز وبلا مركز
/// - محرك القيود: planExpense يحمل المركز على سطر المصروف المدين فقط،
///   ويبقى القيد متوازناً، والسلوك القديم بلا مركز محفوظ
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/accounting/double_entry.dart';
import 'package:fatoora/models/expense.dart';
import 'package:fatoora/models/journal.dart';

const String _now = '2026-11-30T12:00:00.000';

void main() {
  group('ExpenseRecord — المركز في النموذج', () {
    test('بلا مركز: القيمة فارغة وعمودها لا يُكتب بمعنى «صفر»', () {
      final e = ExpenseRecord(
        title: 'قرطاسية',
        amount: 45,
        dateIso: '2026-02-01',
        createdAtIso: _now,
      );
      expect(e.costCenterId, isNull);
      final map = e.toMap(nowIso: _now);
      expect(map['cost_center_id'], isNull);
    });

    test('بمركز: يمر عبر clone و toMap ومن fromMap', () {
      final e = ExpenseRecord(
        title: 'إيجار فرع المدينة',
        category: 'إيجارات',
        amount: 3500,
        dateIso: '2026-02-01',
        method: ExpenseMethod.bankTransfer,
        currency: 'SAR',
        costCenterId: 12,
        createdAtIso: _now,
      );
      final clone = e.clone();
      expect(clone.costCenterId, 12);
      expect(clone.title, e.title);

      final map = e.toMap(nowIso: _now);
      expect(map['cost_center_id'], 12);

      final back = ExpenseRecord.fromMap(map);
      expect(back.costCenterId, 12);
      expect(back.title, 'إيجار فرع المدينة');
      expect(back.amount, 3500);
      expect(back.method, ExpenseMethod.bankTransfer);
    });

    test('من خريطة بلا عمود المركز (صف قديم): القيمة تبقى فارغة', () {
      final back = ExpenseRecord.fromMap({
        'id': 3,
        'title': 'مصروف قديم',
        'category': 'أخرى',
        'amount': 100.0,
        'date_iso': '2026-01-01',
        'method': 'cash',
        'currency': '',
        'note': '',
        'receipt_path': '',
        'ai_classified': 0,
        'created_at': _now,
        'updated_at': _now,
      });
      expect(back.costCenterId, isNull);
    });
  });

  group('PostingPlans.planExpense — المركز في القيد', () {
    test('بمركز: سطر المصروف المدين يحمله وسطر الصندوق لا يحمله', () {
      final result = PostingPlans.planExpense(
        dateIso: '2026-02-01',
        currency: 'SAR',
        sourceId: 5,
        amount: 500.0,
        isBank: false,
        description: 'مصروف: صيانة',
        costCenterId: 9,
      );
      expect(result.errors, isEmpty);
      final entry = result.entry;
      expect(entry, isNotNull);
      final lines = entry!.flatten();
      expect(lines, hasLength(2));

      final debit = lines.firstWhere((l) => l.debit > 0);
      final credit = lines.firstWhere((l) => l.credit > 0);
      expect(debit.account, 'expenses');
      expect(debit.costCenterId, 9, reason: 'المركز على طرف المصروف');
      expect(credit.account, 'cash');
      expect(credit.costCenterId, isNull, reason: 'طرف الصرف لا يُحمّل مركزاً');

      // التوازن محفوظ.
      final totalDebit = lines.fold<double>(0, (s, l) => s + l.debit);
      final totalCredit = lines.fold<double>(0, (s, l) => s + l.credit);
      expect((totalDebit - totalCredit).abs() < 0.005, isTrue);
    });

    test('بمركز عبر البنك: الحمل على المصروف لا يتأثر بطريقة الصرف', () {
      final result = PostingPlans.planExpense(
        dateIso: '2026-02-01',
        currency: 'SAR',
        sourceId: 6,
        amount: 1200.0,
        isBank: true,
        costCenterId: 4,
      );
      final entry = result.entry!;
      final debit = entry.flatten().firstWhere((l) => l.debit > 0);
      expect(debit.costCenterId, 4);
      final credit = entry.flatten().firstWhere((l) => l.credit > 0);
      expect(credit.account, 'bank');
      expect(credit.costCenterId, isNull);
    });

    test('بلا مركز (السلوك القديم): كل الأسطر فارغة المركز', () {
      final result = PostingPlans.planExpense(
        dateIso: '2026-02-01',
        currency: 'SAR',
        sourceId: 7,
        amount: 300.0,
        isBank: false,
      );
      expect(result.errors, isEmpty);
      for (final l in result.entry!.flatten()) {
        expect(l.costCenterId, isNull);
      }
    });

    test('حساب مصروف مخصص: المركز يتبع الحساب المخصص لا الحساب الافتراضي', () {
      final result = PostingPlans.planExpense(
        dateIso: '2026-02-01',
        currency: 'SAR',
        sourceId: 8,
        amount: 77.5,
        isBank: false,
        expenseAccount: 'rent',
        costCenterId: 2,
      );
      final debit = result.entry!.flatten().firstWhere((l) => l.debit > 0);
      expect(debit.account, 'rent');
      expect(debit.costCenterId, 2);
    });
  });
}
