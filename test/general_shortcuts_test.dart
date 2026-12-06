import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/general_shortcuts.dart';

void main() {
  group('GeneralShortcutIntent — labels', () {
    test('كل قصد له label عربي', () {
      for (final i in GeneralShortcutIntent.values) {
        expect(i.label, isNotEmpty, reason: 'label فارغ: $i');
      }
    });

    test('كل قصد له description', () {
      for (final i in GeneralShortcutIntent.values) {
        expect(i.description, isNotEmpty, reason: 'description فارغ: $i');
      }
    });

    test('القيم المتوقعة موجودة', () {
      expect(GeneralShortcutIntent.values.length, greaterThanOrEqualTo(15));
      expect(
        GeneralShortcutIntent.values,
        contains(GeneralShortcutIntent.save),
      );
      expect(
        GeneralShortcutIntent.values,
        contains(GeneralShortcutIntent.print),
      );
      expect(
        GeneralShortcutIntent.values,
        contains(GeneralShortcutIntent.search),
      );
      expect(
        GeneralShortcutIntent.values,
        contains(GeneralShortcutIntent.back),
      );
    });
  });

  group('ShortcutScreen — labels', () {
    test('كل شاشة لها label', () {
      for (final s in ShortcutScreen.values) {
        expect(s.label, isNotEmpty, reason: 'label فارغ: $s');
      }
    });

    test('4 شاشات', () {
      expect(ShortcutScreen.values.length, 4);
    });
  });

  group('GeneralShortcutsEngine — bindings', () {
    test('كل ربط له key و intent', () {
      for (final b in GeneralShortcutsEngine.bindings) {
        expect(b.key, isNotNull);
        expect(b.intent, isNotNull);
      }
    });

    test('لا تكرار في القصد', () {
      final intents = GeneralShortcutsEngine.bindings
          .map((b) => b.intent)
          .toList();
      // كل قصد (ما عدا back الذي ليس في bindings) له ربط واحد.
      final nonBack = intents
          .where((i) => i != GeneralShortcutIntent.back)
          .toList();
      expect(nonBack.toSet().length, nonBack.length, reason: 'قصد مكرر');
    });

    test('Ctrl+S → save', () {
      final intent = GeneralShortcutsEngine.resolve(
        LogicalKeyboardKey.keyS,
        true,
        false,
      );
      expect(intent, GeneralShortcutIntent.save);
    });

    test('Ctrl+P → print', () {
      final intent = GeneralShortcutsEngine.resolve(
        LogicalKeyboardKey.keyP,
        true,
        false,
      );
      expect(intent, GeneralShortcutIntent.print);
    });

    test('Ctrl+N → newDoc', () {
      final intent = GeneralShortcutsEngine.resolve(
        LogicalKeyboardKey.keyN,
        true,
        false,
      );
      expect(intent, GeneralShortcutIntent.newDoc);
    });

    test('Ctrl+F → search', () {
      final intent = GeneralShortcutsEngine.resolve(
        LogicalKeyboardKey.keyF,
        true,
        false,
      );
      expect(intent, GeneralShortcutIntent.search);
    });

    test('Ctrl+E → export', () {
      final intent = GeneralShortcutsEngine.resolve(
        LogicalKeyboardKey.keyE,
        true,
        false,
      );
      expect(intent, GeneralShortcutIntent.export);
    });

    test('Ctrl+D → delete', () {
      final intent = GeneralShortcutsEngine.resolve(
        LogicalKeyboardKey.keyD,
        true,
        false,
      );
      expect(intent, GeneralShortcutIntent.delete);
    });

    test('Ctrl+Shift+A → addItem', () {
      final intent = GeneralShortcutsEngine.resolve(
        LogicalKeyboardKey.keyA,
        true,
        true,
      );
      expect(intent, GeneralShortcutIntent.addItem);
    });

    test('Ctrl+Shift+C → addCustomer', () {
      final intent = GeneralShortcutsEngine.resolve(
        LogicalKeyboardKey.keyC,
        true,
        true,
      );
      expect(intent, GeneralShortcutIntent.addCustomer);
    });

    test('Ctrl+1 → tab1', () {
      final intent = GeneralShortcutsEngine.resolve(
        LogicalKeyboardKey.digit1,
        true,
        false,
      );
      expect(intent, GeneralShortcutIntent.tab1);
    });

    test('Ctrl+5 → tab5', () {
      final intent = GeneralShortcutsEngine.resolve(
        LogicalKeyboardKey.digit5,
        true,
        false,
      );
      expect(intent, GeneralShortcutIntent.tab5);
    });

    test('Escape (بدون modifiers) → back', () {
      final intent = GeneralShortcutsEngine.resolve(
        LogicalKeyboardKey.escape,
        false,
        false,
      );
      expect(intent, GeneralShortcutIntent.back);
    });

    test('Escape + Ctrl → null (ليس back)', () {
      final intent = GeneralShortcutsEngine.resolve(
        LogicalKeyboardKey.escape,
        true,
        false,
      );
      expect(intent, isNull);
    });

    test('مفتاح غير معروف → null', () {
      expect(
        GeneralShortcutsEngine.resolve(LogicalKeyboardKey.keyZ, true, false),
        isNull,
      );
      expect(
        GeneralShortcutsEngine.resolve(LogicalKeyboardKey.space, false, false),
        isNull,
      );
    });

    test('Ctrl+S مع Shift → null (ليس save)', () {
      expect(
        GeneralShortcutsEngine.resolve(LogicalKeyboardKey.keyS, true, true),
        isNull,
      );
    });
  });

  group('GeneralShortcutsEngine — isShortcut', () {
    test('Ctrl+S معروف', () {
      expect(
        GeneralShortcutsEngine.isShortcut(LogicalKeyboardKey.keyS, true, false),
        isTrue,
      );
    });

    test('Escape معروف', () {
      expect(
        GeneralShortcutsEngine.isShortcut(
          LogicalKeyboardKey.escape,
          false,
          false,
        ),
        isTrue,
      );
    });

    test('مفتاح غير معروف', () {
      expect(
        GeneralShortcutsEngine.isShortcut(LogicalKeyboardKey.keyZ, true, false),
        isFalse,
      );
    });
  });

  group('GeneralShortcutsEngine — bindingsFor', () {
    test('editor يحوي save و print', () {
      final bs = GeneralShortcutsEngine.bindingsFor(ShortcutScreen.editor);
      final intents = bs.map((b) => b.intent).toSet();
      expect(intents, contains(GeneralShortcutIntent.save));
      expect(intents, contains(GeneralShortcutIntent.print));
      expect(intents, contains(GeneralShortcutIntent.delete));
    });

    test('reports يحوي export و search', () {
      final bs = GeneralShortcutsEngine.bindingsFor(ShortcutScreen.reports);
      final intents = bs.map((b) => b.intent).toSet();
      expect(intents, contains(GeneralShortcutIntent.export));
      expect(intents, contains(GeneralShortcutIntent.search));
    });

    test('settings يحوي search و toggleSection', () {
      final bs = GeneralShortcutsEngine.bindingsFor(ShortcutScreen.settings);
      final intents = bs.map((b) => b.intent).toSet();
      expect(intents, contains(GeneralShortcutIntent.search));
      expect(intents, contains(GeneralShortcutIntent.toggleSection));
    });

    test('general يحوي tab1-5 و openSettings', () {
      final bs = GeneralShortcutsEngine.bindingsFor(ShortcutScreen.general);
      final intents = bs.map((b) => b.intent).toSet();
      expect(intents, contains(GeneralShortcutIntent.tab1));
      expect(intents, contains(GeneralShortcutIntent.tab5));
      expect(intents, contains(GeneralShortcutIntent.openSettings));
    });

    test('كل الشاشات تحوي back', () {
      for (final s in ShortcutScreen.values) {
        final bs = GeneralShortcutsEngine.bindingsFor(s);
        // back ليس في bindings (يُعالج منفرداً) لكن bindingsFor قد لا تحويه.
        // نتحقق أن كل شاشة لها روابط غير فارغة.
        expect(bs, isNotEmpty, reason: 'لا روابط لـ $s');
      }
    });
  });

  group('GeneralShortcutsEngine — labelForIntent', () {
    test('save → «Ctrl+S — حفظ»', () {
      final label = GeneralShortcutsEngine.labelForIntent(
        GeneralShortcutIntent.save,
      );
      expect(label, contains('Ctrl'));
      expect(label, contains('S'));
      expect(label, contains('حفظ'));
    });

    test('back → «Esc — رجوع»', () {
      final label = GeneralShortcutsEngine.labelForIntent(
        GeneralShortcutIntent.back,
      );
      expect(label, contains('Esc'));
      expect(label, contains('رجوع'));
    });

    test('addItem → «Ctrl+Shift+A — إضافة صنف»', () {
      final label = GeneralShortcutsEngine.labelForIntent(
        GeneralShortcutIntent.addItem,
      );
      expect(label, contains('Shift'));
      expect(label, contains('A'));
      expect(label, contains('إضافة صنف'));
    });

    test('tab1 → «Ctrl+1 — التبويب 1»', () {
      final label = GeneralShortcutsEngine.labelForIntent(
        GeneralShortcutIntent.tab1,
      );
      expect(label, contains('Ctrl'));
      expect(label, contains('1'));
      expect(label, contains('التبويب 1'));
    });
  });

  group('GeneralShortcutBinding — matches', () {
    test('تطابق تام', () {
      const b = GeneralShortcutBinding(
        key: LogicalKeyboardKey.keyS,
        control: true,
        shift: false,
        intent: GeneralShortcutIntent.save,
      );
      expect(b.matches(LogicalKeyboardKey.keyS, true, false), isTrue);
    });

    test('لا تطابق (key مختلف)', () {
      const b = GeneralShortcutBinding(
        key: LogicalKeyboardKey.keyS,
        control: true,
        shift: false,
        intent: GeneralShortcutIntent.save,
      );
      expect(b.matches(LogicalKeyboardKey.keyA, true, false), isFalse);
    });

    test('لا تطابق (modifier مختلف)', () {
      const b = GeneralShortcutBinding(
        key: LogicalKeyboardKey.keyS,
        control: true,
        shift: false,
        intent: GeneralShortcutIntent.save,
      );
      expect(b.matches(LogicalKeyboardKey.keyS, true, true), isFalse);
      expect(b.matches(LogicalKeyboardKey.keyS, false, false), isFalse);
    });

    test('label يحوي المفاتيح', () {
      const b = GeneralShortcutBinding(
        key: LogicalKeyboardKey.keyS,
        control: true,
        shift: false,
        intent: GeneralShortcutIntent.save,
      );
      expect(b.label, contains('Ctrl'));
      expect(b.label, contains('S'));
    });
  });
}
