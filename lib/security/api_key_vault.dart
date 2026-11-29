import 'package:flutter/services.dart';

import '../ai/ai_provider_kind.dart';

/// مخزن مفاتيح API. لا تستخدم SharedPreferences أو ملفات نصية للأسرار.
abstract interface class ApiKeyVault {
  Future<void> writeKey(AiProviderKind provider, String key);
  Future<String?> readKey(AiProviderKind provider);
  Future<bool> hasKey(AiProviderKind provider);
  Future<void> deleteKey(AiProviderKind provider);
}

/// Android: تشفير AES-GCM بمفتاح غير قابل للتصدير داخل Android Keystore.
/// لا يوجد fallback إلى تخزين نصي إذا كانت القناة غير متاحة.
class AndroidKeystoreApiKeyVault implements ApiKeyVault {
  const AndroidKeystoreApiKeyVault();

  static const MethodChannel _channel = MethodChannel('fatoora/ai_vault');

  @override
  Future<void> writeKey(AiProviderKind provider, String key) async {
    await _channel.invokeMethod<bool>('writeKey', {
      'provider': provider.storageKey,
      'key': key,
    });
  }

  @override
  Future<String?> readKey(AiProviderKind provider) =>
      _channel.invokeMethod<String>('readKey', {
        'provider': provider.storageKey,
      });

  @override
  Future<bool> hasKey(AiProviderKind provider) async =>
      await _channel.invokeMethod<bool>('hasKey', {
        'provider': provider.storageKey,
      }) ??
      false;

  @override
  Future<void> deleteKey(AiProviderKind provider) async {
    await _channel.invokeMethod<bool>('deleteKey', {
      'provider': provider.storageKey,
    });
  }
}
