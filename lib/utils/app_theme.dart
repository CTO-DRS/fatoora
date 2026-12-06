import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../intelligence/dark_theme_tuner.dart';
import 'app_fonts.dart';

/// ثيم التطبيق 2.0: هوية «الأخضر المالي» — زمرد عميق (#059669)
/// بلمسات ذهبية (#B7791F)، مظهر Material 3 عصري بزوايا ناعمة،
/// وضع فاتح ووضع داكن كاملان، وخط Noto Sans Arabic للواجهة.
class AppTheme {
  AppTheme._();

  // ---------- ألوان الهوية ----------

  /// اللون الأساسي: زمرد مالي داكن يحقق تبايناً مناسباً مع النص الأبيض.
  static const Color primary = Color(0xFF047857);

  /// أخضر داكن للنصوص التوكيدية.
  static const Color deepGreen = Color(0xFF064E3B);

  /// الذهبي المالي (لمسات ثانوية: أوسمة، تفاصيل دقيقة).
  static const Color gold = Color(0xFFB7791F);

  /// ذهبي فاتح لخلفيات الوسوم.
  static const Color goldSoft = Color(0xFFF6E8C8);

  /// خلفية الشاشة الفاتحة (رمادي مخضر هادئ).
  static const Color scaffoldBg = Color(0xFFF4F7F6);

  /// خلفية الشاشة الداكنة.
  static const Color scaffoldDark = Color(0xFF0A1310);

  /// لون الحدود الفاتح.
  static const Color borderColor = Color(0xFFDCE7E3);

  /// تدرج البطاقات الرئيسية (زمردي).
  static const LinearGradient primaryGradient = LinearGradient(
    begin: Alignment.topRight,
    end: Alignment.bottomLeft,
    colors: [Color(0xFF047857), Color(0xFF047857), Color(0xFF065F46)],
  );

  /// تدرج ذهبي خفيف (أوسمة وتفاصيل).
  static const LinearGradient goldGradient = LinearGradient(
    begin: Alignment.topRight,
    end: Alignment.bottomLeft,
    colors: [Color(0xFFD9A441), Color(0xFFB7791F)],
  );

  /// ظل البطاقات الناعم.
  static List<BoxShadow> softShadow({
    Color color = primary,
    double alpha = 0.14,
  }) => [
    BoxShadow(
      color: color.withValues(alpha: alpha),
      blurRadius: 18,
      offset: const Offset(0, 6),
    ),
  ];

  // ---------- مقاسات ومسافات موحدة ----------
  static const double rSm = 12;
  static const double rMd = 16;
  static const double rLg = 20;
  static const double rXl = 26;

  // ---------- الثيمات ----------

  static ThemeData get light {
    final scheme = ColorScheme.fromSeed(
      seedColor: primary,
      primary: primary,
      secondary: gold,
    );
    return _base(scheme, Brightness.light);
  }

  /// الوضع الليلي الافتراضي (متوسط التباين) — توافق خلفي كـ getter.
  static ThemeData get dark => darkWith(null);

  /// الوضع الليلي بمستوى تباين مخصص.
  ///
  /// [profile] اختياري لضبط مستوى التباين (منخفض/متوسط/عالي). إن لم
  /// يُمرَّ، يستخدم المتوسط (الافتراضي التاريخي).
  /// [highContrast] اختياري لتفعيل تباين أعلى (حدود أقوى + نص أوضح).
  static ThemeData darkWith(
    DarkThemeProfile? profile, {
    bool highContrast = false,
  }) {
    final p = profile ?? DarkThemeTuner.profileFor(DarkContrastLevel.medium);
    final scheme = ColorScheme.fromSeed(
      seedColor: primary,
      brightness: Brightness.dark,
      primary: const Color(0xFF34D399),
      secondary: const Color(0xFFE3B65A),
      surface: p.surface,
      onSurface: p.onSurface,
      surfaceContainerHighest: p.surfaceContainerHighest,
    );
    return _base(
      scheme,
      Brightness.dark,
      profile: p,
      highContrast: highContrast,
    );
  }

