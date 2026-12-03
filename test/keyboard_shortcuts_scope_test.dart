import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/general_shortcuts.dart';
import 'package:fatoora/widgets/keyboard_shortcuts_scope.dart';

void main() {
  group('KeyboardShortcutsScope — بنية', () {
    testWidgets('يبني الابن بدون أخطاء', (tester) async {
      GeneralShortcutIntent? received;
      await tester.pumpWidget(
        MaterialApp(
          home: KeyboardShortcutsScope(
            screen: ShortcutScreen.reports,
            onIntent: (i) => received = i,
            child: const Scaffold(body: Text('اختبار')),
          ),
        ),
      );
      expect(find.text('اختبار'), findsOneWidget);
      expect(received, isNull);
    });
  });

  group('ShortcutsHelpDialog — بنية', () {
    testWidgets('يحتوي على عنوان الشاشة والاختصارات', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showDialog<void>(
                  context: ctx,
                  builder: (_) => const ShortcutsHelpDialog(
                    screen: ShortcutScreen.reports,
                  ),
                ),
                child: const Text('فتح'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('فتح'));
      await tester.pumpAndSettle();
      expect(find.textContaining('اختصارات التقارير'), findsOneWidget);
      // يحوي Esc.
      expect(find.text('Esc'), findsOneWidget);
      // يحوي زر حسناً.
      expect(find.text('حسناً'), findsOneWidget);
    });

    testWidgets('لكل شاشة اختصاراتها', (tester) async {
      for (final screen in ShortcutScreen.values) {
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => showDialog<void>(
                    context: ctx,
                    builder: (_) => ShortcutsHelpDialog(screen: screen),
                  ),
                  child: Text('فتح_$screen'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('فتح_$screen'));
        await tester.pumpAndSettle();
        expect(find.textContaining('اختصارات ${screen.label}'), findsOneWidget);
        // Esc متاح لكل الشاشات.
        expect(find.text('Esc'), findsOneWidget);
        await tester.tap(find.text('حسناً'));
        await tester.pumpAndSettle();
      }
    });
  });

  group('buildShortcutsHelpButton — بنية', () {
    testWidgets('يبني زر لوحة المفاتيح', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => buildShortcutsHelpButton(
                ctx,
                ShortcutScreen.editor,
              ),
            ),
          ),
        ),
      );
      expect(find.byIcon(Icons.keyboard_rounded), findsOneWidget);
    });
  });
}
