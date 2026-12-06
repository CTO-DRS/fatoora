import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/pos_shortcuts.dart';

void main() {
  group('kPosShortcuts — خريطة الاختصارات', () {
    test('كل مفتاح دالة F1-F12 معرّف لمرة واحدة', () {
      final keys = kPosShortcuts.keys.toList();
      // 8 اختصارات معرّفة.
      expect(kPosShortcuts.length, 8);
      // لا تكرار.
      expect(keys.toSet().length, keys.length);
    });

    test('F1 → clearSearch', () {
      expect(
        kPosShortcuts[LogicalKeyboardKey.f1],
        PosShortcutIntent.clearSearch,
      );
    });

    test('F2 → scanBarcode', () {
      expect(
        kPosShortcuts[LogicalKeyboardKey.f2],
        PosShortcutIntent.scanBarcode,
      );
    });

    test('F3 → customItem', () {
      expect(
        kPosShortcuts[LogicalKeyboardKey.f3],
        PosShortcutIntent.customItem,
      );
    });

    test('F4 → focusClient', () {
      expect(
        kPosShortcuts[LogicalKeyboardKey.f4],
        PosShortcutIntent.focusClient,
      );
    });

    test('F9 → checkoutCash', () {
      expect(
        kPosShortcuts[LogicalKeyboardKey.f9],
        PosShortcutIntent.checkoutCash,
      );
    });

    test('F10 → checkoutCard', () {
      expect(
        kPosShortcuts[LogicalKeyboardKey.f10],
        PosShortcutIntent.checkoutCard,
      );
    });

    test('F11 → checkoutCredit', () {
      expect(
        kPosShortcuts[LogicalKeyboardKey.f11],
        PosShortcutIntent.checkoutCredit,
      );
    });

    test('F12 → clearCart', () {
      expect(
        kPosShortcuts[LogicalKeyboardKey.f12],
        PosShortcutIntent.clearCart,
      );
    });
  });

  group('resolveShortcut', () {
    test('مفتاح معروف يعيد القصد الصحيح', () {
      expect(
        resolveShortcut(LogicalKeyboardKey.f1),
        PosShortcutIntent.clearSearch,
      );
      expect(
        resolveShortcut(LogicalKeyboardKey.f9),
        PosShortcutIntent.checkoutCash,
      );
      expect(
        resolveShortcut(LogicalKeyboardKey.f12),
        PosShortcutIntent.clearCart,
      );
    });

    test('مفتاح غير معروف يعيد null', () {
      expect(resolveShortcut(LogicalKeyboardKey.keyA), isNull);
      expect(resolveShortcut(LogicalKeyboardKey.space), isNull);
      expect(resolveShortcut(LogicalKeyboardKey.enter), isNull);
      expect(resolveShortcut(LogicalKeyboardKey.escape), isNull);
    });
  });

  group('isShortcutKey', () {
    test('مفاتيح الدالة المعروفة', () {
      expect(isShortcutKey(LogicalKeyboardKey.f1), isTrue);
      expect(isShortcutKey(LogicalKeyboardKey.f2), isTrue);
      expect(isShortcutKey(LogicalKeyboardKey.f3), isTrue);
      expect(isShortcutKey(LogicalKeyboardKey.f4), isTrue);
      expect(isShortcutKey(LogicalKeyboardKey.f9), isTrue);
      expect(isShortcutKey(LogicalKeyboardKey.f10), isTrue);
      expect(isShortcutKey(LogicalKeyboardKey.f11), isTrue);
      expect(isShortcutKey(LogicalKeyboardKey.f12), isTrue);
    });

    test('مفاتيح غير معروفة', () {
      expect(isShortcutKey(LogicalKeyboardKey.keyA), isFalse);
      expect(isShortcutKey(LogicalKeyboardKey.digit1), isFalse);
      expect(isShortcutKey(LogicalKeyboardKey.space), isFalse);
    });

    test('F5-F8 غير معرّفة (محجوزة للمستقبل)', () {
      expect(isShortcutKey(LogicalKeyboardKey.f5), isFalse);
      expect(isShortcutKey(LogicalKeyboardKey.f6), isFalse);
      expect(isShortcutKey(LogicalKeyboardKey.f7), isFalse);
      expect(isShortcutKey(LogicalKeyboardKey.f8), isFalse);
    });
  });

  group('kShortcutDescriptions — الوصف العربي', () {
    test('كل قصد له وصف', () {
      for (final intent in PosShortcutIntent.values) {
        expect(
          descriptionFor(intent),
          isNotNull,
          reason: 'لا وصف للقصد $intent',
        );
      }
    });

    test('عدد الأوصاف = عدد الاختصارات', () {
      expect(kShortcutDescriptions.length, PosShortcutIntent.values.length);
      expect(kShortcutDescriptions.length, kPosShortcuts.length);
    });

    test('كل وصف له keyLabel وlabel وdescription غير فارغة', () {
      for (final d in kShortcutDescriptions) {
        expect(d.keyLabel, isNotEmpty, reason: 'keyLabel فارغ: ${d.intent}');
        expect(d.label, isNotEmpty, reason: 'label فارغ: ${d.intent}');
        expect(
          d.description,
          isNotEmpty,
          reason: 'description فارغ: ${d.intent}',
        );
      }
    });

    test('keyLabel يطابق النمط F + رقم', () {
      for (final d in kShortcutDescriptions) {
        expect(
          RegExp(r'^F\d{1,2}$').hasMatch(d.keyLabel),
          isTrue,
          reason: 'keyLabel غير صالح: ${d.keyLabel}',
        );
      }
    });

    test('كل وصف عربي (يحتوي أحرف عربية)', () {
      final arabicRe = RegExp(r'[\u0600-\u06FF]');
      for (final d in kShortcutDescriptions) {
        expect(
          arabicRe.hasMatch(d.label),
          isTrue,
          reason: 'label ليس عربياً: ${d.label}',
        );
        expect(
          arabicRe.hasMatch(d.description),
          isTrue,
          reason: 'description ليس عربياً: ${d.description}',
        );
      }
    });

    test('لا تكرار في keyLabel', () {
      final labels = kShortcutDescriptions.map((d) => d.keyLabel).toList();
      expect(labels.toSet().length, labels.length, reason: 'keyLabel مكرر');
    });

    test('لا تكرار في intent', () {
      final intents = kShortcutDescriptions.map((d) => d.intent).toList();
      expect(intents.toSet().length, intents.length, reason: 'intent مكرر');
    });
  });

  group('descriptionFor', () {
    test('قصد معروف يعيد الوصف', () {
      final d = descriptionFor(PosShortcutIntent.checkoutCash);
      expect(d, isNotNull);
      expect(d!.keyLabel, 'F9');
      expect(d.label, contains('نقداً'));
    });

    test('كل قصد له keyLabel مطابق للخريطة', () {
      for (final entry in kPosShortcuts.entries) {
        final d = descriptionFor(entry.value);
        expect(d, isNotNull);
        // keyLabel يجب أن يطابق المفتاح.
        expect(
          d!.keyLabel.toUpperCase(),
          entry.key.keyLabel.toUpperCase(),
          reason: 'keyLabel لا يطابق المفتاح ${entry.key}',
        );
      }
    });
  });

  group('PosShortcutIntent — سلامة الـ enum', () {
    test('كل القيم فريدة', () {
      expect(
        PosShortcutIntent.values.toSet().length,
        PosShortcutIntent.values.length,
      );
    });

    test('القيم المتوقعة موجودة', () {
      expect(PosShortcutIntent.values, contains(PosShortcutIntent.clearSearch));
      expect(PosShortcutIntent.values, contains(PosShortcutIntent.scanBarcode));
      expect(PosShortcutIntent.values, contains(PosShortcutIntent.customItem));
      expect(PosShortcutIntent.values, contains(PosShortcutIntent.focusClient));
      expect(
        PosShortcutIntent.values,
        contains(PosShortcutIntent.checkoutCash),
      );
      expect(
        PosShortcutIntent.values,
        contains(PosShortcutIntent.checkoutCard),
      );
      expect(
        PosShortcutIntent.values,
        contains(PosShortcutIntent.checkoutCredit),
      );
      expect(PosShortcutIntent.values, contains(PosShortcutIntent.clearCart));
    });
  });
}
