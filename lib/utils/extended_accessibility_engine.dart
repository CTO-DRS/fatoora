/// توسيع إعدادات الوصول: حركة لونية + تبديل أيقونات (البند 14).
///
/// يوفر:
/// - **حركة لونية (Color Motion)**: تبديل لتعطيل/تفعيل التدرجات اللونية
///   والحركات التزيينية (منفصل عن تقليل الحركة العام).
/// - **تبديل أيقونات**: خيار لاستخدام أيقونات أبسط (معبأة بدلاً من خارجية)
///   للمستخدمين الذين يفضلون واجهة أبسط.
///
/// نقي بلا Flutter للعرض، قابل للاختبار.
library;

import 'package:flutter/widgets.dart' show TextScaler;

import 'accessibility_engine.dart';

/// نمط الأيقونات.
enum IconStyle {
  /// خارجية (Outlined) — الافتراضي.
  outlined,

  /// معبأة (Filled) — أبسط وأكثر وضوحاً.
  filled,
}

extension IconStyleX on IconStyle {
  String get label => switch (this) {
    IconStyle.outlined => 'خارجية (افتراضي)',
    IconStyle.filled => 'معبأة (أبسط)',
  };

  String get description => switch (this) {
    IconStyle.outlined => 'أيقونات خارجية أنيقة — الافتراضي.',
    IconStyle.filled => 'أيقونات معبأة أوضح — لضعاف البصر أو الواجهة البسيطة.',
  };
}

/// إعدادات الوصول الموسّعة.
class ExtendedAccessibilitySettings {
  const ExtendedAccessibilitySettings({
    required this.base,
    required this.colorMotion,
    required this.iconStyle,
  });

  final AccessibilitySettings base;
  final bool colorMotion;
  final IconStyle iconStyle;

  /// الإعدادات الافتراضية.
  static const ExtendedAccessibilitySettings defaults =
      ExtendedAccessibilitySettings(
        base: AccessibilitySettings.defaults,
        colorMotion: true,
        iconStyle: IconStyle.outlined,
      );

  /// هل الحركة اللونية مفعّلة؟
  bool get hasColorMotion => colorMotion;

  /// هل الأيقونات معبأة؟
  bool get useFilledIcons => iconStyle == IconStyle.filled;

  TextScaler get textScaler => base.textScaler;
  double get scale => base.scale;
  bool get isLargeText => base.isLargeText;
  bool get highContrast => base.highContrast;
  bool get reduceMotion => base.reduceMotion;
  bool get screenReaderLabels => base.screenReaderLabels;

  ExtendedAccessibilitySettings copyWith({
    AccessibilitySettings? base,
    bool? colorMotion,
    IconStyle? iconStyle,
  }) {
    return ExtendedAccessibilitySettings(
      base: base ?? this.base,
      colorMotion: colorMotion ?? this.colorMotion,
      iconStyle: iconStyle ?? this.iconStyle,
    );
  }
}

/// محرك إعدادات الوصول الموسّعة (نقي، قابل للاختبار).
class ExtendedAccessibilityEngine {
  ExtendedAccessibilityEngine._();

  /// هل يجب تعطيل التدرجات اللونية؟
  static bool disableGradients({
    required bool colorMotion,
    required bool reduceMotion,
  }) {
    return !colorMotion || reduceMotion;
  }

  /// هل يجب تعطيل الرسوم المتحركة للأيقونات؟
  static bool disableIconAnimations({
    required bool reduceMotion,
    required bool colorMotion,
  }) {
    return reduceMotion || !colorMotion;
  }

  /// يبني توصية موسّعة بناءً على المنصة والعمر.
  static ExtendedAccessibilitySettings recommend({
    bool isDesktop = false,
    bool isOlderUser = false,
  }) {
    final base = AccessibilityEngine.recommend(
      isDesktop: isDesktop,
      isOlderUser: isOlderUser,
    );
    if (isOlderUser) {
      return ExtendedAccessibilitySettings(
        base: base,
        colorMotion: false,
        iconStyle: IconStyle.filled,
      );
    }
    return ExtendedAccessibilitySettings.defaults;
  }

  /// يحسب عدد العناصر التفاعلية المتأثرة بإعدادات الوصول.
  static int affectedElementsCount({
    required bool colorMotion,
    required bool highContrast,
    required bool largeText,
    required bool filledIcons,
  }) {
    var count = 0;
    if (!colorMotion) count += 5; // تدرجات.
    if (highContrast) count += 3; // حدود.
    if (largeText) count += 10; // نصوص.
    if (filledIcons) count += 8; // أيقونات.
    return count;
  }
}
