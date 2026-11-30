/// تنفيذ خزنة مفتاح ZATCA على Android عبر القناة المشفرة الموجودة
/// (`fatoora/ai_vault`) بمفتاح مزود مستقل 'zatca'.
///
/// القناة تشفر القيمة AES-GCM بمفتاح Keystore غير قابل للتصدير مشتق لكل
/// مزود — لذلك مفتاح توقيع ZATCA لا يُخزن نصاً صريحاً على القرص، ودون أي
/// تعديل على كود Kotlin. إذا لم تكن القناة متاحة (اختبار سطح مكتب مثلاً)
/// تفشل العمليات صراحة بدل السقوط إلى تخزين نصي.
library;

import 'package:flutter/services.dart';

import 'zatca_key_store.dart';

/// خزنة Android المشفرة لمفتاح توقيع ZATCA.
class AndroidZatcaKeyStore implements ZatcaKeyStore {
  const AndroidZatcaKeyStore();

  static const MethodChannel _channel = MethodChannel('fatoora/ai_vault');

  static const String _provider = 'zatca';

  @override
  Future<void> write(String keyMaterialJson) async {
    if (keyMaterialJson.length > 4096) {
      throw ArgumentError('خامة مفتاح ZATCA تتجاوز حجم القناة المسموح');
    }
    await _channel.invokeMethod<bool>('writeKey', {
      'provider': _provider,
      'key': keyMaterialJson,
    });
  }

  @override
  Future<String?> read() =>
      _channel.invokeMethod<String>('readKey', {'provider': _provider});

  @override
  Future<bool> has() async =>
      await _channel.invokeMethod<bool>('hasKey', {'provider': _provider}) ??
      false;

  @override
  Future<void> delete() async {
    await _channel.invokeMethod<bool>('deleteKey', {'provider': _provider});
  }
}
