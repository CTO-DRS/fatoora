/// تنفيذ خزنة مفتاح ZATCA على Android عبر القناة المشفرة الموجودة
/// (`fatoora/ai_vault`) بمفتاح مزود مستقل 'zatca'.
///
/// القناة تشفر القيمة AES-GCM بمفتاح Keystore غير قابل للتصدير مشتق لكل
/// مزود — لذلك مفتاح توقيع ZATCA لا يُخزن نصاً صريحاً على القرص، ودون أي
/// تعديل على كود Kotlin. إذا لم تكن القناة متاحة (اختبار سطح مكتب مثلاً)
/// تفشل العمليات صراحة بدل السقوط إلى تخزين نصي.
library;

import 'package:flutter/services.dart';

import '../security/desktop_api_key_vault.dart';
import '../utils/platform_detector.dart';
import 'zatca_key_store.dart';

/// خزنة Android المشفرة لسر من أسرار ZATCA (مفتاح توقيع أو رمز CSID).
class AndroidZatcaKeyStore implements ZatcaKeyStore {
  const AndroidZatcaKeyStore({this.provider = 'zatca'});

  /// مفتاح المزود على القناة المشفرة: 'zatca' لمادة مفتاح التوقيع
  /// و'zatca_csid' لرمز الاعتماد الثنائي الآمن من بوابة فاتورة.
  final String provider;

  static const MethodChannel _channel = MethodChannel('fatoora/ai_vault');

  @override
  Future<void> write(String keyMaterialJson) async {
    if (keyMaterialJson.length > 4096) {
      throw ArgumentError('خامة مفتاح ZATCA تتجاوز حجم القناة المسموح');
    }
    await _channel.invokeMethod<bool>('writeKey', {
      'provider': provider,
      'key': keyMaterialJson,
    });
  }

  @override
  Future<String?> read() =>
      _channel.invokeMethod<String>('readKey', {'provider': provider});

  @override
  Future<bool> has() async =>
      await _channel.invokeMethod<bool>('hasKey', {'provider': provider}) ??
      false;

  @override
  Future<void> delete() async {
    await _channel.invokeMethod<bool>('deleteKey', {'provider': provider});
  }
}

/// اختصار لبناء خزنة Android لمزود محدد.
AndroidZatcaKeyStore androidZatcaKeyStore({String provider = 'zatca'}) =>
    AndroidZatcaKeyStore(provider: provider);

/// الخزنة المناسبة للمنصة الحالية (المرحلة 3 — المخاطرة 9):
/// Android → القناة المشفرة، الأجهزة المكتبية → ملفات مشفرة AES-256-GCM
/// في مجلد بيانات المستخدم بنفس ضمانات خزنة مفاتيح الذكاء السحابي.
ZatcaKeyStore zatcaKeyStoreForPlatform({String provider = 'zatca'}) {
  if (PlatformDetector.isDesktop) {
    return DesktopFileZatcaKeyStore(provider: provider);
  }
  return AndroidZatcaKeyStore(provider: provider);
}
