import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/utils/platform_detector.dart';

void main() {
  group('PlatformDetector — platformLabelFor', () {
    test('Android', () {
      expect(
        PlatformDetector.platformLabelFor(TargetPlatform.android),
        'Android',
      );
    });
    test('iOS', () {
      expect(PlatformDetector.platformLabelFor(TargetPlatform.iOS), 'iOS');
    });
    test('Windows', () {
      expect(
        PlatformDetector.platformLabelFor(TargetPlatform.windows),
        'Windows',
      );
    });
    test('Linux', () {
      expect(PlatformDetector.platformLabelFor(TargetPlatform.linux), 'Linux');
    });
    test('macOS', () {
      expect(PlatformDetector.platformLabelFor(TargetPlatform.macOS), 'macOS');
    });
    test('Fuchsia', () {
      expect(
        PlatformDetector.platformLabelFor(TargetPlatform.fuchsia),
        'Fuchsia',
      );
    });
  });

  group('PlatformDetector — isDesktopFor', () {
    test('Windows = true', () {
      expect(PlatformDetector.isDesktopFor(TargetPlatform.windows), isTrue);
    });
    test('Linux = true', () {
      expect(PlatformDetector.isDesktopFor(TargetPlatform.linux), isTrue);
    });
    test('macOS = true', () {
      expect(PlatformDetector.isDesktopFor(TargetPlatform.macOS), isTrue);
    });
    test('Android = false', () {
      expect(PlatformDetector.isDesktopFor(TargetPlatform.android), isFalse);
    });
    test('iOS = false', () {
      expect(PlatformDetector.isDesktopFor(TargetPlatform.iOS), isFalse);
    });
  });

  group('PlatformDetector — isMobileFor', () {
    test('Android = true', () {
      expect(PlatformDetector.isMobileFor(TargetPlatform.android), isTrue);
    });
    test('iOS = true', () {
      expect(PlatformDetector.isMobileFor(TargetPlatform.iOS), isTrue);
    });
    test('Windows = false', () {
      expect(PlatformDetector.isMobileFor(TargetPlatform.windows), isFalse);
    });
    test('Linux = false', () {
      expect(PlatformDetector.isMobileFor(TargetPlatform.linux), isFalse);
    });
  });

  group('PlatformDetector — usesFfiFor', () {
    test('Windows = true', () {
      expect(PlatformDetector.usesFfiFor(TargetPlatform.windows), isTrue);
    });
    test('Linux = true', () {
      expect(PlatformDetector.usesFfiFor(TargetPlatform.linux), isTrue);
    });
    test('macOS = true', () {
      expect(PlatformDetector.usesFfiFor(TargetPlatform.macOS), isTrue);
    });
    test('Android = false', () {
      expect(PlatformDetector.usesFfiFor(TargetPlatform.android), isFalse);
    });
    test('iOS = false', () {
      expect(PlatformDetector.usesFfiFor(TargetPlatform.iOS), isFalse);
    });
  });

  group('PlatformDetector — supportsCameraFor', () {
    test('Android = true', () {
      expect(
        PlatformDetector.supportsCameraFor(TargetPlatform.android),
        isTrue,
      );
    });
    test('iOS = true', () {
      expect(PlatformDetector.supportsCameraFor(TargetPlatform.iOS), isTrue);
    });
    test('Windows = false', () {
      expect(
        PlatformDetector.supportsCameraFor(TargetPlatform.windows),
        isFalse,
      );
    });
    test('Linux = false', () {
      expect(PlatformDetector.supportsCameraFor(TargetPlatform.linux), isFalse);
    });
    test('macOS = false', () {
      expect(PlatformDetector.supportsCameraFor(TargetPlatform.macOS), isFalse);
    });
  });

  group('PlatformDetector — supportsBiometricsFor', () {
    test('Android = true', () {
      expect(
        PlatformDetector.supportsBiometricsFor(TargetPlatform.android),
        isTrue,
      );
    });
    test('iOS = true', () {
      expect(
        PlatformDetector.supportsBiometricsFor(TargetPlatform.iOS),
        isTrue,
      );
    });
    test('Windows = true (Windows Hello)', () {
      expect(
        PlatformDetector.supportsBiometricsFor(TargetPlatform.windows),
        isTrue,
      );
    });
    test('macOS = true (Touch ID)', () {
      expect(
        PlatformDetector.supportsBiometricsFor(TargetPlatform.macOS),
        isTrue,
      );
    });
    test('Linux = false', () {
      expect(
        PlatformDetector.supportsBiometricsFor(TargetPlatform.linux),
        isFalse,
      );
    });
  });

  group('PlatformDetector — getters على المنصة الحالية', () {
    test('currentPlatform يطابق إحدى قيم enum', () {
      expect(PlatformDetector.currentPlatform, isA<TargetPlatform>());
    });
    test('platformLabel غير فارغ', () {
      expect(PlatformDetector.platformLabel, isNotEmpty);
    });
    test('isDesktop XOR isMobile صحيح (لا تداخل)', () {
      // كل منصة إما مكتبية أو محمولة (أو fuchsia).
      if (PlatformDetector.isDesktop) {
        expect(PlatformDetector.isMobile, isFalse);
      } else if (PlatformDetector.isMobile) {
        expect(PlatformDetector.isDesktop, isFalse);
      }
    });
    test('usesFfi = isDesktop', () {
      expect(PlatformDetector.usesFfi, PlatformDetector.isDesktop);
    });
    test('supportsShare دائماً true', () {
      expect(PlatformDetector.supportsShare, isTrue);
    });
  });
}
