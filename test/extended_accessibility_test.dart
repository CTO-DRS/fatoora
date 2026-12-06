import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/utils/accessibility_engine.dart';
import 'package:fatoora/utils/extended_accessibility_engine.dart';

void main() {
  group('IconStyle — labels', () {
    test('كل نمط له label', () {
      expect(IconStyle.outlined.label, isNotEmpty);
      expect(IconStyle.filled.label, isNotEmpty);
    });

    test('كل نمط له description', () {
      expect(IconStyle.outlined.description, isNotEmpty);
      expect(IconStyle.filled.description, isNotEmpty);
    });

    test('outlined = افتراضي', () {
      expect(IconStyle.values.first, IconStyle.outlined);
    });
  });

  group('ExtendedAccessibilitySettings — defaults', () {
    test('colorMotion = true افتراضياً', () {
      expect(ExtendedAccessibilitySettings.defaults.colorMotion, isTrue);
    });

    test('iconStyle = outlined افتراضياً', () {
      expect(
        ExtendedAccessibilitySettings.defaults.iconStyle,
        IconStyle.outlined,
      );
    });

    test('useFilledIcons = false للافتراضي', () {
      expect(ExtendedAccessibilitySettings.defaults.useFilledIcons, isFalse);
    });

    test('copyWith يعدّل القيم', () {
      final s = ExtendedAccessibilitySettings.defaults.copyWith(
        colorMotion: false,
        iconStyle: IconStyle.filled,
      );
      expect(s.colorMotion, isFalse);
      expect(s.iconStyle, IconStyle.filled);
      expect(s.useFilledIcons, isTrue);
    });

    test('delegates للـ base', () {
      const s = ExtendedAccessibilitySettings(
        base: AccessibilitySettings(
          fontSizeLevel: FontSizeLevel.large,
          highContrast: true,
          reduceMotion: false,
          screenReaderLabels: true,
        ),
        colorMotion: true,
        iconStyle: IconStyle.outlined,
      );
      expect(s.isLargeText, isTrue);
      expect(s.highContrast, isTrue);
      expect(s.scale, FontSizeLevel.large.scale);
    });
  });

  group('ExtendedAccessibilityEngine — disableGradients', () {
    test('colorMotion=false → true (تعطيل)', () {
      expect(
        ExtendedAccessibilityEngine.disableGradients(
          colorMotion: false,
          reduceMotion: false,
        ),
        isTrue,
      );
    });

    test('reduceMotion=true → true (تعطيل)', () {
      expect(
        ExtendedAccessibilityEngine.disableGradients(
          colorMotion: true,
          reduceMotion: true,
        ),
        isTrue,
      );
    });

    test('colorMotion=true + reduceMotion=false → false (تفعيل)', () {
      expect(
        ExtendedAccessibilityEngine.disableGradients(
          colorMotion: true,
          reduceMotion: false,
        ),
        isFalse,
      );
    });
  });

  group('ExtendedAccessibilityEngine — disableIconAnimations', () {
    test('reduceMotion=true → true', () {
      expect(
        ExtendedAccessibilityEngine.disableIconAnimations(
          reduceMotion: true,
          colorMotion: true,
        ),
        isTrue,
      );
    });

    test('colorMotion=false → true', () {
      expect(
        ExtendedAccessibilityEngine.disableIconAnimations(
          reduceMotion: false,
          colorMotion: false,
        ),
        isTrue,
      );
    });

    test('كلاهما false → false', () {
      expect(
        ExtendedAccessibilityEngine.disableIconAnimations(
          reduceMotion: false,
          colorMotion: true,
        ),
        isFalse,
      );
    });
  });

  group('ExtendedAccessibilityEngine — recommend', () {
    test('كبير السن → colorMotion=false + filled', () {
      final s = ExtendedAccessibilityEngine.recommend(isOlderUser: true);
      expect(s.colorMotion, isFalse);
      expect(s.iconStyle, IconStyle.filled);
    });

    test('افتراضي → colorMotion=true + outlined', () {
      final s = ExtendedAccessibilityEngine.recommend();
      expect(s.colorMotion, isTrue);
      expect(s.iconStyle, IconStyle.outlined);
    });
  });

  group('ExtendedAccessibilityEngine — affectedElementsCount', () {
    test('كل الإعدادات مطفأة = 0', () {
      expect(
        ExtendedAccessibilityEngine.affectedElementsCount(
          colorMotion: true,
          highContrast: false,
          largeText: false,
          filledIcons: false,
        ),
        0,
      );
    });

    test('كل الإعدادات مفعّلة = 26', () {
      expect(
        ExtendedAccessibilityEngine.affectedElementsCount(
          colorMotion: false,
          highContrast: true,
          largeText: true,
          filledIcons: true,
        ),
        26, // 5 + 3 + 10 + 8
      );
    });

    test('فقط filledIcons = 8', () {
      expect(
        ExtendedAccessibilityEngine.affectedElementsCount(
          colorMotion: true,
          highContrast: false,
          largeText: false,
          filledIcons: true,
        ),
        8,
      );
    });
  });
}
