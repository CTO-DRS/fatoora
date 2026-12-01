/// قفل التطبيق: رمز PIN مشفر بـ PBKDF2 + ملح عشوائي، مع بصمة وقفل
/// تلقائي وحجب المعاينة.
///
/// - PIN يُخزن بصيغة `pbkdf2$210000$<saltHex32>$<hashHex64>` (PBKDF2-
///   HMAC-SHA256 بـ 210,000 تكرار وملح 16 بايت من Random.secure).
/// - القيم القديمة بصيغة `<saltHex>:<hashHex>` (SHA-256 جولة واحدة)
///   ما زالت تُتحقق للتوافق الخلفي، وتُرحّل كسولاً إلى PBKDF2 عند
///   أول تحقق ناجح (يُعاد تجزئتها وحفظها).
/// - البصمة عبر local_auth (تطلب جهازاً يدعمها).
/// - القفل التلقائي بعد مهلة خمول محددة.
/// - إخفاء المحتوى من معاينة التطبيقات عند التبديل (FLAG_SECURE عبر
///   قناة أصلية في MainActivity).
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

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

  /// خوارزمية اشتقاق مفتاح PBKDF2-HMAC-SHA256 (210,000 تكرار — معيار
  /// 2024+) — مطابقة لـ [CryptoService] المستخدمة لتشفير النسخ الاحتياطية.
  static final Pbkdf2 _kdf = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: 210000,
    bits: 256,
  );

  /// بادئة صيغة PBKDF2 الحديثة لتمييزها عن الصيغة القديمة.
  static const String _pbkdf2Prefix = 'pbkdf2\$210000\$';

  /// طول الملح بالبايت (16) — يُمثَّل بـ 32 محرف سداسي عشري.
  static const int _saltLen = 16;

  /// تجزئة PIN بـ PBKDF2 + ملح عشوائي آمن.
  ///
  /// تنسيق التخزين: `pbkdf2$210000$<saltHex32>$<hashHex64>`.
  /// إن قُدِّم [saltHex] يُستخدم (للاختبار وإعادة الإنتاج)؛ وإلا فملح
  /// 16 بايت من [Random.secure].
  static Future<String> hashPin(String pin, {String? saltHex}) async {
    final Uint8List salt;
    if (saltHex != null && saltHex.isNotEmpty) {
      salt = _hexToBytes(saltHex);
    } else {
      final rnd = Random.secure();
      salt = Uint8List.fromList(
        List<int>.generate(_saltLen, (_) => rnd.nextInt(256)),
      );
    }
    final key = await _kdf.deriveKeyFromPassword(password: pin, nonce: salt);
    final hashBytes = await key.extractBytes();
    return '$_pbkdf2Prefix${_toHex(salt)}\$${_toHex(hashBytes)}';
  }

  /// التحقق من PIN مقابل التجزئة المخزنة (صيغة PBKDF2 أو القديمة SHA-256).
  /// مقارنة زمنية ثابتة لتفادي تسريب التوقيت.
  static Future<bool> verifyPin(String pin, String stored) async {
    if (stored.isEmpty) return false;
    if (stored.startsWith(_pbkdf2Prefix)) {
      final parts = stored.substring(_pbkdf2Prefix.length).split('\$');
      if (parts.length != 2) return false;
      final salt = _hexToBytes(parts[0]);
      final expected = _hexToBytes(parts[1]);
      final key = await _kdf.deriveKeyFromPassword(password: pin, nonce: salt);
      final got = await key.extractBytes();
      return _constantTimeEquals(got, expected);
    }
    // صيغة قديمة: <saltHex>:<sha256Hex> — توافق خلفي.
    final colon = stored.indexOf(':');
    if (colon <= 0 || colon >= stored.length - 1) return false;
    final saltHex = stored.substring(0, colon);
    final hashHex = stored.substring(colon + 1);
    final bytes = utf8.encode('$saltHex:$pin');
    final digest = await Sha256().hash(bytes);
    return _constantTimeEquals(digest.bytes, _hexToBytes(hashHex));
  }

  /// هل التجزئة المخزنة بالصيغة القديمة (SHA-256 جولة واحدة) وتستحق
  /// الترحيل إلى PBKDF2؟
  static bool isLegacyPinHash(String stored) {
    if (stored.isEmpty || stored.startsWith(_pbkdf2Prefix)) return false;
    return stored.contains(':');
  }

  /// مقارنة زمنية ثابتة لقائمتين بايتيتين.
  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  /// تحويل بايتات إلى نص سداسي عشري.
  static String _toHex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  /// تحويل نص سداسي عشري إلى بايتات.
  static Uint8List _hexToBytes(String hex) {
    final clean = hex.length.isOdd ? '0$hex' : hex;
    final out = Uint8List(clean.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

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
