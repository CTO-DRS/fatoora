import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../intelligence/dark_theme_tuner.dart';
import '../utils/accessibility_engine.dart';
import '../utils/extended_accessibility_engine.dart';

/// حالة الوضع الليلي مع تذكّر الاختيار بين جلسات التشغيل.
///
/// منذ بند 14 (دفعة 8): يدعم مستويات تباين الوضع الداكن
/// (منخفض/متوسط/عالي) عبر [DarkContrastLevel]. المستوى محفوظ بين الجلسات.
///
/// منذ بند 14 (دفعة 23): يدعم إعدادات الوصول (أحجام خطوط، تباين عالٍ،
/// تقليل الحركة) عبر [AccessibilitySettings].
class ThemeProvider extends ChangeNotifier {
  ThemeProvider();

  static const String _key = 'darkMode';
  static const String _contrastKey = 'darkContrastLevel';
  static const String _fontSizeKey = 'a11yFontSize';
  static const String _highContrastKey = 'a11yHighContrast';
  static const String _reduceMotionKey = 'a11yReduceMotion';
  static const String _screenReaderKey = 'a11yScreenReader';
  static const String _colorMotionKey = 'a11yColorMotion';
  static const String _iconStyleKey = 'a11yIconStyle';

  bool _dark = false;
  DarkContrastLevel _darkContrast = DarkContrastLevel.medium;

  // إعدادات الوصول.
  FontSizeLevel _fontSizeLevel = FontSizeLevel.normal;
  bool _highContrast = false;
  bool _reduceMotion = false;
  bool _screenReaderLabels = true;
  bool _colorMotion = true;
  IconStyle _iconStyle = IconStyle.outlined;

  bool get isDark => _dark;

  ThemeMode get mode => _dark ? ThemeMode.dark : ThemeMode.light;

  /// مستوى تباين الوضع الداكن الحالي.
  DarkContrastLevel get darkContrast => _darkContrast;

  /// إعدادات الوضع الداكن للمستوى الحالي (أو medium لو الوضع فاتح).
  DarkThemeProfile get darkProfile => DarkThemeTuner.profileFor(_darkContrast);

  // ---------- إعدادات الوصول ----------

  /// مستوى حجم الخط الحالي.
  FontSizeLevel get fontSizeLevel => _fontSizeLevel;

  /// هل التباين العالي مفعّل؟
  bool get highContrast => _highContrast;

  /// هل تقليل الحركة مفعّل؟
  bool get reduceMotion => _reduceMotion;

  /// هل تسميات قارئ الشاشة مفعّلة؟
  bool get screenReaderLabels => _screenReaderLabels;

  /// هل الحركة اللونية مفعّلة؟ (بند 14 — دفعة 47)
  bool get colorMotion => _colorMotion;

  /// نمط الأيقونات الحالي. (بند 14 — دفعة 47)
  IconStyle get iconStyle => _iconStyle;

  /// هل الأيقونات معبأة؟
  bool get useFilledIcons => _iconStyle == IconStyle.filled;

  /// هل يجب تعطيل التدرجات اللونية؟
  bool get disableGradients =>
      ExtendedAccessibilityEngine.disableGradients(
        colorMotion: _colorMotion,
        reduceMotion: _reduceMotion,
      );

  /// إعدادات الوصول الكاملة.
  AccessibilitySettings get accessibilitySettings => AccessibilitySettings(
        fontSizeLevel: _fontSizeLevel,
        highContrast: _highContrast,
        reduceMotion: _reduceMotion,
        screenReaderLabels: _screenReaderLabels,
      );

  /// إعدادات الوصول الموسّعة. (بند 14 — دفعة 47)
  ExtendedAccessibilitySettings get extendedAccessibilitySettings =>
      ExtendedAccessibilitySettings(
        base: accessibilitySettings,
        colorMotion: _colorMotion,
        iconStyle: _iconStyle,
      );

  /// مقياس الخط الحالي (1.0 = عادي).
  double get fontScale => _fontSizeLevel.scale;

  /// TextScaler لتطبيقه على MediaQuery.
  TextScaler get textScaler => TextScaler.linear(fontScale);

  /// هل حجم الخط أكبر من العادي؟
  bool get isLargeText =>
      _fontSizeLevel == FontSizeLevel.large ||
      _fontSizeLevel == FontSizeLevel.extraLarge;

