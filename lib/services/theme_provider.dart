import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../intelligence/dark_theme_tuner.dart';

/// حالة الوضع الليلي مع تذكّر الاختيار بين جلسات التشغيل.
///
/// منذ بند 14 (دفعة 8): يدعم مستويات تباين الوضع الداكن
/// (منخفض/متوسط/عالي) عبر [DarkContrastLevel]. المستوى محفوظ بين الجلسات.
class ThemeProvider extends ChangeNotifier {
  ThemeProvider();

  static const String _key = 'darkMode';
  static const String _contrastKey = 'darkContrastLevel';

  bool _dark = false;
  DarkContrastLevel _darkContrast = DarkContrastLevel.medium;

  bool get isDark => _dark;

  ThemeMode get mode => _dark ? ThemeMode.dark : ThemeMode.light;

  /// مستوى تباين الوضع الداكن الحالي.
  DarkContrastLevel get darkContrast => _darkContrast;

  /// إعدادات الوضع الداكن للمستوى الحالي (أو medium لو الوضع فاتح).
  DarkThemeProfile get darkProfile => DarkThemeTuner.profileFor(_darkContrast);

  /// تحميل الاختيار المحفوظ مسبقاً.
  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _dark = prefs.getBool(_key) ?? false;
      // مستوى التباين المحفوظ (افتراضي medium).
      final idx = prefs.getInt(_contrastKey) ?? 1;
      _darkContrast = DarkContrastLevel.values[
          idx.clamp(0, DarkContrastLevel.values.length - 1)];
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
}
