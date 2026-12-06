import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/dark_theme_tuner.dart';

void main() {
  group('DarkContrastLevel — الأسماء والأوصاف', () {
    test('كل مستوى له label عربي غير فارغ', () {
      for (final l in DarkContrastLevel.values) {
        expect(l.label, isNotEmpty, reason: 'label فارغ: $l');
        expect(l.label.length, greaterThan(3), reason: 'label قصير: $l');
      }
    });

    test('كل مستوى له description عربي غير فارغ', () {
      for (final l in DarkContrastLevel.values) {
        expect(l.description, isNotEmpty, reason: 'description فارغ: $l');
      }
    });

    test('كل مستوى له icon', () {
      for (final l in DarkContrastLevel.values) {
        expect(l.icon, isNotNull);
      }
    });

    test('القيم الثلاث المتوقعة', () {
      expect(DarkContrastLevel.values.length, 3);
      expect(DarkContrastLevel.values, contains(DarkContrastLevel.low));
      expect(DarkContrastLevel.values, contains(DarkContrastLevel.medium));
      expect(DarkContrastLevel.values, contains(DarkContrastLevel.high));
    });
  });

  group('DarkThemeTuner.profileFor — الألوان', () {
    test('مستوى low: خلفية داكنة مائلة للرمادي', () {
      final p = DarkThemeTuner.profileFor(DarkContrastLevel.low);
      expect(p.level, DarkContrastLevel.low);
      // خلفية #0F1A16 — داكنة لكن ليست سوداء نقية.
      expect(p.scaffoldBg, const Color(0xFF0F1A16));
      // نص فاتح #E5EDEA — أبيض مائل للرمادي.
      expect(p.onSurface, const Color(0xFFE5EDEA));
    });

    test('مستوى medium: الخلفية الافتراضية الحالية', () {
      final p = DarkThemeTuner.profileFor(DarkContrastLevel.medium);
      expect(p.scaffoldBg, const Color(0xFF0A1310));
      expect(p.surface, const Color(0xFF142019));
      expect(p.onSurface, const Color(0xFFF0F4F2));
    });

    test('مستوى high: أسود نقي OLED وأبيض نقي', () {
      final p = DarkThemeTuner.profileFor(DarkContrastLevel.high);
      expect(p.scaffoldBg, const Color(0xFF000000)); // أسود نقي.
      expect(p.onSurface, const Color(0xFFFFFFFF)); // أبيض نقي.
    });

    test('كل مستوى له borderAlpha بين 0 و1', () {
      for (final l in DarkContrastLevel.values) {
        final p = DarkThemeTuner.profileFor(l);
        expect(p.borderAlpha, greaterThan(0));
        expect(p.borderAlpha, lessThanOrEqualTo(1));
      }
    });

    test('مستوى high له borderAlpha أعلى من low', () {
      final low = DarkThemeTuner.profileFor(DarkContrastLevel.low);
      final high = DarkThemeTuner.profileFor(DarkContrastLevel.high);
      expect(high.borderAlpha, greaterThan(low.borderAlpha));
    });

    test('الأسطح أفتح من الخلفية في كل مستوى', () {
      for (final l in DarkContrastLevel.values) {
        final p = DarkThemeTuner.profileFor(l);
        final scaffoldLum = _luminance(p.scaffoldBg);
        final surfaceLum = _luminance(p.surface);
        expect(
          surfaceLum,
          greaterThan(scaffoldLum),
          reason: 'السطح يجب أن يكون أفتح من الخلفية: $l',
        );
      }
    });

    test('surfaceContainerHighest أفتح من surface', () {
      for (final l in DarkContrastLevel.values) {
        final p = DarkThemeTuner.profileFor(l);
        expect(
          _luminance(p.surfaceContainerHighest),
          greaterThan(_luminance(p.surface)),
          reason: 'surfaceContainerHighest يجب أن يكون أفتح: $l',
        );
      }
    });
  });

  group('DarkThemeTuner.contrastRatio — WCAG', () {
    test('أسود/أبيض = 21:1 (أعلى تباين)', () {
      final ratio = DarkThemeTuner.contrastRatio(
        const Color(0xFF000000),
        const Color(0xFFFFFFFF),
      );
      expect(ratio, closeTo(21.0, 0.1));
    });

    test('أبيض/أسود = نفس الأسود/أبيض (متماثل)', () {
      final r1 = DarkThemeTuner.contrastRatio(
        const Color(0xFF000000),
        const Color(0xFFFFFFFF),
      );
      final r2 = DarkThemeTuner.contrastRatio(
        const Color(0xFFFFFFFF),
        const Color(0xFF000000),
      );
      expect(r1, closeTo(r2, 0.001));
    });

    test('نفس اللون = 1:1 (لا تباين)', () {
      final ratio = DarkThemeTuner.contrastRatio(
        const Color(0xFF808080),
        const Color(0xFF808080),
      );
      expect(ratio, closeTo(1.0, 0.001));
    });

    test('تباين متدرج: داكن < متوسط < فاتح', () {
      final dark = DarkThemeTuner.contrastRatio(
        const Color(0xFF333333),
        const Color(0xFFFFFFFF),
      );
      final mid = DarkThemeTuner.contrastRatio(
        const Color(0xFF888888),
        const Color(0xFFFFFFFF),
      );
      final light = DarkThemeTuner.contrastRatio(
        const Color(0xFFCCCCCC),
        const Color(0xFFFFFFFF),
      );
      expect(dark, greaterThan(mid));
      expect(mid, greaterThan(light));
    });
  });

  group('DarkThemeTuner — WCAG AA/AAA للمستويات', () {
    test('مستوى medium: نص على خلفية يلبي AA (≥4.5)', () {
      final p = DarkThemeTuner.profileFor(DarkContrastLevel.medium);
      final ratio = DarkThemeTuner.contrastRatio(p.onSurface, p.scaffoldBg);
      expect(
        ratio,
        greaterThanOrEqualTo(4.5),
        reason: 'النص على الخلفية يجب أن يلبي WCAG AA. ratio=$ratio',
      );
    });

    test('مستوى high: نص على خلفية يلبي AAA (≥7)', () {
      final p = DarkThemeTuner.profileFor(DarkContrastLevel.high);
      final ratio = DarkThemeTuner.contrastRatio(p.onSurface, p.scaffoldBg);
      expect(
        ratio,
        greaterThanOrEqualTo(7.0),
        reason: 'النص على الخلفية يجب أن يلبي WCAG AAA. ratio=$ratio',
      );
    });

    test('مستوى low: نص على خلفية يلبي AA للنص الكبير (≥3)', () {
      final p = DarkThemeTuner.profileFor(DarkContrastLevel.low);
      final ratio = DarkThemeTuner.contrastRatio(p.onSurface, p.scaffoldBg);
      expect(
        ratio,
        greaterThanOrEqualTo(3.0),
        reason: 'مستوى low يجب أن يلبي على الأقل AA للنص الكبير. ratio=$ratio',
      );
    });

    test('meetsWcagAa للأسود/الأبيض', () {
      expect(
        DarkThemeTuner.meetsWcagAa(
          const Color(0xFF000000),
          const Color(0xFFFFFFFF),
        ),
        isTrue,
      );
    });

    test('meetsWcagAaa للأسود/الأبيض', () {
      expect(
        DarkThemeTuner.meetsWcagAaa(
          const Color(0xFF000000),
          const Color(0xFFFFFFFF),
        ),
        isTrue,
      );
    });

    test('meetsWcagLargeText للرمادي المتوسط', () {
      // رمادي متوسط على أبيض — تباين ~4.5، يلبي largeText (≥3).
      expect(
        DarkThemeTuner.meetsWcagLargeText(
          const Color(0xFF808080),
          const Color(0xFFFFFFFF),
        ),
        isTrue,
      );
    });

    test('meetsWcagAa يفشل لرمادي فاتح على أبيض', () {
      // رمادي فاتح جداً على أبيض — تباين منخفض.
      expect(
        DarkThemeTuner.meetsWcagAa(
          const Color(0xFFEEEEEE),
          const Color(0xFFFFFFFF),
        ),
        isFalse,
      );
    });
  });

  group('DarkThemeTuner — حتمية', () {
    test('profileFor مرتين تعطي نفس الألوان', () {
      final p1 = DarkThemeTuner.profileFor(DarkContrastLevel.medium);
      final p2 = DarkThemeTuner.profileFor(DarkContrastLevel.medium);
      expect(p1.scaffoldBg, p2.scaffoldBg);
      expect(p1.surface, p2.surface);
      expect(p1.onSurface, p2.onSurface);
    });

    test('contrastRatio حتمي', () {
      final r1 = DarkThemeTuner.contrastRatio(
        const Color(0xFF123456),
        const Color(0xFFABCDEF),
      );
      final r2 = DarkThemeTuner.contrastRatio(
        const Color(0xFF123456),
        const Color(0xFFABCDEF),
      );
      expect(r1, r2);
    });
  });

  group('DarkThemeTuner — سيناريوهات واقعية', () {
    test('كل مستويات الوضع الداكن تلتقي AA على الأقل', () {
      // هذا هو الهدف الأساسي: الوضع الداكن يجب أن يكون مقروءاً.
      for (final l in DarkContrastLevel.values) {
        final p = DarkThemeTuner.profileFor(l);
        final ratio = DarkThemeTuner.contrastRatio(p.onSurface, p.scaffoldBg);
        expect(
          ratio,
          greaterThanOrEqualTo(4.5),
          reason: 'المستوى $l لا يلبي WCAG AA. ratio=$ratio',
        );
      }
    });

    test('onSurfaceVariant أغمق من onSurface', () {
      for (final l in DarkContrastLevel.values) {
        final p = DarkThemeTuner.profileFor(l);
        expect(
          _luminance(p.onSurfaceVariant),
          lessThan(_luminance(p.onSurface)),
          reason: 'onSurfaceVariant يجب أن يكون أغمق: $l',
        );
      }
    });

    test('مستوى high يوفر تباين أعلى من low', () {
      final lowP = DarkThemeTuner.profileFor(DarkContrastLevel.low);
      final highP = DarkThemeTuner.profileFor(DarkContrastLevel.high);
      final lowRatio = DarkThemeTuner.contrastRatio(
        lowP.onSurface,
        lowP.scaffoldBg,
      );
      final highRatio = DarkThemeTuner.contrastRatio(
        highP.onSurface,
        highP.scaffoldBg,
      );
      expect(highRatio, greaterThan(lowRatio));
    });

    test('ألوان النعناعي على الخلفية الداكنة مقروءة', () {
      const mint = Color(0xFF12B886);
      for (final l in DarkContrastLevel.values) {
        final p = DarkThemeTuner.profileFor(l);
        final ratio = DarkThemeTuner.contrastRatio(mint, p.scaffoldBg);
        expect(
          ratio,
          greaterThanOrEqualTo(3.0),
          reason:
              'النعناعي على الخلفية الداكنة يجب أن يلبي largeText: $l. ratio=$ratio',
        );
      }
    });
  });
}

/// luminance بسيط (0..1) للاختبار — ليس WCAG الدقيق، يكفي للمقارنة.
double _luminance(Color c) {
  return (0.299 * c.red + 0.587 * c.green + 0.114 * c.blue) / 255.0;
}
