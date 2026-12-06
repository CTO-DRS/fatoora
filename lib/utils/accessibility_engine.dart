/// محرك تحسينات الوصول (Accessibility) (البند 14 — تحسينات وصول إضافية).
///
/// يوفر:
/// - **أحجام خطوط قابلة للضبط**: 5 مستويات (صغير جداً/صغير/عادي/كبير/
///   كبير جداً) لحجم النص الأساسي. يُحفظ التفضيل بين الجلسات.
/// - **تسميات ScreenReader**: وصف عربي مختصر لكل عنصر تفاعلي لقارئ الشاشة
///   (TalkBack/VoiceOver).
/// - **تباين عالٍ إضافي**: تبديل لتباين أعلى للمستخدمين ضعاف البصر.
/// - **تقليل الحركة**: تبديل لتعطيل الانتقالات والحركات.
///
/// نقي بلا Flutter — قابل للاختبار بمعزل عن الواجهة.
library;

import 'package:flutter/widgets.dart' show TextScaler;

/// مستوى حجم الخط.
enum FontSizeLevel {
  /// صغير جداً (0.85x).
  extraSmall,

  /// صغير (0.92x).
  small,

  /// عادي (1.0x — افتراضي).
  normal,

  /// كبير (1.15x).
  large,

  /// كبير جداً (1.3x).
  extraLarge,
}

extension FontSizeLevelX on FontSizeLevel {
  /// معامل التكبير (1.0 = عادي).
  double get scale => switch (this) {
    FontSizeLevel.extraSmall => 0.85,
    FontSizeLevel.small => 0.92,
    FontSizeLevel.normal => 1.0,
    FontSizeLevel.large => 1.15,
    FontSizeLevel.extraLarge => 1.3,
  };

  /// الاسم العربي للعرض.
  String get label => switch (this) {
    FontSizeLevel.extraSmall => 'صغير جداً',
    FontSizeLevel.small => 'صغير',
    FontSizeLevel.normal => 'عادي',
    FontSizeLevel.large => 'كبير',
    FontSizeLevel.extraLarge => 'كبير جداً',
  };

  /// وصف عربي مختصر.
  String get description => switch (this) {
    FontSizeLevel.extraSmall => 'للمحتوى الكثيف والمساحات الصغيرة.',
    FontSizeLevel.small => 'أصغر قليلاً من العادي.',
    FontSizeLevel.normal => 'الحجم الافتراضي — مناسب لمعظم المستخدمين.',
    FontSizeLevel.large => 'أكبر للقراءة المريحة.',
    FontSizeLevel.extraLarge => 'أكبر حجم لضعاف البصر.',
  };

  /// أيقونة ممثلة.
  String get iconKey => switch (this) {
    FontSizeLevel.extraSmall => 'text_fields_small',
    FontSizeLevel.small => 'text_fields',
    FontSizeLevel.normal => 'text_fields',
    FontSizeLevel.large => 'text_fields',
    FontSizeLevel.extraLarge => 'text_fields_large',
  };
}

/// إعدادات الوصول الكاملة.
class AccessibilitySettings {
  const AccessibilitySettings({
    required this.fontSizeLevel,
    required this.highContrast,
    required this.reduceMotion,
    required this.screenReaderLabels,
  });

  final FontSizeLevel fontSizeLevel;
  final bool highContrast;
  final bool reduceMotion;
  final bool screenReaderLabels;

  /// الإعدادات الافتراضية.
  static const AccessibilitySettings defaults = AccessibilitySettings(
    fontSizeLevel: FontSizeLevel.normal,
    highContrast: false,
    reduceMotion: false,
    screenReaderLabels: true,
  );

  /// مقياس الخط كـ TextScaler لتطبيقه على MediaQuery.
  TextScaler get textScaler => TextScaler.linear(scale);

  /// معامل تكبير الخط.
  double get scale => fontSizeLevel.scale;

  /// هل حجم الخط أكبر من العادي؟
  bool get isLargeText =>
      fontSizeLevel == FontSizeLevel.large ||
      fontSizeLevel == FontSizeLevel.extraLarge;

