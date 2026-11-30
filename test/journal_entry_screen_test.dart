import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/accounting/chart_of_accounts.dart';
import 'package:fatoora/accounting/cost_center.dart';
import 'package:fatoora/accounting/double_entry.dart';
import 'package:fatoora/accounting/manual_entry.dart';
import 'package:fatoora/models/journal.dart';
import 'package:fatoora/screens/journal_entry_screen.dart';

/// اختبارات شاشة القيد المحاسبي اليدوي (v0.3.3): الرسم، المجاميع
/// الحية، حفظ قيد متوازن عبر التبعيات المحقونة، ورفض القيد غير
/// المتوازن برسالة ظاهرة دون أي كتابة.

List<AccountNode> _fakeAccounts() => const [
  AccountNode(
    key: 'cash',
    code: '1.1.1',
    nameAr: 'الصندوق',
    type: AccountType.asset,
    normalSide: AccountNormalSide.debit,
  ),
  AccountNode(
    key: 'sales',
    code: '4.1',
    nameAr: 'المبيعات',
    type: AccountType.revenue,
    normalSide: AccountNormalSide.credit,
  ),
];

List<CostCenter> _fakeCenters() => [
  CostCenter(id: 3, key: 'cc-main', code: '1', nameAr: 'الفرع الرئيسي'),
];

class _Harness {
  _Harness();

  BalancedEntry? captured;
  int postCalls = 0;

  Future<void> post(BalancedEntry entry) async {
    captured = entry;
    postCalls++;
  }

  Widget build() => MaterialApp(
    home: JournalEntryScreen(
      initialCurrency: 'ر.س',
      loadAccounts: () async => _fakeAccounts(),
      loadCenters: () async => _fakeCenters(),
      postEntry: post,
    ),
  );
}

Future<void> _pickAccount(
  WidgetTester tester, {
  required int dropdownIndex,
  required String itemText,
}) async {
  await tester.tap(
    find.byType(DropdownButtonFormField<String>).at(dropdownIndex),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text(itemText).last);
  await tester.pumpAndSettle();
}

void main() {
  group('شاشة القيد اليدوي', () {
    testWidgets('الرسم الافتراضي: مجاميع صفرية ومتوازنة وسطر واحد', (
      tester,
    ) async {
      await tester.pumpWidget(_Harness().build());
      await tester.pumpAndSettle();

      expect(find.text('قيد محاسبي يدوي'), findsOneWidget);
      expect(find.text('سطر 1'), findsOneWidget);
      expect(find.text('المدين'), findsOneWidget);
      expect(find.text('الدائن'), findsOneWidget);
      expect(find.text('الفرق'), findsOneWidget);
      expect(find.text('0.00'), findsNWidgets(3));
      expect(find.text('متوازن'), findsOneWidget);
      expect(find.text('ر.س'), findsOneWidget);
    });

    testWidgets('المجاميع تتحدث حياً مع كتابة المبلغ', (tester) async {
      await tester.pumpWidget(_Harness().build());
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'المبلغ').first,
        '١٢٥٠٫٥٠',
      );
      await tester.pumpAndSettle();

      expect(find.text('1250.50'), findsOneWidget);
    });

    testWidgets('حفظ قيد متوازن يستدعي postEntry بمصدر manual', (tester) async {
      final harness = _Harness();
      await tester.pumpWidget(harness.build());
      await tester.pumpAndSettle();

      // السطر الأول: مدين الصندوق بألف ريال.
      await _pickAccount(tester, dropdownIndex: 0, itemText: '1.1.1 — الصندوق');
      await tester.enterText(
        find.widgetWithText(TextField, 'المبلغ').first,
        '1,000.00',
      );
      await tester.pumpAndSettle();

      // السطر الثاني: دائن المبيعات بالمبلغ نفسه.
      await tester.tap(find.text('إضافة سطر'));
      await tester.pumpAndSettle();
      await _pickAccount(tester, dropdownIndex: 1, itemText: '4.1 — المبيعات');
      await tester.tap(
        find
            .descendant(
              of: find.byType(SegmentedButton<ManualSide>),
              matching: find.text('دائن'),
            )
            .last,
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'المبلغ').last,
        '1000',
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('حفظ القيد'));
      await tester.pumpAndSettle();

      expect(harness.postCalls, 1);
      final entry = harness.captured!;
      expect(entry.isBalanced, isTrue);
      expect(entry.sourceType, JournalSource.manual);
      expect(entry.entryGroup, startsWith('manual_'));
      expect(entry.debitTotal, closeTo(1000, 0.001));
      expect(entry.creditTotal, closeTo(1000, 0.001));
      expect(entry.flatten().length, 2);
      // لا رسالة خطأ ظاهرة بعد الحفظ الناجح.
      expect(find.text('تعذّر حفظ القيد'), findsNothing);
    });

    testWidgets('القيد غير المتوازن يُرفض برسالة ظاهرة وبلا كتابة', (
      tester,
    ) async {
      final harness = _Harness();
      await tester.pumpWidget(harness.build());
      await tester.pumpAndSettle();

      await _pickAccount(tester, dropdownIndex: 0, itemText: '1.1.1 — الصندوق');
      await tester.enterText(
        find.widgetWithText(TextField, 'المبلغ').first,
        '100',
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('حفظ القيد'));
      await tester.pumpAndSettle();

      expect(harness.postCalls, 0);
      expect(find.text('تعذّر حفظ القيد'), findsOneWidget);
      expect(find.textContaining('غير متوازن'), findsWidgets);
    });

    testWidgets('سطر بحساب بلا مبلغ يعرض خطأ السطر المرقم', (tester) async {
      final harness = _Harness();
      await tester.pumpWidget(harness.build());
      await tester.pumpAndSettle();

      await _pickAccount(tester, dropdownIndex: 0, itemText: '1.1.1 — الصندوق');
      await tester.tap(find.text('حفظ القيد'));
      await tester.pumpAndSettle();

      expect(harness.postCalls, 0);
      expect(find.textContaining('السطر 1'), findsOneWidget);
    });
  });
}
