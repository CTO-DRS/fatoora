import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/settings_provider.dart';
import '../zatca/zatca_doc_service.dart';

/// لوحة إعدادات ختم الفاتورة الإلكترونية (ZATCA المرحلة الثانية):
/// بيانات البائع الضريبية، العنوان الضريبي، بيئة الإبلاغ، المفتاح
/// الجهازي المشفر، ورمز CSID من بوابة فاتورة.
///
/// قواعد صارمة:
/// - رمز CSID لا يُعرض مطلقاً بعد الإدخال — فقط حالته (محفوظ/غير محفوظ).
/// - المفتاح الخاص في الخزنة المشفرة ولا يُصدَّر بأي شكل.
/// - أي فشل في القناة المشفرة (سطح مكتب مثلاً) يظهر برسالة واضحة
///   بدل سقوط صامت إلى تخزين نصي.
class ZatcaSettingsPanel extends StatefulWidget {
  const ZatcaSettingsPanel({super.key});

  @override
  State<ZatcaSettingsPanel> createState() => _ZatcaSettingsPanelState();
}

class _ZatcaSettingsPanelState extends State<ZatcaSettingsPanel> {
  late final TextEditingController _street;
  late final TextEditingController _building;
  late final TextEditingController _plot;
  late final TextEditingController _district;
  late final TextEditingController _city;
  late final TextEditingController _postal;
  late final TextEditingController _region;
  final TextEditingController _csid = TextEditingController();

  bool _busy = false;
  bool _hasKey = false;
  bool _hasCsid = false;
  String? _error;
  String? _info;

  @override
  void initState() {
    super.initState();
    final settings = context.read<SettingsProvider>();
    _street = TextEditingController(text: settings.zatcaStreet);
    _building = TextEditingController(text: settings.zatcaBuildingNumber);
    _plot = TextEditingController(text: settings.zatcaPlotIdentification);
    _district = TextEditingController(text: settings.zatcaDistrict);
    _city = TextEditingController(text: settings.zatcaCity);
    _postal = TextEditingController(text: settings.zatcaPostalCode);
    _region = TextEditingController(text: settings.zatcaRegion);
    _refreshSecretState();
  }

  @override
  void dispose() {
    _street.dispose();
    _building.dispose();
    _plot.dispose();
    _district.dispose();
    _city.dispose();
    _postal.dispose();
    _region.dispose();
    _csid.dispose();
    super.dispose();
  }

  ZatcaSecretVault _vault() => ZatcaSecretVault.android();

  Future<void> _refreshSecretState() async {
    try {
      final vault = _vault();
      final key = await vault.hasKey();
      final csid = await vault.hasCsid();
      if (!mounted) return;
      setState(() {
        _hasKey = key;
        _hasCsid = csid;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _hasKey = false;
        _hasCsid = false;
        _error = 'الخزنة المشفرة غير متاحة على هذه البيئة '
            '(${e.runtimeType}) — الختم متاح على أندرويد في هذه الشريحة.';
      });
    }
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _saveAddress() async {
    setState(() => _busy = true);
    await context.read<SettingsProvider>().updateZatca(
      street: _street.text,
      buildingNumber: _building.text,
      plotIdentification: _plot.text,
      district: _district.text,
      city: _city.text,
      postalCode: _postal.text,
      region: _region.text,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _info = 'حُفظ العنوان الضريبي';
    });
  }

  Future<void> _saveEnvironment(String value) async {
    await context.read<SettingsProvider>().updateZatca(environment: value);
    if (!mounted) return;
    setState(() => _info = 'حُفظت البيئة');
  }

