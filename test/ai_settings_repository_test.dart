import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fatoora/ai/ai_provider_kind.dart';
import 'package:fatoora/ai/ai_settings_repository.dart';
import 'package:fatoora/security/api_key_vault.dart';

class _MemoryVault implements ApiKeyVault {
  final values = <AiProviderKind, String>{};
  @override
  Future<void> deleteKey(AiProviderKind provider) async =>
      values.remove(provider);
  @override
  Future<bool> hasKey(AiProviderKind provider) async =>
      values.containsKey(provider);
  @override
  Future<String?> readKey(AiProviderKind provider) async => values[provider];
  @override
  Future<void> writeKey(AiProviderKind provider, String key) async =>
      values[provider] = key;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('يحفظ اختيار المزود والنموذج ويفوض المفتاح للخزنة فقط', () async {
    final vault = _MemoryVault();
    final repository = AiSettingsRepository(vault: vault);
    await repository.setSelectedProvider(AiProviderKind.openRouter);
    await repository.setModel(AiProviderKind.openRouter, 'provider/model');
    await repository.saveKey(AiProviderKind.openRouter, 'secret-key');

    final restored = AiSettingsRepository(vault: vault);
    expect(await restored.selectedProvider(), AiProviderKind.openRouter);
    expect(
      await restored.modelFor(AiProviderKind.openRouter),
      'provider/model',
    );
    expect(await restored.hasKey(AiProviderKind.openRouter), isTrue);
    expect(
      await restored.readKeyForApprovedRequest(AiProviderKind.openRouter),
      'secret-key',
    );
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), contains('aiProvider'));
    expect(prefs.getKeys(), contains('aiModel.openrouter'));
    expect(
      prefs.getKeys().any((key) => key.toLowerCase().contains('secret')),
      isFalse,
    );
    expect(
      prefs.getKeys().map(prefs.get).whereType<String>(),
      isNot(contains('secret-key')),
    );
  });

  test('يرفض قيمة نموذج تتضمن أسطر تحكم أو تتجاوز الحد', () async {
    final repository = AiSettingsRepository(vault: _MemoryVault());
    await expectLater(
      repository.setModel(AiProviderKind.gemini, 'model\ninjected'),
      throwsFormatException,
    );
    await expectLater(
      repository.setModel(AiProviderKind.gemini, 'x' * 161),
      throwsFormatException,
    );
  });

  test('يرفض مفتاحاً فارغاً أو متعدد الأسطر', () async {
    final repository = AiSettingsRepository(vault: _MemoryVault());
    await expectLater(
      repository.saveKey(AiProviderKind.gemini, '  '),
      throwsFormatException,
    );
    await expectLater(
      repository.saveKey(AiProviderKind.gemini, 'key\nsecond'),
      throwsFormatException,
    );
  });
}