  /// نسخة معدّلة.
  AccessibilitySettings copyWith({
    FontSizeLevel? fontSizeLevel,
    bool? highContrast,
    bool? reduceMotion,
    bool? screenReaderLabels,
  }) {
    return AccessibilitySettings(
      fontSizeLevel: fontSizeLevel ?? this.fontSizeLevel,
      highContrast: highContrast ?? this.highContrast,
      reduceMotion: reduceMotion ?? this.reduceMotion,
      screenReaderLabels: screenReaderLabels ?? this.screenReaderLabels,
    );
  }
}

/// محرك تحسينات الوصول (نقي، قابل للاختبار).
class AccessibilityEngine {
  AccessibilityEngine._();

  /// يبني تسمية قارئ الشاشة لعنصر تفاعلي.
  ///
  /// [label] النص الأساسي. [action] الإجراء (مثل "فتح"، "حفظ").
  /// [hint] تلميح إضافي. يعود تسمية كاملة لقارئ الشاشة.
  static String buildScreenReaderLabel({
    required String label,
    String? action,
    String? hint,
  }) {
    final parts = <String>[label];
    if (action != null && action.isNotEmpty) {
      parts.add('، $action');
    }
    if (hint != null && hint.isNotEmpty) {
      parts.add('. $hint');
    }
    return parts.join();
  }

  /// يبني تسمية لزر بأيقونة فقط (بلا نص مرئي).
  static String buildIconButtonLabel({
    required String action,
    String? context,
  }) {
    if (context != null && context.isNotEmpty) {
      return '$action — $context';
    }
    return action;
  }

  /// يبني تسمية لبطاقة بمعلومات.
  static String buildCardLabel({
    required String title,
    String? subtitle,
    String? amount,
  }) {
    final parts = <String>[title];
    if (subtitle != null && subtitle.isNotEmpty) {
      parts.add(subtitle);
    }
    if (amount != null && amount.isNotEmpty) {
      parts.add(amount);
    }
    return parts.join('، ');
  }

  /// يحسب معامل تكبير الخط لمستوى معين.
  static double scaleFor(FontSizeLevel level) => level.scale;

  /// هل المستوى يتطلب تكبير إضافي للعناصر التفاعلية؟
  static bool needsLargerTouchTargets(FontSizeLevel level) =>
      level == FontSizeLevel.large || level == FontSizeLevel.extraLarge;

  /// حجم اللمس الموصى به (dp) لمستوى معين.
  static double touchTargetSize(FontSizeLevel level) {
    if (level == FontSizeLevel.extraLarge) return 56; // أكبر من الافتراضي 48.
    if (level == FontSizeLevel.large) return 52;
    return 48; // معيار Material.
  }

  /// معامل تكبير الأيقونات لمستوى معين.
  static double iconScaleFor(FontSizeLevel level) {
    switch (level) {
      case FontSizeLevel.extraSmall:
        return 0.9;
      case FontSizeLevel.small:
        return 0.95;
      case FontSizeLevel.normal:
        return 1.0;
      case FontSizeLevel.large:
        return 1.1;
      case FontSizeLevel.extraLarge:
        return 1.25;
    }
  }

  /// مدة الانتقال المناسبة (تقليل الحركة يُسرّع أو يلغي).
  static Duration transitionDuration({
    required bool reduceMotion,
    Duration normal = const Duration(milliseconds: 300),
  }) {
    if (reduceMotion) return Duration.zero;
    return normal;
  }

  /// هل يجب تعطيل الحركات التزيينية؟
  static bool disableDecorativeAnimations(bool reduceMotion) => reduceMotion;

  /// يبني توصية وصول ذكية بناءً على المنصة والعمر.
  ///
  /// [isDesktop] جهاز مكتبي؟ [isOlderUser] مستخدم كبير في السن؟
  static AccessibilitySettings recommend({
    bool isDesktop = false,
    bool isOlderUser = false,
  }) {
    if (isOlderUser) {
      return const AccessibilitySettings(
        fontSizeLevel: FontSizeLevel.large,
        highContrast: true,
        reduceMotion: true,
        screenReaderLabels: true,
      );
    }
    if (isDesktop) {
      // الأجهزة المكتبية غالباً بشاشات أكبر — حجم عادي كافٍ.
      return AccessibilitySettings.defaults;
    }
    return AccessibilitySettings.defaults;
  }
}
