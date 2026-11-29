import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// حالة الوضع الليلي مع تذكّر الاختيار بين جلسات التشغيل.
class ThemeProvider extends ChangeNotifier {
  ThemeProvider();

  static const String _key = 'darkMode';

  bool _dark = false;

  bool get isDark => _dark;

  ThemeMode get mode => _dark ? ThemeMode.dark : ThemeMode.light;

  /// تحميل الاختيار المحفوظ مسبقاً.
  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _dark = prefs.getBool(_key) ?? false;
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
}
