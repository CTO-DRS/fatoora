import 'package:shared_preferences/shared_preferences.dart';

import '../security/api_key_vault.dart';
import 'ai_provider_kind.dart';

/// تفضيلات اختيار المزود/النموذج، مع تفويض تخزين السر إلى ApiKeyVault.
class AiSettingsRepository {
  AiSettingsRepository({
    required this.vault,
    Future<SharedPreferences> Function()? preferences,
  }) : _preferences = preferences;

  final ApiKeyVault vault;
  final Future<SharedPreferences> Function()? _preferences;

  static const String _providerKey = 'aiProvider';
  static const String _modelPrefix = 'aiModel.';

  Future<SharedPreferences> get _prefs async =>
      await (_preferences?.call() ?? SharedPreferences.getInstance());

  Future<AiProviderKind> selectedProvider() async {
    final prefs = await _prefs;
    return AiProviderKindX.parse(prefs.getString(_providerKey));
  }

  Future<void> setSelectedProvider(AiProviderKind provider) async {
    final prefs = await _prefs;
    await prefs.setString(_providerKey, provider.storageKey);
  }

  Future<String> modelFor(AiProviderKind provider) async {
    final prefs = await _prefs;
    return prefs.getString('$_modelPrefix${provider.storageKey}') ?? '';
  }

  Future<void> setModel(AiProviderKind provider, String model) async {
    final value = model.trim();
    if (value.length > 160 || value.contains('\n') || value.contains('\r')) {
      throw const FormatException('معرّف النموذج غير صالح');
    }
    final prefs = await _prefs;
    await prefs.setString('$_modelPrefix${provider.storageKey}', value);
  }

  Future<bool> hasKey(AiProviderKind provider) => vault.hasKey(provider);

  Future<void> saveKey(AiProviderKind provider, String key) async {
    final value = key.trim();
    if (value.isEmpty ||
        value.length > 4096 ||
        value.contains('\n') ||
        value.contains('\r')) {
      throw const FormatException('مفتاح API فارغ أو غير صالح');
    }
    await vault.writeKey(provider, value);
  }

  Future<void> deleteKey(AiProviderKind provider) => vault.deleteKey(provider);

  /// لا تستدعَ إلا داخل مسار طلب تمت الموافقة عليه للتو.
  Future<String?> readKeyForApprovedRequest(AiProviderKind provider) =>
      vault.readKey(provider);
}
