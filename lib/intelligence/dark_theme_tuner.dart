/// محرك ضبط الوضع الداكن للتباين وإجهاد العين (البند 14 — تحسينات عالمية).
///
/// يوفر مستويات تباین قابلة للضبط (منخفض/متوسط/عالي) للوضع الداكن، مع
/// ألوان سطح محسّنة تحترم إرشادات WCAG:
/// - **منخفض**: تباين مريح للإضاءة المنخفضة (يقلل إجهاد العين).
/// - **متوسط** (افتراضي): توازن بين التباين والراحة.
/// - **عالٍ**: تباين صريح للقراءة في ظروف صعبة أو ضعف بصر.
///
/// المستويات تؤثر على:
/// - خلفية الشاشة (أسود نقي للمستوى العالي لتوفير OLED).
/// - لون السطح (البطاقات).
/// - لون النص على السطح (أبيض نقي للمستوى العالي).
/// - شفافية الحدود.
///
/// نقي بلا Flutter — قابل للاختبار بمعزل عن الواجهة.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

/// مستوى تباين الوضع الداكن.
enum DarkContrastLevel {
  /// تباين منخفض — مريح للإضاءة المنخفضة، يقلل إجهاد العين.
  low,

  /// تباين متوسط — توازن (الافتراضي).
  medium,

  /// تباين عالٍ — صريح للقراءة في ظروف صعبة أو ضعف بصر.
  high,
}

extension DarkContrastLevelX on DarkContrastLevel {
  /// الاسم العربي للعرض.
  String get label => switch (this) {
    DarkContrastLevel.low => 'منخفض (مريح)',
    DarkContrastLevel.medium => 'متوسط (افتراضي)',
    DarkContrastLevel.high => 'عالٍ (صريح)',
  };

  /// وصف عربي مختصر للعرض.
  String get description => switch (this) {
    DarkContrastLevel.low =>
      'خلفية داكنة مائلة للرمادي، نص فاتح — '
          'يقلل إجهاد العين في الإضاءة المنخفضة.',
    DarkContrastLevel.medium =>
      'خلفية داكنة متوازنة، نص فاتح واضح — '
          'الأنسب للاستخدام العام.',
    DarkContrastLevel.high =>
      'خلفية سوداء نقية، نص أبيض نقي — '
          'أعلى تباين للقراءة في ظروف صعبة أو ضعف بصر.',
  };

  /// أيقونة ممثلة للعرض.
  IconData get icon => switch (this) {
    DarkContrastLevel.low => Icons.nights_stay_rounded,
    DarkContrastLevel.medium => Icons.dark_mode_rounded,
    DarkContrastLevel.high => Icons.contrast_rounded,
  };
}

/// إعدادات الوضع الداكن لمستوى تباين معين.
class DarkThemeProfile {
  const DarkThemeProfile({
    required this.level,
    required this.scaffoldBg,
    required this.surface,
    required this.surfaceContainerHighest,
    required this.onSurface,
    required this.onSurfaceVariant,
    required this.outlineVariant,
    required this.borderAlpha,
  });

  /// المستوى المرتبط بهذا الملف.
  final DarkContrastLevel level;

  /// خلفية الشاشة الرئيسية.
  final Color scaffoldBg;

  /// لون سطح البطاقات.
  final Color surface;

  /// لون أعلى سطح (للخلفيات المتراكبة).
  final Color surfaceContainerHighest;

  /// لون النص على السطح.
  final Color onSurface;

  /// لون النص الثانوي على السطح.
  final Color onSurfaceVariant;

  /// لون الحدود.
  final Color outlineVariant;

  /// شفافية الحدود (0..1) — تُطبّق على outlineVariant.
  final double borderAlpha;
}

/// محرك ضبط الوضع الداكن (نقي، قابل للاختبار).
class DarkThemeTuner {
  DarkThemeTuner._();