  Future<void> _generateKey() async {
    final replace = _hasKey;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(replace ? 'استبدال المفتاح الحالي؟' : 'توليد مفتاح ختم جديد؟'),
        content: Text(
          replace
              ? 'الفواتير المختومة بالمفتاح القديم تبقى صالحة بالتحقق بمفتاحها '
                    'العام المحفوظ معها، لكن الفواتير الجديدة ستُوقّع بالمفتاح '
                    'الجديد. هل تريد المتابعة؟'
              : 'يُولّد مفتاح ECDSA P-256 على الجهاز ويُخزن مشفراً ولا يُصدَّر '
                    'بأي شكل. لا يتصل بأي خدمة.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(replace ? 'استبدال' : 'توليد'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      await _vault().generateKey();
      if (!mounted) return;
      setState(() {
        _hasKey = true;
        _error = null;
        _info = 'وُلّد المفتاح الجهازي وحُفظ مشفراً';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'تعذر توليد المفتاح: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteKey() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف مفتاح الختم؟'),
        content: const Text(
          'الفواتير المختومة سابقاً تبقى صالحة بالتحقق بمفاتيحها العامة '
          'المحفوظة معها، لكن لن تستطيع ختم فواتير جديدة حتى تولّد مفتاحاً '
          'آخر. هذا الإجراء لا يمكن التراجع عنه.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      await _vault().deleteKey();
      if (!mounted) return;
      setState(() {
        _hasKey = false;
        _info = 'حُذف المفتاح';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'تعذر حذف المفتاح: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveCsid() async {
    final value = _csid.text.trim();
    if (value.isEmpty) {
      setState(() => _error = 'أدخل رمز CSID أولاً');
      return;
    }
    setState(() => _busy = true);
    try {
      await _vault().writeCsid(value);
      _csid.clear();
      if (!mounted) return;
      setState(() {
        _hasCsid = true;
        _error = null;
        _info = 'حُفظ رمز CSID مشفراً — لا يُعرض مرة أخرى';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'تعذر حفظ الرمز: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteCsid() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف رمز CSID؟'),
        content: const Text(
          'لن تستطيع الإبلاغ للبوابة حتى تدخل رمزاً جديداً من بوابة فاتورة.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      await _vault().deleteCsid();
      if (!mounted) return;
      setState(() {
        _hasCsid = false;
        _info = 'حُذف الرمز';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'تعذر حذف الرمز: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final org = settings.org;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _statusBanner(scheme, org),
        const SizedBox(height: 14),
        _addressCard(scheme),
        const SizedBox(height: 14),
        _environmentCard(scheme, settings),
        const SizedBox(height: 14),
        _keyCard(scheme),
        const SizedBox(height: 14),
        _csidCard(scheme),
        const SizedBox(height: 14),
        Text(
          'حدود الشريحة الحالية: الفواتير المبسطة فقط (فاتورة وإشعارات دائن '
          'ومدين)، والتوقيع الرقمي الكامل XAdES-BES وتسجيل الجهاز لدى الهيئة '
          '(CSR/CSID) من بوابة فاتورة خارج نطاقها — الرمز يُدخل يدوياً هنا.',
          style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _statusBanner(ColorScheme scheme, OrgInfo org) {
    final vatOk = RegExp(r'^\d{15}$').hasMatch(org.vatNumber.trim());
    final nameOk = org.name.trim().isNotEmpty;
    final ok = nameOk && vatOk;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: ok
            ? scheme.primaryContainer.withValues(alpha: 0.35)
            : scheme.errorContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            ok ? Icons.verified_outlined : Icons.warning_amber_rounded,
            color: ok ? scheme.primary : scheme.error,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              ok
                  ? 'اسم المنشأة والرقم الضريبي مكتملان — الختم جاهز'
                  : 'أكمل اسم المنشأة والرقم الضريبي (15 رقماً يبدأ وينتهي '
                        'بـ3) في قسم «الملف التجاري» قبل الختم',
              style: TextStyle(
                fontSize: 12.5,
                color: ok ? scheme.primary : scheme.error,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _addressCard(ColorScheme scheme) {
    return _panelCard(
      scheme,
      title: 'العنوان الضريبي للبائع',
      subtitle: 'يدخل في XML الفاتورة الإلكترونية وفق مواصفة العنوان السعودي.',
      child: Column(
        children: [
          TextField(
            controller: _street,
            enabled: !_busy,
            decoration: AppThemeField.street,
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _building,
                  enabled: !_busy,
                  decoration: AppThemeField.building,
                  keyboardType: TextInputType.number,
                  maxLength: 4,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _plot,
                  enabled: !_busy,
                  decoration: AppThemeField.plot,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _district,
                  enabled: !_busy,
                  decoration: AppThemeField.district,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _city,
                  enabled: !_busy,
                  decoration: AppThemeField.city,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _postal,
                  enabled: !_busy,
                  decoration: AppThemeField.postal,
                  keyboardType: TextInputType.number,
                  maxLength: 5,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _region,
                  enabled: !_busy,
                  decoration: AppThemeField.region,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FilledButton.tonalIcon(
              onPressed: _busy ? null : _saveAddress,
              icon: const Icon(Icons.save_outlined, size: 18),
              label: const Text('حفظ العنوان'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _environmentCard(ColorScheme scheme, SettingsProvider settings) {
    return _panelCard(
      scheme,
      title: 'بيئة الإبلاغ',
      subtitle: 'تُستخدم عند إبلاغ بوابة فاتورة بالفواتير المبسطة المختومة.',
      child: DropdownButtonFormField<String>(
        value: settings.zatcaEnvironment,
        decoration: const InputDecoration(
          labelText: 'البيئة',
          border: OutlineInputBorder(),
        ),
        items: [
          for (final value in SettingsProvider.zatcaEnvironmentValues)
            DropdownMenuItem(
              value: value,
              child: Text(_environmentLabel(value)),
            ),
        ],
        onChanged: _busy ? null : (v) => v == null ? null : _saveEnvironment(v),
      ),
    );
  }

  String _environmentLabel(String value) => switch (value) {
    'compliance' => 'بيئة الامتثال (تجريبية)',
    'simulation' => 'بيئة المحاكاة',
    'production' => 'بيئة الإنتاج الرسمية',
    _ => value,
  };

  Widget _keyCard(ColorScheme scheme) {
    return _panelCard(
      scheme,
      title: 'مفتاح التوقيع الجهازي',
      subtitle: _hasKey
          ? 'مفتاح ECDSA P-256 محفوظ مشفراً على الجهاز ولا يُصدَّر.'
          : 'لا يوجد مفتاح بعد — يُولّد تلقائياً عند أول ختم، أو ولّده الآن.',
      child: Row(
        children: [
          Icon(
            _hasKey ? Icons.key_rounded : Icons.key_off_rounded,
            size: 18,
            color: _hasKey ? scheme.primary : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _hasKey ? 'المفتاح محفوظ ومشفر' : 'لا يوجد مفتاح',
              style: const TextStyle(fontSize: 12.5),
            ),
          ),
          TextButton(
            onPressed: _busy ? null : _generateKey,
            child: Text(_hasKey ? 'استبدال' : 'توليد مفتاح'),
          ),
          if (_hasKey)
            TextButton(
              onPressed: _busy ? null : _deleteKey,
              child: const Text('حذف'),
            ),
        ],
      ),
    );
  }

  Widget _csidCard(ColorScheme scheme) {
    return _panelCard(
      scheme,
      title: 'رمز CSID من بوابة فاتورة',
      subtitle: _hasCsid
          ? 'الرمز محفوظ مشفراً — لا يُعرض مرة أخرى بعد الإدخال.'
          : 'رمز الاعتماد الثنائي الآمن يصدره سجل جهازك لدى هيئة الزكاة '
                'والضريبة والجمارك من بوابة فاتورة.',
      child: Column(
        children: [
          TextField(
            controller: _csid,
            enabled: !_busy,
            obscureText: true,
            maxLines: 1,
            decoration: InputDecoration(
              labelText: _hasCsid
                  ? 'إدخال رمز جديد للاستبدال (اختياري)'
                  : 'الصق رمز CSID هنا',
              border: const OutlineInputBorder(),
              helperText: 'يُخزن مشفراً على الجهاز ولا يُعرض أو يُسجل في أي مكان',
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                _hasCsid
                    ? Icons.check_circle_outline
                    : Icons.radio_button_unchecked,
                size: 18,
                color: _hasCsid ? scheme.primary : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _hasCsid ? 'محفوظ' : 'غير محفوظ',
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
              FilledButton.tonalIcon(
                onPressed: _busy ? null : _saveCsid,
                icon: const Icon(Icons.enhanced_encryption_outlined, size: 18),
                label: const Text('حفظ الرمز'),
              ),
              if (_hasCsid)
                TextButton(
                  onPressed: _busy ? null : _deleteCsid,
                  child: const Text('حذف'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _panelCard(
    ColorScheme scheme, {
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(fontSize: 12, color: scheme.error),
            ),
          ],
          if (_info != null) ...[
            const SizedBox(height: 8),
            Text(
              _info!,
              style: TextStyle(fontSize: 12, color: scheme.primary),
            ),
          ],
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// تجميع حقول العنوان في مكان واحد لتقصير قائمة أعضاء الحالة.
abstract final class AppThemeField {
  static InputDecoration get street => const InputDecoration(
    labelText: 'الشارع',
    border: OutlineInputBorder(),
  );

  static InputDecoration get building => const InputDecoration(
    labelText: 'رقم المبنى',
    border: OutlineInputBorder(),
    counterText: '',
  );

  static InputDecoration get plot => const InputDecoration(
    labelText: 'رقم القسيمة',
    border: OutlineInputBorder(),
  );

  static InputDecoration get district => const InputDecoration(
    labelText: 'الحي',
    border: OutlineInputBorder(),
  );

  static InputDecoration get city => const InputDecoration(
    labelText: 'المدينة',
    border: OutlineInputBorder(),
  );

  static InputDecoration get postal => const InputDecoration(
    labelText: 'الرمز البريدي',
    border: OutlineInputBorder(),
    counterText: '',
  );

  static InputDecoration get region => const InputDecoration(
    labelText: 'المنطقة',
    border: OutlineInputBorder(),
  );
}
