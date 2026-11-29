import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../ai/ai_provider_kind.dart';
import '../ai/ai_settings_repository.dart';
import '../security/api_key_vault.dart';

class AiProviderSettingsSection extends StatefulWidget {
  const AiProviderSettingsSection({super.key});

  @override
  State<AiProviderSettingsSection> createState() =>
      _AiProviderSettingsSectionState();
}

class _AiProviderSettingsSectionState extends State<AiProviderSettingsSection> {
  late final AiSettingsRepository _settings = AiSettingsRepository(
    vault: const AndroidKeystoreApiKeyVault(),
  );
  final TextEditingController _model = TextEditingController();
  final TextEditingController _key = TextEditingController();
  AiProviderKind _provider = AiProviderKind.gemini;
  bool _hasKey = false;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _model.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final provider = await _settings.selectedProvider();
      final model = await _settings.modelFor(provider);
      final hasKey = await _settings.hasKey(provider);
      if (!mounted) return;
      setState(() {
        _provider = provider;
        _model.text = model;
        _hasKey = hasKey;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'تعذر الوصول إلى مخزن Android Keystore الآمن على هذا الجهاز.';
      });
    }
  }

  Future<void> _changeProvider(AiProviderKind? value) async {
    if (value == null || value == _provider) return;
    setState(() => _busy = true);
    try {
      await _settings.setSelectedProvider(value);
      final model = await _settings.modelFor(value);
      final hasKey = await _settings.hasKey(value);
      if (!mounted) return;
      setState(() {
        _provider = value;
        _model.text = model;
        _hasKey = hasKey;
        _error = null;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر تغيير المزود.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveModel() async {
    setState(() => _busy = true);
    try {
      await _settings.setModel(_provider, _model.text);
      if (mounted) _show('حُفظ معرّف النموذج محلياً');
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر حفظ إعداد النموذج.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveKey() async {
    setState(() => _busy = true);
    try {
      await _settings.saveKey(_provider, _key.text);
      _key.clear();
      if (!mounted) return;
      setState(() {
        _hasKey = true;
        _error = null;
      });
      _show('حُفظ المفتاح المشفر على الجهاز؛ لن يظهر ثانية هنا.');
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر تخزين المفتاح في Keystore.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteKey() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف مفتاح المزود؟'),
        content: const Text('سيُحذف المفتاح المشفر من هذا الجهاز فقط.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('حذف المفتاح'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      await _settings.deleteKey(_provider);
      if (mounted) setState(() => _hasKey = false);
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر حذف المفتاح.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _show(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_loading) return const Center(child: CircularProgressIndicator());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (defaultTargetPlatform != TargetPlatform.android)
          Card(
            color: scheme.errorContainer,
            child: const Padding(
              padding: EdgeInsets.all(12),
              child: Text('حفظ المفاتيح الآمن مفعّل حالياً على Android فقط.'),
            ),
          ),
        _section(
          title: 'مزود الشرح التكميلي',
          subtitle: 'لا يتصل التطبيق تلقائياً؛ يتطلب كل إرسال موافقتك.',
          child: DropdownButtonFormField<AiProviderKind>(
            value: _provider,
            decoration: const InputDecoration(labelText: 'المزود'),
            items: [
              for (final provider in AiProviderKind.values)
                DropdownMenuItem(value: provider, child: Text(provider.label)),
            ],
            onChanged: _busy ? null : _changeProvider,
          ),
        ),
        const SizedBox(height: 12),
        _section(
          title: 'النموذج',
          subtitle: 'أدخل معرّف نموذج يدعمه حسابك لدى المزود المختار.',
          child: Column(
            children: [
              TextField(
                controller: _model,
                enabled: !_busy,
                maxLength: 160,
                decoration: const InputDecoration(
                  labelText: 'معرّف النموذج',
                  hintText: 'مثال: معرّف النموذج من لوحة المزود',
                  border: OutlineInputBorder(),
                ),
              ),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  onPressed: _busy ? null : _saveModel,
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('حفظ النموذج'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _section(
          title: 'مفتاح API',
          subtitle: _hasKey
              ? 'يوجد مفتاح مشفر في Android Keystore لهذا المزود.'
              : 'لا يوجد مفتاح محفوظ لهذا المزود.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _key,
                enabled: !_busy,
                obscureText: true,
                onChanged: (_) => setState(() {}),
                enableSuggestions: false,
                autocorrect: false,
                maxLength: 4096,
                decoration: const InputDecoration(
                  labelText: 'ألصق مفتاح API',
                  border: OutlineInputBorder(),
                ),
              ),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  if (_hasKey)
                    TextButton.icon(
                      onPressed: _busy ? null : _deleteKey,
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('حذف المفتاح'),
                    ),
                  FilledButton.icon(
                    onPressed: _busy || _key.text.trim().isEmpty
                        ? null
                        : _saveKey,
                    icon: const Icon(Icons.lock_outline),
                    label: const Text('حفظ مشفر'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Card(
          color: scheme.secondaryContainer.withValues(alpha: 0.55),
          child: const Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              'المفتاح يُخزّن مشفراً بمفتاح غير قابل للتصدير في Android Keystore، '
              'ولا يُحفظ كنص في التفضيلات. أثناء الإرسال يكون المفتاح في ذاكرة التطبيق؛ '
              'هذا ليس بديلاً عن وسيط خادمي، ولا يحمي من جهاز مخترق. '
              'قد يفرض المزود رسوماً وفق حسابك.',
              style: TextStyle(fontSize: 12, height: 1.45),
            ),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: TextStyle(color: scheme.error)),
        ],
        if (_busy) const LinearProgressIndicator(),
      ],
    );
  }

  Widget _section({
    required String title,
    required String subtitle,
    required Widget child,
  }) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(subtitle, style: const TextStyle(fontSize: 11.5)),
          const SizedBox(height: 12),
          child,
        ],
      ),
    ),
  );
}