  /// تحميل الاختيار المحفوظ مسبقاً.
  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _dark = prefs.getBool(_key) ?? false;
      // مستوى التباين المحفوظ (افتراضي medium).
      final idx = prefs.getInt(_contrastKey) ?? 1;
      _darkContrast = DarkContrastLevel.values[
          idx.clamp(0, DarkContrastLevel.values.length - 1)];
      // إعدادات الوصول المحفوظة.
      final fsIdx = prefs.getInt(_fontSizeKey) ?? 2; // normal = index 2.
      _fontSizeLevel = FontSizeLevel.values[
          fsIdx.clamp(0, FontSizeLevel.values.length - 1)];
      _highContrast = prefs.getBool(_highContrastKey) ?? false;
      _reduceMotion = prefs.getBool(_reduceMotionKey) ?? false;
      _screenReaderLabels = prefs.getBool(_screenReaderKey) ?? true;
      _colorMotion = prefs.getBool(_colorMotionKey) ?? true;
      final iconIdx = prefs.getInt(_iconStyleKey) ?? 0;
      _iconStyle = IconStyle.values[
          iconIdx.clamp(0, IconStyle.values.length - 1)];
      notifyListeners();
    } catch (_) {
      // بيئة لا تدعم التفضيلات (اختبارات) — نكتفي بالوضع الفاتح.
    }
  }

  Future<void> toggle() => set(!_dark);

  Future<void> set(bool dark) async {
    if (_dark == dark) return;
    _dark = dark;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_key, dark);
    } catch (_) {
      // الحفظ غير متاح — التبديل يعمل للجلسة الحالية فقط.
    }
  }

  /// ضبط مستوى تباين الوضع الداكن.
  Future<void> setDarkContrast(DarkContrastLevel level) async {
    if (_darkContrast == level) return;
    _darkContrast = level;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_contrastKey, level.index);
    } catch (_) {
      // الحفظ غير متاح.
    }
  }

  // ---------- ضبط إعدادات الوصول ----------

  /// ضبط مستوى حجم الخط.
  Future<void> setFontSizeLevel(FontSizeLevel level) async {
    if (_fontSizeLevel == level) return;
    _fontSizeLevel = level;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_fontSizeKey, level.index);
    } catch (_) {}
  }

  /// ضبط التباين العالي.
  Future<void> setHighContrast(bool value) async {
    if (_highContrast == value) return;
    _highContrast = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_highContrastKey, value);
    } catch (_) {}
  }

  /// ضبط تقليل الحركة.
  Future<void> setReduceMotion(bool value) async {
    if (_reduceMotion == value) return;
    _reduceMotion = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_reduceMotionKey, value);
    } catch (_) {}
  }

  /// ضبط تسميات قارئ الشاشة.
  Future<void> setScreenReaderLabels(bool value) async {
    if (_screenReaderLabels == value) return;
    _screenReaderLabels = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_screenReaderKey, value);
    } catch (_) {}
  }

  /// ضبط الحركة اللونية. (بند 14 — دفعة 47)
  Future<void> setColorMotion(bool value) async {
    if (_colorMotion == value) return;
    _colorMotion = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_colorMotionKey, value);
    } catch (_) {}
  }

  /// ضبط نمط الأيقونات. (بند 14 — دفعة 47)
  Future<void> setIconStyle(IconStyle value) async {
    if (_iconStyle == value) return;
    _iconStyle = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_iconStyleKey, value.index);
    } catch (_) {}
  }

  /// إعادة ضبط إعدادات الوصول للافتراضي.
  Future<void> resetAccessibility() async {
    _fontSizeLevel = FontSizeLevel.normal;
    _highContrast = false;
    _reduceMotion = false;
    _screenReaderLabels = true;
    _colorMotion = true;
    _iconStyle = IconStyle.outlined;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_fontSizeKey, FontSizeLevel.normal.index);
      await prefs.setBool(_highContrastKey, false);
      await prefs.setBool(_reduceMotionKey, false);
      await prefs.setBool(_screenReaderKey, true);
      await prefs.setBool(_colorMotionKey, true);
      await prefs.setInt(_iconStyleKey, IconStyle.outlined.index);
    } catch (_) {}
  }
}