  /// يعيد إعدادات الوضع الداكن لمستوى تباين معين.
  ///
  /// الألوان محسّنة لكل مستوى:
  /// - **low**: خلفية `#0F1A16` (رمادي مخضر داكن)، سطح `#1A2620`،
  ///   نص `#E5EDEA` (أبيض مائل للرمادي).
  /// - **medium** (افتراضي): خلفية `#0A1310` (الحالي)، سطح `#142019`،
  ///   نص `#F0F4F2`.
  /// - **high**: خلفية `#000000` (أسود نقي OLED)، سطح `#1A1A1A`،
  ///   نص `#FFFFFF` (أبيض نقي).
  static DarkThemeProfile profileFor(DarkContrastLevel level) {
    switch (level) {
      case DarkContrastLevel.low:
        return const DarkThemeProfile(
          level: DarkContrastLevel.low,
          scaffoldBg: Color(0xFF0F1A16),
          surface: Color(0xFF1A2620),
          surfaceContainerHighest: Color(0xFF243029),
          onSurface: Color(0xFFE5EDEA),
          onSurfaceVariant: Color(0xFFA8B5B0),
          outlineVariant: Color(0xFF3A4A43),
          borderAlpha: 0.6,
        );
      case DarkContrastLevel.medium:
        return const DarkThemeProfile(
          level: DarkContrastLevel.medium,
          scaffoldBg: Color(0xFF0A1310),
          surface: Color(0xFF142019),
          surfaceContainerHighest: Color(0xFF1E2B26),
          onSurface: Color(0xFFF0F4F2),
          onSurfaceVariant: Color(0xFF9CA8A3),
          outlineVariant: Color(0xFF2A3A33),
          borderAlpha: 0.6,
        );
      case DarkContrastLevel.high:
        return const DarkThemeProfile(
          level: DarkContrastLevel.high,
          scaffoldBg: Color(0xFF000000),
          surface: Color(0xFF1A1A1A),
          surfaceContainerHighest: Color(0xFF2A2A2A),
          onSurface: Color(0xFFFFFFFF),
          onSurfaceVariant: Color(0xFFCCCCCC),
          outlineVariant: Color(0xFF444444),
          borderAlpha: 0.8,
        );
    }
  }

  /// يحسب نسبة التباين بين لونين (WCAG 2.1).
  ///
  /// يعود رقم 1..21. للنص العادي يجب أن يكون ≥ 4.5، وللكبير ≥ 3.
  static double contrastRatio(Color a, Color b) {
    final l1 = _relativeLuminance(a);
    final l2 = _relativeLuminance(b);
    final lighter = l1 > l2 ? l1 : l2;
    final darker = l1 > l2 ? l2 : l1;
    return (lighter + 0.05) / (darker + 0.05);
  }

  /// luminescence النسبية (WCAG 2.1).
  static double _relativeLuminance(Color c) {
    double channel(int v) {
      final s = v / 255.0;
      return s <= 0.03928
          ? s / 12.92
          : math.pow((s + 0.055) / 1.055, 2.4).toDouble();
    }

    return 0.2126 * channel(c.red) +
        0.7152 * channel(c.green) +
        0.0722 * channel(c.blue);
  }

  /// هل التباين بين لونين يلبي WCAG AA للنص العادي (≥ 4.5:1)؟
  static bool meetsWcagAa(Color foreground, Color background) {
    return contrastRatio(foreground, background) >= 4.5;
  }

  /// هل التباين بين لونين يلبي WCAG AAA للنص العادي (≥ 7:1)؟
  static bool meetsWcagAaa(Color foreground, Color background) {
    return contrastRatio(foreground, background) >= 7.0;
  }

  /// هل التباين بين لونين يلبي WCAG AA للنص الكبير (≥ 3:1)؟
  static bool meetsWcagLargeText(Color foreground, Color background) {
    return contrastRatio(foreground, background) >= 3.0;
  }
}