  static ThemeData _base(
    ColorScheme scheme,
    Brightness brightness, {
    DarkThemeProfile? profile,
    bool highContrast = false,
  }) {
    final isDark = brightness == Brightness.dark;
    final radius = BorderRadius.circular(14);
    // خلفية الشاشة: من profile للوضع الداكن، أو الثابت للفاتح.
    final scaffoldBgColor = isDark && profile != null
        ? profile.scaffoldBg
        : (isDark ? scaffoldDark : scaffoldBg);
    // شفافية الحدود: من profile للوضع الداكن، أو 0.6 افتراضياً.
    // التباين العالي يضاعف شفافية الحدود لحدود أوضح.
    var borderAlpha = isDark && profile != null ? profile.borderAlpha : 0.6;
    if (highContrast) borderAlpha = (borderAlpha * 1.5).clamp(0.0, 1.0);
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: AppFonts.family,
      scaffoldBackgroundColor: scaffoldBgColor,
      splashFactory: InkSparkle.splashFactory,
      // انتقالات صفحات انسيابية (شريحة ناعمة مثل iOS مع احترام RTL).
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      textTheme: _textTheme(scheme, isDark),
      iconTheme: IconThemeData(
        size: 22,
        color: isDark ? scheme.onSurface : deepGreen,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: isDark ? scheme.onSurface : deepGreen,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        systemOverlayStyle: isDark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
        titleTextStyle: TextStyle(
          fontFamily: AppFonts.family,
          fontWeight: FontWeight.bold,
          fontSize: 17,
          color: isDark ? scheme.onSurface : deepGreen,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: Colors.white,
        elevation: 3,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? const Color(0xFF1E2B26) : deepGreen,
        contentTextStyle: TextStyle(
          fontFamily: AppFonts.family,
          color: Colors.white,
          fontSize: 13.5,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surface,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: borderAlpha),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        labelStyle: TextStyle(
          fontFamily: AppFonts.family,
          fontSize: 12,
          color: scheme.onSurface,
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: scheme.primary,
        unselectedLabelColor: scheme.onSurfaceVariant,
        indicatorColor: scheme.primary,
        labelStyle: TextStyle(
          fontFamily: AppFonts.family,
          fontWeight: FontWeight.bold,
          fontSize: 13.5,
        ),
        unselectedLabelStyle: TextStyle(
          fontFamily: AppFonts.family,
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surface,
        indicatorColor: scheme.primaryContainer,
        elevation: 0,
        height: 68,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(
            fontFamily: AppFonts.family,
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: scheme.onSurface,
          ),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        titleTextStyle: TextStyle(
          fontFamily: AppFonts.family,
          fontWeight: FontWeight.bold,
          fontSize: 16.5,
          color: scheme.onSurface,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: Colors.white,
          minimumSize: const Size(64, 46),
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: radius),
          textStyle: TextStyle(
            fontFamily: AppFonts.family,
            fontWeight: FontWeight.bold,
            fontSize: 14,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 46),
          shape: RoundedRectangleBorder(borderRadius: radius),
          textStyle: TextStyle(
            fontFamily: AppFonts.family,
            fontWeight: FontWeight.bold,
            fontSize: 14,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 46),
          side: BorderSide(color: scheme.primary),
          shape: RoundedRectangleBorder(borderRadius: radius),
          textStyle: TextStyle(
            fontFamily: AppFonts.family,
            fontWeight: FontWeight.bold,
            fontSize: 14,
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: isDark ? scheme.onSurface : deepGreen,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.surfaceContainerHighest,
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withValues(alpha: 0.5),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        iconColor: isDark ? scheme.onSurface : deepGreen,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E2B26) : deepGreen,
          borderRadius: BorderRadius.circular(10),
        ),
        textStyle: TextStyle(
          fontFamily: AppFonts.family,
          color: Colors.white,
          fontSize: 11.5,
        ),
        preferBelow: false,
        waitDuration: const Duration(milliseconds: 450),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surface,
        elevation: 8,
        shadowColor: Colors.black.withValues(alpha: 0.18),
        surfaceTintColor: scheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: TextStyle(
          fontFamily: AppFonts.family,
          fontSize: 13.5,
          color: scheme.onSurface,
        ),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(scheme.surface),
          elevation: const WidgetStatePropertyAll(8),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
        ),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(scheme.surface),
          elevation: const WidgetStatePropertyAll(8),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          side: WidgetStatePropertyAll(
            BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7)),
          ),
          textStyle: WidgetStatePropertyAll(
            TextStyle(
              fontFamily: AppFonts.family,
              fontWeight: FontWeight.bold,
              fontSize: 13,
            ),
          ),
        ),
        selectedIcon: const Icon(Icons.check_rounded, size: 16),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 4,
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 9),
        activeTrackColor: scheme.primary,
        inactiveTrackColor: scheme.surfaceContainerHighest,
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: WidgetStatePropertyAll(isDark ? 6.0 : 4.5),
        radius: const Radius.circular(999),
        thumbColor: WidgetStatePropertyAll(
          scheme.primary.withValues(alpha: 0.45),
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: scheme.primary,
        selectionColor: scheme.primary.withValues(alpha: 0.22),
        selectionHandleColor: scheme.primary,
      ),
      // نمط حقول افتراضي فاخر لكل الحقول التي لا تمرر زخرفة صريحة.
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark
            ? scheme.surfaceContainerHighest.withValues(alpha: 0.35)
            : Colors.white,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.7),
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.7),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.error, width: 1.6),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? Colors.white : null,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? scheme.primary : null,
        ),
      ),
    );
  }

  /// نمط موحد لحقول الإدخال مع ألوان صريحة (للوضع الفاتح).
  static InputDecoration field(
    String label, {
    String? hint,
    IconData? icon,
    Color? fillColor,
    Color? borderColor,
    Color? focusedColor,
  }) {
    final fill = fillColor ?? Colors.white;
    final border = borderColor ?? AppTheme.borderColor;
    final focus = focusedColor ?? primary;
    OutlineInputBorder box(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: color, width: width),
        );
    return InputDecoration(
      labelText: label,
      hintText: hint,
      isDense: true,
      filled: true,
      fillColor: fill,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      prefixIcon: icon == null ? null : Icon(icon, size: 20),
      border: box(border),
      enabledBorder: box(border),
      focusedBorder: box(focus, 1.6),
    );
  }

  /// نمط حقول الإدخال متوافق تلقائياً مع الوضع الليلي.
  static InputDecoration fieldOf(
    BuildContext context,
    String label, {
    String? hint,
    IconData? icon,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return field(
      label,
      hint: hint,
      icon: icon,
      fillColor: scheme.surface,
      borderColor: scheme.outlineVariant,
      focusedColor: scheme.primary,
    );
  }

  /// مقياس خطوط عربي موحّد (Noto Sans Arabic) بدرجات تفاضلية دقيقة.
  static TextTheme _textTheme(ColorScheme scheme, bool isDark) {
    final onSurface = isDark ? scheme.onSurface : deepGreen;
    return TextTheme(
      displaySmall: TextStyle(
        fontFamily: AppFonts.family,
        fontSize: 30,
        fontWeight: FontWeight.bold,
        color: onSurface,
      ),
      headlineMedium: TextStyle(
        fontFamily: AppFonts.family,
        fontSize: 22,
        fontWeight: FontWeight.bold,
        color: onSurface,
      ),
      headlineSmall: TextStyle(
        fontFamily: AppFonts.family,
        fontSize: 19,
        fontWeight: FontWeight.bold,
        color: onSurface,
      ),
      titleLarge: TextStyle(
        fontFamily: AppFonts.family,
        fontSize: 16.5,
        fontWeight: FontWeight.bold,
        color: onSurface,
      ),
      titleMedium: TextStyle(
        fontFamily: AppFonts.family,
        fontSize: 15,
        fontWeight: FontWeight.bold,
        color: onSurface,
      ),
      titleSmall: TextStyle(
        fontFamily: AppFonts.family,
        fontSize: 13.5,
        fontWeight: FontWeight.bold,
        color: onSurface,
      ),
      bodyLarge: TextStyle(
        fontFamily: AppFonts.family,
        fontSize: 14.5,
        height: 1.5,
        color: scheme.onSurface,
      ),
      bodyMedium: TextStyle(
        fontFamily: AppFonts.family,
        fontSize: 13.5,
        height: 1.5,
        color: scheme.onSurface,
      ),
      bodySmall: TextStyle(
        fontFamily: AppFonts.family,
        fontSize: 11.5,
        height: 1.45,
        color: scheme.onSurfaceVariant,
      ),
      labelLarge: TextStyle(
        fontFamily: AppFonts.family,
        fontSize: 13,
        fontWeight: FontWeight.bold,
        color: onSurface,
      ),
      labelMedium: TextStyle(
        fontFamily: AppFonts.family,
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        color: scheme.onSurfaceVariant,
      ),
      labelSmall: TextStyle(
        fontFamily: AppFonts.family,
        fontSize: 10,
        fontWeight: FontWeight.w600,
        color: scheme.onSurfaceVariant,
      ),
    );
  }
}
