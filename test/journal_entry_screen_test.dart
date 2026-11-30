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
///
/// عناصر الشاشة أسفل بعضها في ListView كسول — كل تفاعل يسبقه
/// ensureVisible للعنصر حتى يكون في المنفذ وقابلًا للضغط فعلاً.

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

/// تمرير العنصر إلى داخل المنفذ قبل أي تفاعل — ListView كسول
/// قد لا يبني العناصر أسفل الخط حتى تُكشف.
Future<void> _reveal(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isNotEmpty) {
    // مبني في الشجرة — كشفه الأدنى الممكن يكفي.
    await tester.ensureVisible(finder.first);
  } else {
    // غير مبني بعد خارج المنفذ — التمرير التدريجي حتى يظهر.
    await tester.scrollUntilVisible(finder, 150);
  }
  await tester.pumpAndSettle();
}

Future<void> _pickAccount(
  WidgetTester tester, {
  required int dropdownIndex,
  required String itemText,
}) async {
  await _reveal(
    tester,
    find.byType(DropdownButtonFormField<String>).at(dropdownIndex),
  );
  await tester.tap(
    find.byType(DropdownButtonFormField<String>).at(dropdownIndex),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text(itemText).last);
  await tester.pumpAndSettle();
}

Future<void> _enterAmount(
  WidgetTester tester, {
  required int fieldIndex,
  required String text,
}) async {
  final fields = find.widgetWithText(TextField, 'المبلغ');
  await _reveal(tester, fields.at(fieldIndex));
  await tester.enterText(fields.at(fieldIndex), text);
  await tester.pumpAndSettle();
}

Future<void> _tapSave(WidgetTester tester) async {
  await _reveal(tester, find.text('حفظ القيد'));
  await tester.tap(find.text('حفظ القيد'));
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

      // enterText يعمل مباشرة دون ضغط أو تمرير — وبطاقة المجاميع
      // العلوية تبقى في شجرة البناء فلا تختفي خلاياها.
      await tester.enterText(
        find.widgetWithText(TextField, 'المبلغ').first,
        '١٢٥٠٫٥٠',
      );
      await tester.pumpAndSettle();

      // «1250.50» في خليتي المدين والفرق معاً (الدائن صفر).
      expect(find.text('1250.50'), findsNWidgets(2));
    });

    testWidgets('حفظ قيد متوازن يستدعي postEntry بمصدر manual', (tester) async {
      final harness = _Harness();
      await tester.pumpWidget(harness.build());
      await tester.pumpAndSettle();

      // السطر الأول: مدين الصندوق بألف ريال.
      await _pickAccount(tester, dropdownIndex: 0, itemText: '1.1.1 — الصندوق');
      await _enterAmount(tester, fieldIndex: 0, text: '1,000.00');

      // السطر الثاني: دائن المبيعات بالمبلغ نفسه.
      await _reveal(tester, find.text('إضافة سطر'));
      await tester.tap(find.text('إضافة سطر'));
      await tester.pumpAndSettle();

      await _pickAccount(tester, dropdownIndex: 1, itemText: '4.1 — المبيعات');
      await _reveal(
        tester,
        find
            .descendant(
              of: find.byType(SegmentedButton<ManualSide>),
              matching: find.text('دائن'),
            )
            .last,
      );
      await tester.tap(
        find
            .descendant(
              of: find.byType(SegmentedButton<ManualSide>),
              matching: find.text('دائن'),
            )
            .last,
      );
      await tester.pumpAndSettle();
      await _enterAmount(tester, fieldIndex: 1, text: '1000');

      await _tapSave(tester);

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
      await _enterAmount(tester, fieldIndex: 0, text: '100');

      await _tapSave(tester);

      expect(harness.postCalls, 0);
      expect(find.text('تعذّر حفظ القيد'), findsOneWidget);
      expect(find.textContaining('غير متوازن'), findsWidgets);
    });

    testWidgets('سطر بحساب بلا مبلغ يعرض خطأ السطر المرقم', (tester) async {
      final harness = _Harness();
      await tester.pumpWidget(harness.build());
      await tester.pumpAndSettle();

      await _pickAccount(tester, dropdownIndex: 0, itemText: '1.1.1 — الصندوق');

      await _tapSave(tester);

      expect(harness.postCalls, 0);
      expect(find.textContaining('السطر 1'), findsOneWidget);
    });
  });
}
