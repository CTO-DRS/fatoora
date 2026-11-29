import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/settings_provider.dart';
import '../utils/app_theme.dart';
import '../widgets/currency_picker.dart';
import 'settings_screen.dart';

/// إعداد البداية: يتصل بتفضيلات التطبيق الحالية ويمكن إغلاقه واستئنافه.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  static const int _stepCount = 4;

  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  late final TextEditingController _addressController;
  late final TextEditingController _vatController;
  late final FocusNode _nameFocusNode;
  late String _currency;
  late PdfTemplate _template;
  late PdfPaperSize _paperSize;
  late int _step;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final settings = context.read<SettingsProvider>();
    _nameController = TextEditingController(text: settings.org.name);
    _phoneController = TextEditingController(text: settings.org.phone);
    _addressController = TextEditingController(text: settings.org.address);
    _vatController = TextEditingController(text: settings.org.vatNumber);
    _nameFocusNode = FocusNode(debugLabel: 'onboarding-business-name');
    _currency = settings.defaultCurrency;
    _template = settings.pdfTemplate;
    _paperSize = settings.pdfPaperSize;
    _step = settings.onboardingStep.clamp(0, _stepCount - 1);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _vatController.dispose();
    _nameFocusNode.dispose();
    super.dispose();
  }

  Future<void> _next() async {
    if (_saving) return;
    setState(() => _saving = true);
    final settings = context.read<SettingsProvider>();
    try {
      if (_step == 1) {
        await settings.updateOrg(
          name: _nameController.text.trim(),
          phone: _phoneController.text.trim(),
          address: _addressController.text.trim(),
          vatNumber: _vatController.text.trim(),
        );
      } else if (_step == 2) {
        await settings.updateDefaultCurrency(_currency);
        await settings.updatePdfOptions(
          template: _template,
          paperSize: _paperSize,
        );
      }
      if (_step == _stepCount - 1) {
        await settings.completeOnboarding();
        if (mounted && Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
        return;
      }
      final nextStep = _step + 1;
      await settings.saveOnboardingStep(nextStep);
      if (mounted) setState(() => _step = nextStep);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر حفظ الإعداد؛ حاول مرة أخرى.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _back() async {
    if (_step <= 0 || _saving) return;
    final previousStep = _step - 1;
    await context.read<SettingsProvider>().saveOnboardingStep(previousStep);
    if (mounted) setState(() => _step = previousStep);
  }

  Future<void> _later() async {
    if (_saving) return;
    await context.read<SettingsProvider>().deferOnboarding();
    if (mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _skip() async {
    if (_saving) return;
    await context.read<SettingsProvider>().completeOnboarding();
    if (mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _openBusinessSettings() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) =>
            const SettingsScreen(initialSection: SettingsSection.business),
      ),
    );
    if (!mounted) return;
    final org = context.read<SettingsProvider>().org;
    _nameController.text = org.name;
    _phoneController.text = org.phone;
    _addressController.text = org.address;
    _vatController.text = org.vatNumber;
    setState(() {});
  }

  Widget _heading(BuildContext context, String title, String description) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: theme.textTheme.headlineSmall),
        const SizedBox(height: 8),
        Text(description, style: theme.textTheme.bodyMedium),
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _buildWelcome(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(26),
            ),
            child: Icon(
              Icons.receipt_long_rounded,
              size: 44,
              color: scheme.primary,
            ),
          ),
        ),
        const SizedBox(height: 24),
        _heading(
          context,
          'لنجهّز فاتورة لنشاطك',
          'إعداد قصير يضبط البيانات التي تظهر على مستنداتك. يمكنك تخطيه أو المتابعة لاحقاً، وتبقى كل البيانات محفوظة على هذا الجهاز.',
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                _InfoLine(
                  icon: Icons.storefront_outlined,
                  text: 'بيانات المنشأة ورقمها الضريبي اختياريان.',
                ),
                SizedBox(height: 12),
                _InfoLine(
                  icon: Icons.description_outlined,
                  text: 'اختر العملة وقالب ومقاس تخطيط PDF.',
                ),
                SizedBox(height: 12),
                _InfoLine(
                  icon: Icons.lock_outline_rounded,
                  text: 'لا تُرسل هذه الإعدادات إلى خدمة خارجية.',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBusiness(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading(
          context,
          'بيانات المنشأة',
          'تُستخدم هذه التفاصيل في ترويسة ملفات PDF. الحقول اختيارية ويمكن تعديلها لاحقاً.',
        ),
        TextField(
          key: const ValueKey('onboarding-business-name'),
          controller: _nameController,
          focusNode: _nameFocusNode,
          textInputAction: TextInputAction.next,
          decoration: AppTheme.fieldOf(
            context,
            'اسم المنشأة أو المتجر',
            icon: Icons.storefront_outlined,
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _phoneController,
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.next,
          decoration: AppTheme.fieldOf(context, 'رقم الهاتف', icon: Icons.call),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _addressController,
          textInputAction: TextInputAction.next,
          decoration: AppTheme.fieldOf(
            context,
            'العنوان',
            icon: Icons.location_on_outlined,
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _vatController,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          decoration: AppTheme.fieldOf(
            context,
            'الرقم الضريبي',
            hint: 'اختياري — 15 رقماً عند انطباقه',
            icon: Icons.numbers_rounded,
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _saving ? null : _openBusinessSettings,
          icon: Icon(
            settings.org.logoPath.isEmpty
                ? Icons.add_photo_alternate_outlined
                : Icons.image_outlined,
          ),
          label: Text(
            settings.org.logoPath.isEmpty
                ? 'إضافة شعار اختياري'
                : 'إدارة شعار المنشأة',
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'تُحفظ صورة الشعار محلياً عبر إعدادات الملف التجاري.',
          style: TextStyle(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _paperOption({
    required BuildContext context,
    required PdfPaperSize size,
    required String title,
    required String description,
  }) {
    return RadioListTile<PdfPaperSize>(
      value: size,
      groupValue: _paperSize,
      onChanged: _saving
          ? null
          : (value) {
              if (value != null) setState(() => _paperSize = value);
            },
      title: Text(title),
      subtitle: Text(description),
      controlAffinity: ListTileControlAffinity.trailing,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    );
  }

  Widget _buildDocuments(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading(
          context,
          'العملة وتخطيط الفاتورة',
          'هذه الخيارات تملأ القيم الافتراضية للمستندات الجديدة، ويمكن تغييرها لاحقاً من الإعدادات.',
        ),
        Text(
          'العملة الافتراضية',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        CurrencyField(
          value: _currency,
          onChanged: (value) => setState(() => _currency = value),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<PdfTemplate>(
          value: _template,
          isExpanded: true,
          decoration: AppTheme.fieldOf(
            context,
            'قالب PDF',
            icon: Icons.description_outlined,
          ),
          items: [
            for (final template in PdfTemplate.values)
              DropdownMenuItem<PdfTemplate>(
                value: template,
                child: Text(
                  template.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: _saving
              ? null
              : (value) {
                  if (value != null) setState(() => _template = value);
                },
        ),
        const SizedBox(height: 18),
        Text('مقاس تخطيط PDF', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        _paperOption(
          context: context,
          size: PdfPaperSize.a4,
          title: 'A4 — 210 مم',
          description: 'صفحة مكتبية معتادة.',
        ),
        _paperOption(
          context: context,
          size: PdfPaperSize.thermal58mm,
          title: 'حراري — 58 مم',
          description: 'عرض إيصال PDF فقط؛ لا يختار أو يتصل بطابعة.',
        ),
        _paperOption(
          context: context,
          size: PdfPaperSize.thermal80mm,
          title: 'حراري — 80 مم',
          description: 'عرض إيصال PDF فقط؛ لا يختار أو يتصل بطابعة.',
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: scheme.secondaryContainer.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            'نسبة الضريبة تُحدد داخل كل فاتورة؛ لا يضيف هذا المعالج نسبة عامة جديدة.',
            style: TextStyle(color: scheme.onSecondaryContainer),
          ),
        ),
      ],
    );
  }

  Widget _buildFinish(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Icon(
            Icons.check_circle_outline_rounded,
            size: 68,
            color: scheme.primary,
          ),
        ),
        const SizedBox(height: 20),
        _heading(
          context,
          'الإعداد جاهز',
          'حُفظت اختياراتك على هذا الجهاز. يمكنك تعديلها لاحقاً من شاشة الإعدادات.',
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _InfoLine(
                  icon: Icons.currency_exchange_rounded,
                  text: 'العملة الافتراضية: ${settings.defaultCurrency}',
                ),
                const SizedBox(height: 12),
                _InfoLine(
                  icon: Icons.print_outlined,
                  text:
                      'المقاس المحفوظ يخص تخطيط PDF فقط؛ اتصال الطابعة واكتشافها غير متاحين هنا.',
                ),
                const SizedBox(height: 12),
                const _InfoLine(
                  icon: Icons.backup_outlined,
                  text:
                      'النسخ الاحتياطي المتاح يدوي من الإعدادات، ولا توجد جدولة أو مزامنة سحابية مفعّلة تلقائياً.',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'بعد المتابعة يمكنك إضافة أول عميل أو صنف، أو إنشاء فاتورة من الصفحة الرئيسية.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ],
    );
  }

  Widget _stepBody(BuildContext context) => switch (_step) {
    0 => _buildWelcome(context),
    1 => _buildBusiness(context),
    2 => _buildDocuments(context),
    _ => _buildFinish(context),
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final stepLabel = 'الخطوة ${_step + 1} من $_stepCount';
    return Scaffold(
      appBar: AppBar(
        title: const Text('إعداد فاتورة'),
        actions: [
          IconButton(
            tooltip: 'المتابعة لاحقاً',
            onPressed: _saving ? null : _later,
            icon: const Icon(Icons.schedule_rounded),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: FocusTraversalGroup(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      label: stepLabel,
                      value: '${_step + 1} من $_stepCount',
                      child: LinearProgressIndicator(
                        value: (_step + 1) / _stepCount,
                        minHeight: 6,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      stepLabel,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 680),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 180),
                        child: KeyedSubtree(
                          key: ValueKey<int>(_step),
                          child: _stepBody(context),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (_step > 0)
                      TextButton.icon(
                        onPressed: _saving ? null : _back,
                        icon: const Icon(Icons.arrow_back_rounded),
                        label: const Text('السابق'),
                      ),
                    TextButton(
                      onPressed: _saving ? null : _skip,
                      child: const Text('تخطي الإعداد'),
                    ),
                    FilledButton.icon(
                      onPressed: _saving ? null : _next,
                      icon: _saving
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              _step == _stepCount - 1
                                  ? Icons.check_rounded
                                  : Icons.arrow_forward_rounded,
                            ),
                      label: Text(
                        _saving
                            ? 'جارٍ الحفظ…'
                            : _step == _stepCount - 1
                            ? 'ابدأ الاستخدام'
                            : 'التالي',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 21, color: scheme.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
        ),
      ],
    );
  }
}
