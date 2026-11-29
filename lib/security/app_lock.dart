/// قفل التطبيق: رمز PIN مشفر بالملح + بصمة، مع قفل تلقائي وحجب المعاينة.
///
/// - PIN يُخزن كـ SHA-256(PIN + salt) فقط — لا يُخزن الرمز نفسه.
/// - البصمة عبر local_auth (تطلب جهازاً يدعمها).
/// - القفل التلقائي بعد مهلة خمول محددة.
/// - إخفاء المحتوى من معاينة التطبيقات عند التبديل (FLAG_SECURE عبر
///   قناة أصلية في MainActivity).
library;

import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

/// خدمة القفل (تكامل المنصة + منطق PIN).
class AppLockService {
  AppLockService._();
  static final AppLockService instance = AppLockService._();

  static const MethodChannel _secureChannel = MethodChannel('fatoora/security');

  final LocalAuthentication _auth = LocalAuthentication();

  DateTime _lastPause = DateTime.now();

  /// تجزئة PIN مع ملح (SHA-256 من حزمة cryptography — موثوقة).
  ///
  /// تنسيق التخزين: salt_hex:hash_hex — الدالة غير متزامنة لأنها
  /// تعتمد على الهاش المكتبي الموحد.
  static Future<String> hashPin(String pin, {String? saltHex}) async {
    final salt = saltHex ??
        DateTime.now()
            .microsecondsSinceEpoch
            .toRadixString(16)
            .padLeft(16, '0');
    final bytes = utf8.encode('$salt:$pin');
    final digest = await Sha256().hash(bytes);
    return '$salt:${_toHex(digest.bytes)}';
  }

  /// التحقق من PIN مقابل التجزئة المخزنة.
  static Future<bool> verifyPin(String pin, String stored) async {
    final parts = stored.split(':');
    if (parts.length != 2) return false;
    return await hashPin(pin, saltHex: parts[0]) == stored;
  }

  /// تحويل بايتات إلى نص سداسي عشري.
  static String _toHex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  /// قوة PIN (نقية): 4 أرقام على الأقل، ويفضل 6 أو أكثر.
  static int pinStrength(String pin) {
    final digits = pin.replaceAll(RegExp(r'\D'), '');
    if (digits.length != pin.length) return 0;
    if (digits.length >= 6) return 3;
    if (digits.length >= 4) return 2;
    return digits.isEmpty ? 0 : 1;
  }

  /// هل تمر المهلة المطلوبة منذ آخر إيقاف؟
  bool shouldLock({required Duration autoLock, DateTime? now}) {
    final n = now ?? DateTime.now();
    return n.difference(_lastPause) >= autoLock;
  }

  /// تسجيل لحظة إيقاف التطبيق (من WidgetsBindingObserver).
  void markPaused({DateTime? at}) {
    _lastPause = at ?? DateTime.now();
  }

  /// إعادة ضبط الخمول عند الاستخدام النشط.
  void markActive() {
    _lastPause = DateTime.now();
  }

  // ---------- القياسات الحيوية ----------

  /// هل الجهاز يدعم البصمة/الوجه؟
  Future<bool> biometricsAvailable() async {
    try {
      final can = await _auth.canCheckBiometrics;
      final devices = await _auth.getAvailableBiometrics();
      return can && devices.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// طلب فتح بالبصمة.
  Future<bool> authenticateBiometric(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
        ),
      );
    } catch (_) {
      return false;
    }
  }

  // ---------- حجب المعاينة (FLAG_SECURE) ----------

  /// إخفاء محتوى التطبيق من معاينة التطبيقات (شريط المهام والمبدل).
  Future<void> hidePreview(bool hide) async {
    try {
      await _secureChannel.invokeMethod('setSecureFlag', {'hide': hide});
    } catch (_) {
      // القناة الأصلية غير متاحة — تجاهل بأمان.
    }
  }
}
