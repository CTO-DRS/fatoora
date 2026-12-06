/// كشف منصة التشغيل ودعم الأجهزة المكتبية (البند 14 — يعمل على كل الأجهزة).
///
/// يوفر كشف منصة موحد يتضمن Windows + Linux + macOS (الأجهزة المكتبية)
/// و Android + iOS (الأجهزة المحمولة). sqflite الأصلي يدعم Android/iOS
/// فقط، فالأجهزة المكتبية تستخدم sqflite_common_ffi.
///
/// نقي بلا Flutter للعرض، يستخدم `defaultTargetPlatform` من flutter/foundation.
library;

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;

/// كشف منصة التشغيل.
class PlatformDetector {
  PlatformDetector._();

  /// المنصة الحالية (للاختبار — قابل للحقن).
  static TargetPlatform get currentPlatform => defaultTargetPlatform;

  /// هل التطبيق يعمل على Android؟
  static bool get isAndroid => currentPlatform == TargetPlatform.android;

  /// هل التطبيق يعمل على iOS؟
  static bool get isIOS => currentPlatform == TargetPlatform.iOS;

  /// هل التطبيق يعمل على Windows؟
  static bool get isWindows => currentPlatform == TargetPlatform.windows;

  /// هل التطبيق يعمل على Linux؟
  static bool get isLinux => currentPlatform == TargetPlatform.linux;

  /// هل التطبيق يعمل على macOS؟
  static bool get isMacOS => currentPlatform == TargetPlatform.macOS;

  /// هل التطبيق يعمل على جهاز مكتبي (Windows/Linux/macOS)؟
  static bool get isDesktop => isWindows || isLinux || isMacOS;

  /// هل التطبيق يعمل على جهاز محمول (Android/iOS)؟
  static bool get isMobile => isAndroid || isIOS;

  /// هل المنصة الحالية تستخدم sqflite_common_ffi (للأجهزة المكتبية)؟
  static bool get usesFfi => isDesktop;

  /// اسم المنصة الحالي للعرض.
  static String get platformLabel => platformLabelFor(currentPlatform);

  /// اسم المنصة لقيمة معينة (نقي قابل للاختبار).
  static String platformLabelFor(TargetPlatform p) {
    switch (p) {
      case TargetPlatform.android:
        return 'Android';
      case TargetPlatform.iOS:
        return 'iOS';
      case TargetPlatform.windows:
        return 'Windows';
      case TargetPlatform.linux:
        return 'Linux';
      case TargetPlatform.macOS:
        return 'macOS';
      case TargetPlatform.fuchsia:
        return 'Fuchsia';
    }
  }

  /// هل المنصة تدعم الكاميرا (مسح الباركود/OCR)؟
  static bool get supportsCamera => isMobile;

  /// هل المنصة تدعم الكاميرا لقيمة معينة (نقي)؟
  static bool supportsCameraFor(TargetPlatform p) =>
      p == TargetPlatform.android || p == TargetPlatform.iOS;

  /// هل المنصة تدعم الأوامر الصوتية (speech_to_text)؟
  static bool get supportsSpeechToText => isMobile;

  /// هل المنصة تدعم ML Kit (OCR + تصنيف الصور)؟
  static bool get supportsMlKit => isAndroid;

  /// هل المنصة تدعم البصمة (local_auth)؟
  static bool get supportsBiometrics => isMobile || isWindows || isMacOS;

  /// هل المنصة تدعم البصمة لقيمة معينة (نقي)؟
  static bool supportsBiometricsFor(TargetPlatform p) =>
      p == TargetPlatform.android ||
      p == TargetPlatform.iOS ||
      p == TargetPlatform.windows ||
      p == TargetPlatform.macOS;

  /// هل المنصة مكتبية لقيمة معينة (نقي)؟
  static bool isDesktopFor(TargetPlatform p) =>
      p == TargetPlatform.windows ||
      p == TargetPlatform.linux ||
      p == TargetPlatform.macOS;

  /// هل المنصة محمولة لقيمة معينة (نقي)؟
  static bool isMobileFor(TargetPlatform p) =>
      p == TargetPlatform.android || p == TargetPlatform.iOS;

  /// هل المنصة تستخدم FFI لقيمة معينة (نقي)؟
  static bool usesFfiFor(TargetPlatform p) => isDesktopFor(p);

  /// هل المنصة تدعم المشاركة عبر share_plus؟ (كل المنصات)
  static bool get supportsShare => true;
}
