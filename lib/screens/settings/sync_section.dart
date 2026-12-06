part of '../settings_screen.dart';

/// قسم المزامنة الاختيارية: مجموعة بناء القسم في شاشة الإعدادات
/// وودجة [_SyncSettingsSection] بقناتي Supabase والبريد.

extension _SettingsSyncSection on _SettingsScreenState {
  List<Widget> _buildSyncGroup(BuildContext context) {
    return [
      if (widget.initialSection == SettingsSection.sync) ...[
        _SyncSettingsSection(),
        const SizedBox(height: 16),
      ],
    ];
  }
}

/// قسم إعدادات المزامنة الاختيارية (Supabase أو عبر البريد).
///
/// يقدم قناتي مزامنة:
/// - **Supabase**: مزامنة سحابية مباشرة (يتطلب URL + anon key).
/// - **البريد**: تصدير لقطة بيانات مشفّرة يُرسل بالبريد للاستيراد على جهاز آخر.
///
/// التطبيق يعمل بلا إنترنت كاملاً بدونه — اختياري تماماً.
class _SyncSettingsSection extends StatefulWidget {
  @override
  State<_SyncSettingsSection> createState() => _SyncSettingsSectionState();
}

class _SyncSettingsSectionState extends State<_SyncSettingsSection> {
  SyncChannel _channel = SyncChannel.none;
  final _urlController = TextEditingController();
  final _keyController = TextEditingController();
  final _tableController = TextEditingController(text: 'invoices');
  final _emailController = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _urlController.dispose();
    _keyController.dispose();
    _tableController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _exportEmailSnapshot() async {
    setState(() => _busy = true);
    try {
      final settings = context.read<SettingsProvider>();
      final backup = context.read<InvoicesProvider>();
      // بناء payload مبسّط (في التطبيق الفعلي يُستخدم BackupService الكامل).
      final payload =
          '{"storeName":"${settings.org.name}","count":${backup.totalCount}}';
      final snapshot = SyncEngine.buildSnapshot(
        storeName: settings.org.name.isEmpty ? 'متجري' : settings.org.name,
        payload: payload,
      );
      final email = _emailController.text.trim();
      if (email.isEmpty) {
        _toast('أدخل عنوان البريد المستلم');
        return;
      }
      final link = SyncEngine.buildMailtoLink(
        to: email,
        snapshot: snapshot,
        subject: 'لقطة بيانات فاتورة — ${settings.org.name}',
      );
      // فتح عميل البريد عبر url_launcher غير متاح هنا — نعرض الرسالة للنسخ.
      await _showEmailDialog(snapshot, link);
    } catch (_) {
      _toast('تعذر بناء اللقطة — حاول مجدداً');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showEmailDialog(
    EmailSyncSnapshot snapshot,
    String mailtoLink,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('لقطة البيانات جاهزة'),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'انسخ الرسالة التالية وأرسلها بالبريد، أو استخدم رابط mailto:',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(6),
                ),
                constraints: const BoxConstraints(maxHeight: 200),
                child: SingleChildScrollView(
                  child: SelectableText(
                    SyncEngine.buildEmailMessage(snapshot),
                    style: const TextStyle(
                      fontSize: 10,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('حسناً'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Section(
          title: 'قناة المزامنة',
          child: Column(
            children: [
              for (final ch in SyncChannel.values)
                RadioListTile<SyncChannel>(
                  value: ch,
                  groupValue: _channel,
                  onChanged: (v) =>
                      setState(() => _channel = v ?? SyncChannel.none),
                  title: Text(
                    ch.label,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  subtitle: Text(
                    ch.description,
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  activeColor: const Color(0xFF0F766E),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (_channel == SyncChannel.supabase) ...[
          _Section(
            title: 'إعدادات Supabase',
            child: Column(
              children: [
                TextField(
                  controller: _urlController,
                  decoration: const InputDecoration(
                    labelText: 'Project URL',
                    hintText: 'https://xyz.supabase.co',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _keyController,
                  decoration: const InputDecoration(
                    labelText: 'Anon Key',
                    hintText: 'eyJhbGci...',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _tableController,
                  decoration: const InputDecoration(
                    labelText: 'اسم الجدول',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0F766E),
                  ),
                  onPressed: _busy
                      ? null
                      : () {
                          final config = SupabaseConfig(
                            url: _urlController.text.trim(),
                            anonKey: _keyController.text.trim(),
                            tableName: _tableController.text.trim(),
                          );
                          if (SyncEngine.validateSupabaseConfig(config)) {
                            _toast('إعدادات Supabase صالحة — جاهزة للمزامنة');
                          } else {
                            _toast('إعدادات غير صالحة — تحقق من URL والمفتاح');
                          }
                        },
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: const Text('تحقق من الإعدادات'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (_channel == SyncChannel.email) ...[
          _Section(
            title: 'تصدير عبر البريد',
            child: Column(
              children: [
                TextField(
                  controller: _emailController,
                  decoration: const InputDecoration(
                    labelText: 'عنوان البريد المستلم',
                    hintText: 'user@example.com',
                    isDense: true,
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.email_outlined),
                  ),
                  keyboardType: TextInputType.emailAddress,
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0F766E),
                  ),
                  onPressed: _busy ? null : _exportEmailSnapshot,
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_rounded, size: 18),
                  label: const Text('بناء اللقطة وإرسالها'),
                ),
                const SizedBox(height: 8),
                Text(
                  'ستُبنى لقطة بيانات مشفّرة بـ checksum ويُعرض نص رسالة البريد '
                  'للنسخ والإرسال. الاستيراد يتم بلصق اللقطة على الجهاز المستلم.',
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (_channel == SyncChannel.none) ...[
          _Section(
            title: 'لا مزامنة',
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'التطبيق يعمل بلا إنترنت كاملاً. بياناتك على جهازك فقط — '
                'لا تُرسل لأي خدمة خارجية. اختر قناة مزامنة أعلاه إن أردت '
                'مزامنة بين أجهزتك.',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
