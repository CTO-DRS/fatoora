import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/utils/accessibility_engine.dart';

void main() {
  group('FontSizeLevel — scale و labels', () {
    test('كل مستوى له scale', () {
      expect(FontSizeLevel.extraSmall.scale, 0.85);
      expect(FontSizeLevel.small.scale, 0.92);
      expect(FontSizeLevel.normal.scale, 1.0);
      expect(FontSizeLevel.large.scale, 1.15);
      expect(FontSizeLevel.extraLarge.scale, 1.3);
    });

    test('كل مستوى له label عربي', () {
      for (final l in FontSizeLevel.values) {
        expect(l.label, isNotEmpty, reason: 'label فارغ: $l');
      }
    });

    test('كل مستوى له description', () {
      for (final l in FontSizeLevel.values) {
        expect(l.description, isNotEmpty, reason: 'description فارغ: $l');
      }
    });

    test('ترتيب scale تصاعدي', () {
      final scales = FontSizeLevel.values.map((l) => l.scale).toList();
      for (var i = 1; i < scales.length; i++) {
        expect(
          scales[i],
          greaterThan(scales[i - 1]),
          reason: 'الترتيب غير تصاعدي عند $i',
        );
      }
    });
  });

  group('AccessibilitySettings — defaults', () {
    test('الإعدادات الافتراضية', () {
      const s = AccessibilitySettings.defaults;
      expect(s.fontSizeLevel, FontSizeLevel.normal);
      expect(s.highContrast, isFalse);
      expect(s.reduceMotion, isFalse);
      expect(s.screenReaderLabels, isTrue);
    });

    test('scale = 1.0 للإعدادات الافتراضية', () {
      expect(AccessibilitySettings.defaults.scale, 1.0);
    });

    test('isLargeText = false للإعدادات الافتراضية', () {
      expect(AccessibilitySettings.defaults.isLargeText, isFalse);
    });

    test('isLargeText = true للكبير والكبير جداً', () {
      const large = AccessibilitySettings(
        fontSizeLevel: FontSizeLevel.large,
        highContrast: false,
        reduceMotion: false,
        screenReaderLabels: true,
      );
      const extraLarge = AccessibilitySettings(
        fontSizeLevel: FontSizeLevel.extraLarge,
        highContrast: false,
        reduceMotion: false,
        screenReaderLabels: true,
      );
      expect(large.isLargeText, isTrue);
      expect(extraLarge.isLargeText, isTrue);
    });

    test('copyWith يعدّل القيم', () {
      const s = AccessibilitySettings.defaults;
      final modified = s.copyWith(
        fontSizeLevel: FontSizeLevel.large,
        highContrast: true,
      );
      expect(modified.fontSizeLevel, FontSizeLevel.large);
      expect(modified.highContrast, isTrue);
      expect(modified.reduceMotion, isFalse); // غير معدّل.
      expect(modified.screenReaderLabels, isTrue); // غير معدّل.
    });
  });

  group('AccessibilityEngine — buildScreenReaderLabel', () {
    test('تسمية بسيطة', () {
      final label = AccessibilityEngine.buildScreenReaderLabel(
        label: 'فاتورة جديدة',
      );
      expect(label, 'فاتورة جديدة');
    });

    test('تسمية بإجراء', () {
      final label = AccessibilityEngine.buildScreenReaderLabel(
        label: 'فاتورة',
        action: 'فتح',
      );
      expect(label, contains('فاتورة'));
      expect(label, contains('فتح'));
    });

    test('تسمية بتلميح', () {
      final label = AccessibilityEngine.buildScreenReaderLabel(
        label: 'حفظ',
        hint: 'يحفظ الفاتورة الحالية',
      );
      expect(label, contains('حفظ'));
      expect(label, contains('يحفظ'));
    });

    test('تسمية كاملة', () {
      final label = AccessibilityEngine.buildScreenReaderLabel(
        label: 'زر',
        action: 'حفظ',
        hint: 'يحفظ البيانات',
      );
      expect(label, contains('زر'));
      expect(label, contains('حفظ'));
      expect(label, contains('يحفظ'));
    });

    test('تسمية فارغة تعود فارغة', () {
      final label = AccessibilityEngine.buildScreenReaderLabel(label: '');
      expect(label, isEmpty);
    });
  });

  group('AccessibilityEngine — buildIconButtonLabel', () {
    test('إجراء فقط', () {
      final label = AccessibilityEngine.buildIconButtonLabel(action: 'حذف');
      expect(label, 'حذف');
    });

    test('إجراء مع سياق', () {
      final label = AccessibilityEngine.buildIconButtonLabel(
        action: 'حذف',
        context: 'الصنف الأول',
      );
      expect(label, contains('حذف'));
      expect(label, contains('الصنف الأول'));
    });
  });

  group('AccessibilityEngine — buildCardLabel', () {
    test('عنوان فقط', () {
      final label = AccessibilityEngine.buildCardLabel(title: 'فاتورة');
      expect(label, 'فاتورة');
    });

    test('عنوان مع وصف', () {
      final label = AccessibilityEngine.buildCardLabel(
        title: 'فاتورة',
        subtitle: 'FTR-0001',
      );
      expect(label, contains('فاتورة'));
      expect(label, contains('FTR-0001'));
    });

    test('عنوان مع مبلغ', () {
      final label = AccessibilityEngine.buildCardLabel(
        title: 'فاتورة',
        amount: '115 ر.س',
      );
      expect(label, contains('115'));
    });
  });

  group('AccessibilityEngine — scale و touch targets', () {
    test('scaleFor يطابق level.scale', () {
      for (final l in FontSizeLevel.values) {
        expect(AccessibilityEngine.scaleFor(l), l.scale);
      }
    });

    test('needsLargerTouchTargets للكبير والكبير جداً', () {
      expect(
        AccessibilityEngine.needsLargerTouchTargets(FontSizeLevel.normal),
        isFalse,
      );
      expect(
        AccessibilityEngine.needsLargerTouchTargets(FontSizeLevel.large),
        isTrue,
      );
      expect(
        AccessibilityEngine.needsLargerTouchTargets(FontSizeLevel.extraLarge),
        isTrue,
      );
    });

    test('touchTargetSize يزيد مع حجم الخط', () {
      final small = AccessibilityEngine.touchTargetSize(FontSizeLevel.normal);
      final large = AccessibilityEngine.touchTargetSize(FontSizeLevel.large);
      final extraLarge = AccessibilityEngine.touchTargetSize(
        FontSizeLevel.extraLarge,
      );
      expect(large, greaterThan(small));
      expect(extraLarge, greaterThan(large));
    });

    test('touchTargetSize = 48 للعادي (معيار Material)', () {
      expect(AccessibilityEngine.touchTargetSize(FontSizeLevel.normal), 48);
    });
  });

  group('AccessibilityEngine — iconScaleFor', () {
    test('iconScaleFor = 1.0 للعادي', () {
      expect(AccessibilityEngine.iconScaleFor(FontSizeLevel.normal), 1.0);
    });

    test('iconScaleFor يزيد مع حجم الخط', () {
      final normal = AccessibilityEngine.iconScaleFor(FontSizeLevel.normal);
      final large = AccessibilityEngine.iconScaleFor(FontSizeLevel.large);
      final extraLarge = AccessibilityEngine.iconScaleFor(
        FontSizeLevel.extraLarge,
      );
      expect(large, greaterThan(normal));
      expect(extraLarge, greaterThan(large));
    });

    test('iconScaleFor يقل للصغير', () {
      final normal = AccessibilityEngine.iconScaleFor(FontSizeLevel.normal);
      final small = AccessibilityEngine.iconScaleFor(FontSizeLevel.small);
      expect(small, lessThan(normal));
    });
  });

  group('AccessibilityEngine — transitionDuration', () {
    test('مدة عادية بدون تقليل الحركة', () {
      const normal = Duration(milliseconds: 300);
      final d = AccessibilityEngine.transitionDuration(
        reduceMotion: false,
        normal: normal,
      );
      expect(d, normal);
    });

    test('مدة صفر مع تقليل الحركة', () {
      final d = AccessibilityEngine.transitionDuration(
        reduceMotion: true,
        normal: const Duration(milliseconds: 300),
      );
      expect(d, Duration.zero);
    });
  });

  group('AccessibilityEngine — disableDecorativeAnimations', () {
    test('true عند تقليل الحركة', () {
      expect(AccessibilityEngine.disableDecorativeAnimations(true), isTrue);
    });

    test('false بدون تقليل الحركة', () {
      expect(AccessibilityEngine.disableDecorativeAnimations(false), isFalse);
    });
  });

  group('AccessibilityEngine — recommend', () {
    test('مستخدم كبير في السن → خط كبير + تباين عالٍ + تقليل حركة', () {
      final s = AccessibilityEngine.recommend(isOlderUser: true);
      expect(s.fontSizeLevel, FontSizeLevel.large);
      expect(s.highContrast, isTrue);
      expect(s.reduceMotion, isTrue);
    });

    test('جهاز مكتبي → افتراضي', () {
      final s = AccessibilityEngine.recommend(isDesktop: true);
      expect(s.fontSizeLevel, FontSizeLevel.normal);
    });

    test('افتراضي → عادي', () {
      final s = AccessibilityEngine.recommend();
      expect(s.fontSizeLevel, FontSizeLevel.normal);
    });
  });
}
