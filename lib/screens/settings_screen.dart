import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import 'accounts_screen.dart';
import 'inventory_screen.dart';
import 'onboarding_screen.dart';
import 'scan_screen.dart';
import 'command_center_screen.dart';
import 'ai_provider_settings_section.dart';
import 'store_switcher_sheet.dart';
import 'training_mode_screen.dart';
import 'crash_reports_screen.dart';
import 'export_center_screen.dart';
import '../voice/wake_word_engine.dart';

import '../models/currency.dart';
import '../intelligence/backup_schedule_engine.dart';
import '../services/brand_identity_service.dart';
import '../security/access_control.dart';
import '../security/access_gate.dart';
import '../security/app_lock.dart';
import '../services/backup_service.dart';
import '../services/invoices_provider.dart';
import '../services/settings_provider.dart';
import '../intelligence/dark_theme_tuner.dart';
import '../utils/accessibility_engine.dart';
import '../utils/extended_accessibility_engine.dart';
import '../services/theme_provider.dart';
import '../sync/sync_engine.dart';
import '../utils/app_meta.dart';
import '../utils/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/currency_picker.dart';
import 'zatca_phase2_report_screen.dart';
import 'zatca_settings_panel.dart';
import 'shortcuts_help_screen.dart';

enum SettingsSection {
  business,
  zatca,
  documents,
  voice,
  ai,
  operations,
  security,
  appearance,
  backup,
  sync,
  about,
}

/// الصلاحية المطلوبة لفتح كل قسم إعدادات — أساس الحجب العميق:
/// بطاقات النظرة العامة تُرشّح حسب الدور، وفتح القسم مباشرة
/// (initialSection من أي شاشة) يُفحص أيضاً قبل عرض المحتوى.
/// القيمة null تعني القسم متاح للجميع (المظهر وحول التطبيق).
extension SettingsSectionPermission on SettingsSection {
  AppPermission? get requiredPermission => switch (this) {
    SettingsSection.business => AppPermission.manageSettings,
    SettingsSection.zatca => AppPermission.manageSettings,
    SettingsSection.documents => AppPermission.manageSettings,
    SettingsSection.voice => AppPermission.manageSettings,
    SettingsSection.ai => AppPermission.manageSettings,
    SettingsSection.operations => AppPermission.manageSettings,
    SettingsSection.security => AppPermission.manageSecurity,
    SettingsSection.backup => AppPermission.manageBackup,
    SettingsSection.sync => AppPermission.manageBackup,
    SettingsSection.appearance => null,
    SettingsSection.about => null,
  };
}

extension SettingsSectionPresentation on SettingsSection {
  String get title => switch (this) {
    SettingsSection.business => 'الملف التجاري',
    SettingsSection.zatca => 'الفاتورة الإلكترونية (ZATCA)',
    SettingsSection.documents => 'المستندات',
    SettingsSection.voice => 'الصوت والأوامر',
    SettingsSection.ai => 'الذكاء السحابي الاختياري',
    SettingsSection.operations => 'إدارة النشاط',
    SettingsSection.security => 'الأمان والخصوصية',
    SettingsSection.appearance => 'المظهر',
    SettingsSection.backup => 'البيانات والنسخ الاحتياطي',
    SettingsSection.sync => 'المزامنة الاختيارية',
    SettingsSection.about => 'حول التطبيق',
  };

  String get description => switch (this) {
    SettingsSection.business => 'بيانات المنشأة والرقم الضريبي والعملة',
    SettingsSection.zatca => 'ختم المرحلة الثانية والعنوان الضريبي وCSID',
    SettingsSection.documents => 'قوالب PDF ومقاس الورق وتنسيق الأرقام',
    SettingsSection.voice => 'تفعيل الميكروفون ووضع الاستماع',
    SettingsSection.ai => 'مزود Gemini أو OpenRouter ومفتاح API',
    SettingsSection.operations => 'المخزون والحسابات والمسح الضوئي',
    SettingsSection.security => 'قفل التطبيق وحماية المعاينة',
    SettingsSection.appearance => 'الوضع الليلي وخيارات العرض',
    SettingsSection.backup => 'تصدير البيانات واستعادتها',
    SettingsSection.sync => 'مزامنة سحابية (Supabase) أو عبر البريد',
    SettingsSection.about => 'الإصدار ومعلومات التطبيق',
  };

  IconData get icon => switch (this) {
    SettingsSection.business => Icons.storefront_outlined,
    SettingsSection.zatca => Icons.receipt_long_outlined,
    SettingsSection.documents => Icons.description_outlined,
    SettingsSection.voice => Icons.record_voice_over_outlined,
    SettingsSection.ai => Icons.cloud_outlined,
    SettingsSection.operations => Icons.tune_rounded,
    SettingsSection.security => Icons.shield_outlined,
    SettingsSection.appearance => Icons.palette_outlined,
    SettingsSection.backup => Icons.backup_outlined,
    SettingsSection.sync => Icons.sync_rounded,
    SettingsSection.about => Icons.info_outline_rounded,
  };
}

/// شاشة الإعدادات: بيانات المؤسسة (تظهر في ترويسة PDF)،
/// الوضع الليلي، وأدوات النسخ الاحتياطي والاستعادة.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.initialSection});

  final SettingsSection? initialSection;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _address;
  late final TextEditingController _vat;
  late final TextEditingController _email;
  late final TextEditingController _website;
  double? _a4MarginDraft;
  double? _thermalMarginDraft;
  double? _fontScaleDraft;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final org = context.read<SettingsProvider>().org;
    _name = TextEditingController(text: org.name);
    _phone = TextEditingController(text: org.phone);
    _address = TextEditingController(text: org.address);
    _vat = TextEditingController(text: org.vatNumber);
    _email = TextEditingController(text: org.email);
    _website = TextEditingController(text: org.website);
    // حالة النسخ التلقائي قد تكون تغيّرت بعد تشغيل المنسّق عند بدء التطبيق.
    context.read<SettingsProvider>().refreshAutoBackupStatus();
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    _vat.dispose();
    _email.dispose();
    _website.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _pickBrandLogo() async {
    final picked = await FilePicker.pickFile(
      type: FileType.image,
      allowedExtensions: const ['png', 'jpg', 'jpeg'],
    );
    final path = picked?.path;
    if (path == null) return;
    try {
      final stored = await BrandIdentityService.storeLogo(path);
      await context.read<SettingsProvider>().updateOrg(logoPath: stored.path);
      if (!mounted) return;
      _toast('حُفظ الشعار محلياً على هذا الجهاز');
      await _showBrandPalette(stored.palette);
    } on FormatException catch (error) {
      _toast(error.message);
    } catch (_) {
      _toast('تعذر حفظ الشعار؛ اختر PNG أو JPG بحجم لا يتجاوز 3 ميجابايت');
    }
  }

  Future<void> _removeBrandLogo() async {
    final settings = context.read<SettingsProvider>();
    final oldPath = settings.org.logoPath;
    await settings.updateOrg(logoPath: '');
    await BrandIdentityService.deleteStoredLogo(oldPath);
    _toast('تمت إزالة الشعار من ملفات PDF');
  }

  Future<void> _showBrandPalette(BrandColorPalette palette) async {
    final apply = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('اقتراح ألوان من الشعار'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'استُخرج اللونان الأساسي والثانوي محلياً، واقتُرح لون متناغم ثالث. '
              'يمكن تعديل اللونين بعد التطبيق.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 14),
            for (final entry in [
              ('أساسي', palette.primary),
              ('ثانوي', palette.secondary),
              ('متناغم', palette.accent),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: Color(entry.$2),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: Theme.of(dialogContext).dividerColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(entry.$1)),
                    Text('#${_hexColor(entry.$2)}'),
                  ],
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('ليس الآن'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('تطبيق اللونين'),
          ),
        ],
      ),
    );
    if (apply == true && mounted) {
      await context.read<SettingsProvider>().updatePdfOptions(
        headerColor: palette.primary,
        secondaryColor: palette.secondary,
      );
    }
  }

  Future<void> _editPdfColor(
    String title,
    int current, {
    required bool primary,
  }) async {
    final controller = TextEditingController(text: _hexColor(current));
    String? error;
    final selected = await showDialog<int>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                textCapitalization: TextCapitalization.characters,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9a-fA-F#]')),
                ],
                decoration: InputDecoration(
                  labelText: 'قيمة HEX',
                  prefixText: '#',
                  hintText: '059669',
                  errorText: error,
                ),
                onChanged: (_) => setDialogState(() => error = null),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                height: 38,
                decoration: BoxDecoration(
                  color: Color(current),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                final value = controller.text.replaceAll('#', '').trim();
                if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(value)) {
                  setDialogState(() => error = 'أدخل ست خانات HEX فقط');
                  return;
                }
                Navigator.pop(
                  dialogContext,
                  0xFF000000 | int.parse(value, radix: 16),
                );
              },
              child: const Text('حفظ اللون'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (selected == null || !mounted) return;
    await context.read<SettingsProvider>().updatePdfOptions(
      headerColor: primary ? selected : null,
      secondaryColor: primary ? null : selected,
    );
  }

  static String _hexColor(int value) =>
      (value & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();

  /// مشاركة ملف محفوظ عبر التطبيقات الأخرى (واتساب وغيرها).
  Future<void> _shareFile(String path, String title) async {
    try {
      await SharePlus.instance.share(
        ShareParams(files: [XFile(path)], title: title),
      );
    } catch (_) {
      _toast('تعذر مشاركة الملف');
    }
  }

  /// تبديل تفعيل النسخ التلقائي (v0.3.5).
  Future<void> _toggleAutoBackup(bool value) async {
    final settings = context.read<SettingsProvider>();
    await settings.updateAutoBackup(
      enabled: value,
      frequency: settings.autoBackupFrequency,
    );
    _toast(value ? 'تم تفعيل النسخ التلقائي' : 'تم إيقاف النسخ التلقائي');
  }

  /// تغيير تكرار النسخ التلقائي.
  Future<void> _setAutoBackupFrequency(AutoBackupFrequency freq) async {
    final settings = context.read<SettingsProvider>();
    await settings.updateAutoBackup(
      enabled: settings.autoBackupEnabled,
      frequency: freq,
    );
  }

  /// تشغيل نسخة تلقائية فوراً بغضّ النظر عن الاستحقاق.
  Future<void> _runAutoBackupNow() async {
    setState(() => _busy = true);
    try {
      final settings = context.read<SettingsProvider>();
      final result = await AutoBackupCoordinator.runNow(
        defaultCurrency: settings.defaultCurrency,
      );
      await settings.recordAutoBackupRun(result);
      _toast(result.ok ? 'تم إنشاء النسخة التلقائية' : (result.message ?? 'تعذر إنشاء النسخة'));
    } catch (_) {
      _toast('تعذر إنشاء النسخة التلقائية');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// تنسيق وقت آخر نسخة تلقائية للعرض (سنة/شهر/يوم ساعة:دقيقة).
  String _fmtAutoStamp(String? iso) {
    final at = DateTime.tryParse(iso ?? '');
    if (at == null) return '—';
    String p2(int v) => v.toString().padLeft(2, '0');
    return '${at.year}/${p2(at.month)}/${p2(at.day)} '
        '${p2(at.hour)}:${p2(at.minute)}';
  }

  /// تصدير نسخة JSON تشمل جميع جداول الأعمال المحفوظة في SQLite.
  Future<void> _exportJson() async {
    setState(() => _busy = true);
    try {
      final path = await BackupService.exportJson(
        defaultCurrency: context.read<SettingsProvider>().defaultCurrency,
      );
      _toast('تم حفظ النسخة الاحتياطية بنجاح');
      await _shareFile(path, 'نسخة احتياطية - فاتورة');
    } catch (_) {
      _toast('تعذر إنشاء النسخة الاحتياطية');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// استعادة نسخة احتياطية من ملف JSON على الجهاز.
  Future<void> _importJson() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('استعادة نسخة احتياطية'),
        content: const Text(
          'سيتم استبدال كل البيانات الحالية بمحتوى النسخة الاحتياطية. '
          'هل تريد المتابعة؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dCtx, true),
            child: const Text('متابعة'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      final path = file?.path;
      if (path == null) return;
      setState(() => _busy = true);
      final result = await BackupService.importFromJson(path);
      if (mounted) {
        if (result.defaultCurrency != null &&
            result.defaultCurrency!.isNotEmpty) {
          await context.read<SettingsProvider>().updateDefaultCurrency(
            result.defaultCurrency!,
          );
        }
        await context.read<InvoicesProvider>().load();
        await context.read<InvoicesProvider>().reloadRegistries();
      }
      _toast('تم استعادة ${result.documentCount} مستند بنجاح');
    } on FormatException {
      _toast('ملف النسخة الاحتياطية غير صالح');
    } catch (_) {
      _toast('تعذر استعادة النسخة الاحتياطية');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// تصدير قائمة المستندات كملف CSV.
  Future<void> _exportCsv() async {
    setState(() => _busy = true);
    try {
      final docs = context.read<InvoicesProvider>().allInvoices;
      if (docs.isEmpty) {
        _toast('لا توجد بيانات للتصدير');
        return;
      }
      final path = await BackupService.exportCsv(docs);
      _toast('تم تصدير ملف CSV بنجاح');
      await _shareFile(path, 'تصدير المستندات - فاتورة');
    } catch (_) {
      _toast('تعذر تصدير ملف CSV');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// تصدير نسخة احتياطية مشفرة بكلمة مرور (AES-256-GCM).
  Future<void> _exportEncrypted() async {
    final password = await _askPassword(
      title: 'كلمة مرور النسخة المشفرة',
      hint: '6 أحرف على الأقل — لن يمكن الاستعادة دونها',
    );
    if (password == null || password.trim().length < 6) {
      if (password != null) _toast('كلمة المرور يجب أن تكون 6 أحرف على الأقل');
      return;
    }
    setState(() => _busy = true);
    try {
      final path = await BackupService.exportEncrypted(
        password: password,
        defaultCurrency: context.read<SettingsProvider>().defaultCurrency,
      );
      _toast('تم إنشاء نسخة مشفرة بنجاح');
      await _shareFile(path, 'نسخة احتياطية مشفرة - فاتورة');
    } on ArgumentError {
      _toast('كلمة المرور قصيرة جداً');
    } catch (_) {
      _toast('تعذر إنشاء النسخة المشفرة');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// استعادة نسخة مشفرة.
  Future<void> _importEncrypted() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['ftrenc'],
      );
      final path = file?.path;
      if (path == null) return;
      final password = await _askPassword(
        title: 'كلمة مرور النسخة المشفرة',
        hint: 'الرمز المستخدم عند التصدير',
      );
      if (password == null) return;
      setState(() => _busy = true);
      final ok = await showDialog<bool>(
        context: context,
        builder: (dCtx) => AlertDialog(
          title: const Text('استعادة نسخة مشفرة'),
          content: const Text(
            'سيتم استبدال كل البيانات الحالية بمحتوى النسخة المشفرة. متابعة؟',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dCtx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dCtx, true),
              child: const Text('متابعة'),
            ),
          ],
        ),
      );
      if (ok != true) return;
      final result = await BackupService.importEncrypted(path, password);
      if (mounted) {
        if (result.defaultCurrency != null &&
            result.defaultCurrency!.isNotEmpty) {
          await context.read<SettingsProvider>().updateDefaultCurrency(
            result.defaultCurrency!,
          );
        }
        await context.read<InvoicesProvider>().load();
        await context.read<InvoicesProvider>().reloadRegistries();
      }
      _toast('تم استعادة ${result.documentCount} مستند من النسخة المشفرة');
    } on FormatException {
      _toast('كلمة المرور خاطئة أو الملف تالف');
    } catch (_) {
      _toast('تعذر استعادة النسخة المشفرة');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// حوار إدخال كلمة مرور.
  Future<String?> _askPassword({required String title, required String hint}) {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          autofocus: true,
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            hintText: hint,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dCtx, ctrl.text.trim()),
            child: const Text('تأكيد'),
          ),
        ],
      ),
    );
  }

  /// تعيين رمز القفل (يُخزن كتجزئة فقط).
  Future<void> _setLockPin() async {
    final settings = context.read<SettingsProvider>();
    final ctrl = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('رمز قفل التطبيق'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: ctrl,
              obscureText: true,
              keyboardType: TextInputType.number,
              autofocus: true,
              maxLength: 8,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                hintText: '4 أرقام على الأقل (يفضل 6)',
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'يُخزن الرمز كتجزئة فقط — لا يمكن استعادته إن نسيته',
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(dCtx).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dCtx, ctrl.text.trim()),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (result == null) return;
    if (AppLockService.pinStrength(result) < 2) {
      _toast('الرمز يجب أن يكون 4 أرقام على الأقل');
      return;
    }
    await settings.updateAppLock(
      pinHash: await AppLockService.hashPin(result),
      enabled: true,
    );
    // حجب المعاينة عند تفعيل القفل افتراضياً.
    await AppLockService.instance.hidePreview(true);
    await settings.updateAppLock(hideAppPreview: true);
    _toast('تم تفعيل قفل التطبيق');
  }

  /// إلغاء قفل التطبيق.
  Future<void> _disableLock() async {
    final settings = context.read<SettingsProvider>();
    await settings.updateAppLock(enabled: false, pinHash: '');
    await AppLockService.instance.hidePreview(false);
    await settings.updateAppLock(hideAppPreview: false);
    _toast('تم إلغاء القفل');
  }

  /// فتح شاشة المسح الضوئي.
  Future<void> _openScan() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ScanScreen(mode: 'invoice')),
    );
  }

  /// لوحة تخصيص كلمة السحرية (v0.3.16): حوار تعديل بتحقق فوري
  /// عبر [WakeWordEngine.validateCustomPhrase] — العبارة غير الصالحة
  /// لا تُحفظ أبداً، والصالحة تُنقى الفراغات ثم تُمرر للمزود.
  Future<void> _editWakePhrase(SettingsProvider settings) async {
    final controller = TextEditingController(
      text: settings.voiceWakePhrase,
    );
    String? error;
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('تخصيص كلمة السحرية'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: controller,
                autofocus: true,
                maxLength: WakeWordEngine.maxPhraseLength,
                decoration: InputDecoration(
                  labelText: 'العبارة المخصصة',
                  hintText: 'مثال: ${WakeWordEngine.defaultWakePhrase}',
                  errorText: error,
                  counterText: '',
                ),
                onChanged: (_) => setDialogState(() => error = null),
              ),
              const SizedBox(height: 6),
              Text(
                'كلمتان أو ثلاث تكفي («يا فاتورة»). يُطبَّع النطق العربي '
                'تلقائياً — التشكيل والألف والتاء المربوطة لا تمنع المطابقة.',
                style: TextStyle(
                  fontSize: 11,
                  color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            TextButton(
              onPressed: () {
                final saved = controller.text.trim();
                final err = WakeWordEngine.validateCustomPhrase(saved);
                if (err != null) {
                  setDialogState(() => error = err);
                  return;
                }
                Navigator.pop(ctx, saved);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    if (saved != null && saved.isNotEmpty) {
      await settings.updateVoiceOptions(wakePhrase: saved);
      if (mounted) _toast('أصبحت كلمة السحرية: «$saved»');
    }
    controller.dispose();
  }

  Future<void> _openOnboarding() async {
    await context.read<SettingsProvider>().prepareOnboardingFromSettings();
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const OnboardingScreen()),
    );
  }

  Widget _buildOverview(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final width = MediaQuery.sizeOf(context).width;
    final columns = width >= 760 ? 3 : (width < 350 ? 1 : 2);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: AppTheme.primaryGradient,
            borderRadius: BorderRadius.circular(22),
            boxShadow: AppTheme.softShadow(alpha: 0.16),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: const Icon(Icons.tune_rounded, color: Colors.white),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'كل شيء في مكانه',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      'اختر القسم الذي تريد ضبطه',
                      style: TextStyle(color: Colors.white, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: Theme.of(context).colorScheme.primaryContainer,
              child: Icon(
                Icons.tour_outlined,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            title: const Text('معالج الإعداد الأولي'),
            subtitle: Text(
              settings.onboardingCompleted
                  ? 'راجع بيانات المنشأة وتفضيلات المستندات'
                  : 'استكمال الإعداد المحفوظ — الخطوة ${settings.onboardingStep + 1}',
            ),
            trailing: const Icon(Icons.arrow_forward_rounded),
            onTap: _openOnboarding,
          ),
        ),
        const SizedBox(height: 16),
        Builder(
          builder: (gridCtx) {
            final session = gridCtx.watch<AccessSession>();
            final visibleSections = [
              for (final s in SettingsSection.values)
                if (s.requiredPermission == null ||
                    session.can(s.requiredPermission!))
                  s,
            ];
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: visibleSections.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                mainAxisExtent: 148,
              ),
              itemBuilder: (context, index) {
                final section = visibleSections[index];
                return _SettingsCategoryCard(
                  section: section,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => SettingsScreen(initialSection: section),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }

  Widget _buildSectionContent(BuildContext context) {
    // الحجب العميق للقسم: الفتح المباشر من أي شاشة يُفحص هنا
    // قبل بناء أي محتوى، فلا يظهر شيء من قسم بلا صلاحية.
    final section = widget.initialSection;
    final requiredPermission = section?.requiredPermission;
    if (section != null &&
        requiredPermission != null &&
        !context.watch<AccessSession>().can(requiredPermission)) {
      return NoPermissionPanel(
        permission: requiredPermission,
        title: 'هذا القسم يحتاج صلاحية أعلى',
        compact: true,
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final settings = context.watch<SettingsProvider>();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        if (widget.initialSection == SettingsSection.zatca) ...[
          _Section(
            title: 'الفاتورة الإلكترونية — المرحلة الثانية',
            subtitle:
                'الختم المحلي للفواتير المبسطة (XML وبصمة وتوقيع ورمز QR '
                'بوسوم 1-9)، والإبلاغ الاختياري لبوابة فاتورة بموافقة صريحة '
                'لكل فاتورة. الاسم والرقم الضريبي يُقرآن من الملف التجاري.',
            child: const ZatcaSettingsPanel(),
          ),
          const SizedBox(height: 16),
          _Section(
            title: 'تقرير ZATCA مرحلة 2',
            subtitle:
                'عرض وتصدير تقرير الفواتير المختومة بحالاتها (مُبلّغ/مُخلّص/ملغى) '
                'وصيغ XML و CSV للمحاسب.',
            child: Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: scheme.outlineVariant),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Icon(Icons.assessment_rounded, color: const Color(0xFF0F766E), size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'تقرير الفواتير المختومة',
                            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                          ),
                          Text(
                            'ملخص ضريبي + تفاصيل كل فاتورة + تصدير XML/CSV.',
                            style: TextStyle(
                              fontSize: 11,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0F766E),
                      ),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const ZatcaPhase2ReportScreen(),
                        ),
                      ),
                      icon: const Icon(Icons.open_in_new_rounded, size: 18),
                      label: const Text('فتح'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        if (widget.initialSection == SettingsSection.business) ...[
          _Section(
            title: 'بيانات المؤسسة',
            subtitle: 'تظهر هذه البيانات في ترويسة كل ملف PDF بدل النص العام.',
            child: Column(
              children: [
                // مبدّل المتاجر المتعددة — كل متجر بهويته وبياناته المنفصلة.
                Card(
                  elevation: 0,
                  color: const Color(0x140F766E),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: const BorderSide(color: Color(0x3312B886)),
                  ),
                  child: ListTile(
                    leading: const Icon(Icons.storefront_rounded,
                        color: Color(0xFF0F766E)),
                    title: const Text('المتاجر المتعددة',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: const Text(
                        'كل متجر بهويته وبياناته المنفصلة — بدّل بين متاجرك',
                        style: TextStyle(fontSize: 11)),
                    trailing: const Icon(Icons.chevron_right_rounded,
                        color: Color(0xFF0F766E)),
                    onTap: () => showStoreSwitcherSheet(context),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _name,
                  onChanged: (v) =>
                      context.read<SettingsProvider>().updateOrg(name: v),
                  decoration: AppTheme.fieldOf(context, 'اسم المؤسسة / المتجر'),
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _phone,
                  onChanged: (v) =>
                      context.read<SettingsProvider>().updateOrg(phone: v),
                  decoration: AppTheme.fieldOf(
                    context,
                    'رقم الهاتف',
                    hint: 'اختياري',
                  ),
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _address,
                  onChanged: (v) =>
                      context.read<SettingsProvider>().updateOrg(address: v),
                  decoration: AppTheme.fieldOf(
                    context,
                    'العنوان',
                    hint: 'اختياري',
                  ),
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _email,
                  onChanged: (v) =>
                      context.read<SettingsProvider>().updateOrg(email: v),
                  decoration: AppTheme.fieldOf(
                    context,
                    'البريد الإلكتروني',
                    hint: 'اختياري',
                  ),
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _website,
                  onChanged: (v) =>
                      context.read<SettingsProvider>().updateOrg(website: v),
                  decoration: AppTheme.fieldOf(
                    context,
                    'الموقع الإلكتروني',
                    hint: 'اختياري — مثال: example.com',
                  ),
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _vat,
                  onChanged: (v) =>
                      context.read<SettingsProvider>().updateOrg(vatNumber: v),
                  decoration: AppTheme.fieldOf(
                    context,
                    'الرقم الضريبي (15 رقماً)',
                    hint: 'اختياري — يفعّل رمز QR الضريبي في الفواتير',
                  ),
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                ),
                const SizedBox(height: 14),
                Consumer<SettingsProvider>(
                  builder: (context, settings, _) {
                    final logoBytes = settings.logoBytes;
                    return Row(
                      children: [
                        Container(
                          width: 62,
                          height: 62,
                          padding: const EdgeInsets.all(5),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: scheme.outlineVariant),
                          ),
                          child: logoBytes == null
                              ? Icon(
                                  Icons.storefront_outlined,
                                  color: scheme.onSurfaceVariant,
                                )
                              : Image.memory(
                                  logoBytes,
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, _, _) => Icon(
                                    Icons.broken_image_outlined,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'شعار المنشأة',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                              Text(
                                'يُحفظ داخل التطبيق ويُضمّن في PDF',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                              Wrap(
                                spacing: 4,
                                children: [
                                  TextButton.icon(
                                    onPressed: _pickBrandLogo,
                                    icon: const Icon(Icons.upload_file_rounded),
                                    label: Text(
                                      logoBytes == null
                                          ? 'اختيار شعار'
                                          : 'تغيير',
                                    ),
                                  ),
                                  if (logoBytes != null)
                                    TextButton.icon(
                                      onPressed: _removeBrandLogo,
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                      ),
                                      label: const Text('إزالة'),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          _Section(
            title: 'العملة الافتراضية',
            subtitle:
                'تُعبأ تلقائياً في المستندات الجديدة — ويمكن تغييرها لكل مستند.',
            child: Column(
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => showCurrencyPicker(
                    context,
                    current: context.read<SettingsProvider>().defaultCurrency,
                    onSelected: (v) => context
                        .read<SettingsProvider>()
                        .updateDefaultCurrency(v),
                  ),
                  child: Consumer<SettingsProvider>(
                    builder: (context, settings, _) {
                      final cur = settings.defaultCurrency;
                      final c = CurrencyCatalog.find(cur);
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 13,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: scheme.outlineVariant),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.currency_exchange_rounded,
                              size: 19,
                              color: scheme.primary,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    c?.nameAr ??
                                        (cur.isEmpty ? 'بدون عملة محددة' : cur),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  Text(
                                    c == null
                                        ? 'عملة حرة'
                                        : '${c.code} • رمز العرض: ${c.symbol}',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.expand_more_rounded,
                              size: 19,
                              color: scheme.onSurfaceVariant,
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (widget.initialSection == SettingsSection.documents) ...[
          _Section(
            title: 'قالب ملفات PDF',
            subtitle:
                'اختر القالب المفضل — يُطبق على كل الفواتير والتقارير المصدرة.',
            child: Consumer<SettingsProvider>(
              builder: (context, settings, _) {
                return Column(
                  children: [
                    for (final t in PdfTemplate.values)
                      RadioListTile<PdfTemplate>(
                        contentPadding: EdgeInsets.zero,
                        value: t,
                        groupValue: settings.pdfTemplate,
                        title: Text(
                          t.label,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5,
                          ),
                        ),
                        subtitle: Text(
                          t.hint,
                          style: const TextStyle(fontSize: 11),
                        ),
                        onChanged: (v) {
                          if (v != null) {
                            settings.updatePdfOptions(template: v);
                          }
                        },
                      ),
                    const Divider(height: 18),
                    const Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        'مقاس ورق الفاتورة',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    for (final size in PdfPaperSize.values)
                      RadioListTile<PdfPaperSize>(
                        contentPadding: EdgeInsets.zero,
                        value: size,
                        groupValue: settings.pdfPaperSize,
                        title: Text(
                          size.label,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5,
                          ),
                        ),
                        subtitle: Text(
                          size.hint,
                          style: const TextStyle(fontSize: 11),
                        ),
                        onChanged: (value) {
                          if (value != null) {
                            settings.updatePdfOptions(paperSize: value);
                          }
                        },
                      ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'عمود الوحدة منفصل عن الكمية',
                        style: TextStyle(fontSize: 12.5),
                      ),
                      value: settings.showUnitColumn,
                      onChanged: (v) =>
                          settings.updatePdfOptions(showUnitColumn: v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'إظهار أعمدة الجملة عند توفر بياناتها',
                        style: TextStyle(fontSize: 12.5),
                      ),
                      value: settings.showWholesaleColumns,
                      onChanged: (v) =>
                          settings.updatePdfOptions(showWholesaleColumns: v),
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 16),

          _Section(
            title: 'هوية PDF والقراءة',
            subtitle: 'خصص ألوان الفواتير والتقارير وهوامش الورق وحجم النص.',
            child: Consumer<SettingsProvider>(
              builder: (context, settings, _) {
                final a4Margin = (_a4MarginDraft ?? settings.a4MarginMm).clamp(
                  3.0,
                  24.0,
                );
                final thermalMargin =
                    (_thermalMarginDraft ?? settings.thermalMarginMm).clamp(
                      1.0,
                      8.0,
                    );
                final fontScale = (_fontScaleDraft ?? settings.fontScale).clamp(
                  0.8,
                  1.4,
                );
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: Color(settings.headerColor),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: scheme.outlineVariant),
                        ),
                      ),
                      title: const Text('اللون الأساسي'),
                      subtitle: Text(
                        '#${_hexColor(settings.headerColor)} · تعديل يدوي',
                      ),
                      trailing: const Icon(Icons.edit_outlined),
                      onTap: () => _editPdfColor(
                        'اللون الأساسي للفواتير والتقارير',
                        settings.headerColor,
                        primary: true,
                      ),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: Color(settings.secondaryColor),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: scheme.outlineVariant),
                        ),
                      ),
                      title: const Text('اللون الثانوي'),
                      subtitle: Text(
                        '#${_hexColor(settings.secondaryColor)} · تعديل يدوي',
                      ),
                      trailing: const Icon(Icons.edit_outlined),
                      onTap: () => _editPdfColor(
                        'اللون الثانوي للفواتير والتقارير',
                        settings.secondaryColor,
                        primary: false,
                      ),
                    ),
                    const Divider(height: 18),
                    Text('هامش صفحات A4: ${a4Margin.toStringAsFixed(1)} مم'),
                    Slider(
                      value: a4Margin.toDouble(),
                      min: 3,
                      max: 24,
                      divisions: 42,
                      label: '${a4Margin.toStringAsFixed(1)} مم',
                      onChanged: (value) =>
                          setState(() => _a4MarginDraft = value),
                      onChangeEnd: (value) async {
                        await context.read<SettingsProvider>().updatePdfOptions(
                          a4MarginMm: value,
                        );
                        if (mounted) setState(() => _a4MarginDraft = null);
                      },
                    ),
                    Text(
                      'هامش الإيصال الحراري: ${thermalMargin.toStringAsFixed(1)} مم',
                    ),
                    Slider(
                      value: thermalMargin.toDouble(),
                      min: 1,
                      max: 8,
                      divisions: 14,
                      label: '${thermalMargin.toStringAsFixed(1)} مم',
                      onChanged: (value) =>
                          setState(() => _thermalMarginDraft = value),
                      onChangeEnd: (value) async {
                        await context.read<SettingsProvider>().updatePdfOptions(
                          thermalMarginMm: value,
                        );
                        if (mounted) setState(() => _thermalMarginDraft = null);
                      },
                    ),
                    Text('مقياس حجم الخط: ${(fontScale * 100).round()}%'),
                    Slider(
                      value: fontScale.toDouble(),
                      min: 0.8,
                      max: 1.4,
                      divisions: 6,
                      label: '${(fontScale * 100).round()}%',
                      onChanged: (value) =>
                          setState(() => _fontScaleDraft = value),
                      onChangeEnd: (value) async {
                        await context.read<SettingsProvider>().updatePdfOptions(
                          fontScale: value,
                        );
                        if (mounted) setState(() => _fontScaleDraft = null);
                      },
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 16),

          _Section(
            title: 'عرض الأرقام',
            subtitle: 'للعرض فقط — لا يؤثر على القيم المخزنة أو الحسابات.',
            child: Consumer<SettingsProvider>(
              builder: (context, settings, _) {
                return Row(
                  children: [
                    Expanded(
                      child: SegmentedButton<DigitStyle>(
                        segments: const [
                          ButtonSegment(
                            value: DigitStyle.western,
                            label: Text('123456789'),
                          ),
                          ButtonSegment(
                            value: DigitStyle.arabicIndic,
                            label: Text('١٢٣٤٥٦٧٨٩'),
                          ),
                        ],
                        selected: {settings.digitStyle},
                        onSelectionChanged: (s) =>
                            settings.updateDigitStyle(s.first),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (widget.initialSection == SettingsSection.voice) ...[
          _Section(
            title: 'الصوت والأوامر',
            subtitle:
                'تحكم في إتاحة الميكروفون وطريقة الاستماع في مركز الأوامر.',
            child: Consumer<SettingsProvider>(
              builder: (context, settings, _) => Column(
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: Icon(
                      Icons.mic_none_rounded,
                      color: scheme.primary,
                    ),
                    title: const Text(
                      'تفعيل الأوامر الصوتية',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: const Text(
                      'إظهار إمكانية تحويل الكلام إلى أمر أو بحث',
                      style: TextStyle(fontSize: 11.5),
                    ),
                    value: settings.voiceCommandsEnabled,
                    onChanged: (value) =>
                        settings.updateVoiceOptions(enabled: value),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: Icon(
                      Icons.hearing_rounded,
                      color: scheme.primary,
                    ),
                    title: const Text(
                      'تذكّر وضع الاستماع المستمر',
                      style: TextStyle(fontSize: 12.5),
                    ),
                    subtitle: const Text(
                      'يظل الميكروفون مفتوحاً بين الأوامر عند اختيار هذا الوضع',
                      style: TextStyle(fontSize: 11),
                    ),
                    value: settings.voiceContinuous,
                    onChanged: settings.voiceCommandsEnabled
                        ? (value) =>
                              settings.updateVoiceOptions(continuous: value)
                        : null,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: Icon(
                      Icons.record_voice_over_rounded,
                      color: scheme.primary,
                    ),
                    // v0.3.16: العبارة المعروضة هي المخصصة الحالية لا الثابتة.
                    title: Text(
                      'بوابة كلمة السحرية «${settings.voiceWakePhrase}»',
                      style: const TextStyle(fontSize: 12.5),
                    ),
                    subtitle: const Text(
                      'لا يمرّ أمر صوتي إلا إذا تضمن العبارة — يمنع ملء مركز '
                      'الأوامر بكلام المحيط في الاستماع المستمر',
                      style: TextStyle(fontSize: 11),
                    ),
                    value: settings.voiceWakeWord,
                    onChanged: settings.voiceCommandsEnabled
                        ? (value) =>
                              settings.updateVoiceOptions(wakeWord: value)
                        : null,
                  ),
                  // لوحة تخصيص العبارة (v0.3.16): زر تغيير + إرجاع
                  // الافتراضية عندما تكون العبارة مخصصة فعلاً.
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      children: [
                        Icon(
                          Icons.tune_rounded,
                          size: 18,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'العبارة الحالية: «${settings.voiceWakePhrase}»',
                            style: const TextStyle(fontSize: 11.5),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        TextButton(
                          onPressed: settings.voiceCommandsEnabled
                              ? () => _editWakePhrase(settings)
                              : null,
                          child: const Text('تغيير'),
                        ),
                        if (settings.voiceWakePhrase !=
                            WakeWordEngine.defaultWakePhrase)
                          TextButton(
                            onPressed: settings.voiceCommandsEnabled
                                ? () => settings.updateVoiceOptions(
                                      wakePhrase:
                                          WakeWordEngine.defaultWakePhrase,
                                    )
                                : null,
                            child: const Text('الافتراضية'),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'تعتمد دقة التعرّف وتوفّر العمل دون إنترنت على خدمة الكلام وإعدادات جهازك.',
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          _Section(
            title: 'مركز الأوامر',
            subtitle: 'ابحث في البيانات أو ابدأ أمراً عربياً كتابةً أو بالصوت.',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.terminal_rounded, color: scheme.primary),
              title: const Text('فتح مركز الأوامر والبحث'),
              trailing: const Icon(Icons.chevron_left_rounded),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const CommandCenterScreen()),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (widget.initialSection == SettingsSection.ai) ...[
          _Section(
            title: 'شرح سحابي تكميلي',
            subtitle:
                'اختياري بالكامل؛ المبالغ والحسابات تبقى محلية. '
                'سيظهر نص الإرسال كاملاً للمراجعة قبل كل طلب.',
            child: const AiProviderSettingsSection(),
          ),
          const SizedBox(height: 16),
        ],
        if (widget.initialSection == SettingsSection.operations) ...[
          _Section(
            title: 'المخزون والمشتريات',
            subtitle: 'الموردون ومشترياتهم وأرصدة الأصناف وإعادة التموين.',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.inventory_2_outlined),
              title: const Text('فتح المخزون والمشتريات'),
              trailing: const Icon(Icons.chevron_left_rounded),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const InventoryScreen()),
              ),
            ),
          ),
          const SizedBox(height: 16),

          _Section(
            title: 'دليل الحسابات ومراكز التكلفة',
            subtitle:
                'الشجرة المحاسبية الكاملة (أصول، التزامات، حقوق ملكية، '
                'إيرادات، مصروفات) — أضف حسابات مخصصة وفعّل مراكز التكلفة '
                'للتقارير المالية المتوازنة.',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.account_tree_outlined, color: scheme.primary),
              title: const Text('فتح دليل الحسابات ومراكز التكلفة'),
              subtitle: const Text(
                'القيود المزدوجة المتوازنة تُبنى تلقائياً لكل مستند — '
                'القوائم المالية تظهر في مركز التقارير',
                style: TextStyle(fontSize: 11.5),
              ),
              trailing: const Icon(Icons.chevron_left_rounded),
              onTap: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const AccountsScreen())),
            ),
          ),
          const SizedBox(height: 16),

          _Section(
            title: 'وضع التدريب',
            subtitle:
                'جرّب كل الميزات ببيانات تجريبية في متجر معزول — '
                'بياناتك الحقيقية لا تُلمس إطلاقاً.',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.school_rounded, color: scheme.primary),
              title: const Text('دخول وضع التدريب'),
              subtitle: const Text(
                '8 أصناف و5 عملاء و6 مستندات جاهزة في متجر تدريبي '
                'مستقل بقاعدة بيانات خاصة',
                style: TextStyle(fontSize: 11.5),
              ),
              trailing: const Icon(Icons.chevron_left_rounded),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const TrainingModeScreen()),
              ),
            ),
          ),
          const SizedBox(height: 16),

          _Section(
            title: 'المسح الضوئي والذكاء في الإدخال',
            subtitle:
                'مسح الفواتير بالكاميرا وقراءة قوائم الجرد اليدوية — '
                'القراءة على الجهاز مباشرة ولا يُرفع شيء للإنترنت.',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                Icons.document_scanner_outlined,
                color: scheme.primary,
              ),
              title: const Text('مسح فاتورة بالكاميرا'),
              subtitle: const Text(
                'التقط صورة الفاتورة وسيستخرج التطبيق الأصناف والكميات '
                'والأسعار للمراجعة قبل الاستيراد',
                style: TextStyle(fontSize: 11.5),
              ),
              trailing: const Icon(Icons.chevron_left_rounded),
              onTap: _openScan,
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (widget.initialSection == SettingsSection.security) ...[
          _Section(
            title: 'قفل التطبيق والأمان',
            subtitle:
                'حماية بياناتك برمز أو بصمة، مع إخفاء المحتوى من معاينة التطبيقات.',
            child: Consumer<SettingsProvider>(
              builder: (context, settings, _) {
                return Column(
                  children: [
                    if (!settings.appLockConfigured)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.lock_outline_rounded,
                          color: scheme.primary,
                        ),
                        title: const Text('تعيين رمز القفل'),
                        subtitle: const Text(
                          'رمز رقمي يُخزن كتجزئة فقط + بصمة إن دعم جهازك',
                          style: TextStyle(fontSize: 11.5),
                        ),
                        trailing: const Icon(Icons.chevron_left_rounded),
                        onTap: _setLockPin,
                      )
                    else ...[
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        secondary: Icon(
                          Icons.lock_outline_rounded,
                          color: scheme.primary,
                        ),
                        title: const Text(
                          'قفل التطبيق',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(
                          settings.appLockEnabled
                              ? 'مُفعّل — يُفتح بالبصمة أو الرمز'
                              : 'مُعطّل — الرمز محفوظ',
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        value: settings.appLockEnabled,
                        onChanged: (v) => settings.updateAppLock(enabled: v),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        secondary: Icon(
                          Icons.visibility_off_outlined,
                          color: scheme.primary,
                        ),
                        title: const Text(
                          'إخفاء المحتوى من معاينة التطبيقات',
                          style: TextStyle(fontSize: 12.5),
                        ),
                        value: settings.hideAppPreview,
                        onChanged: (v) {
                          settings.updateAppLock(hideAppPreview: v);
                          AppLockService.instance.hidePreview(v);
                        },
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.timer_outlined,
                          color: scheme.primary,
                        ),
                        title: const Text('مهلة القفل التلقائي'),
                        trailing: DropdownButton<int>(
                          value: settings.autoLockSeconds,
                          items: const [
                            DropdownMenuItem(
                              value: 30,
                              child: Text('30 ثانية'),
                            ),
                            DropdownMenuItem(value: 60, child: Text('دقيقة')),
                            DropdownMenuItem(
                              value: 180,
                              child: Text('3 دقائق'),
                            ),
                            DropdownMenuItem(
                              value: 300,
                              child: Text('5 دقائق'),
                            ),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              settings.updateAppLock(autoLockSeconds: v);
                            }
                          },
                        ),
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.no_encryption_outlined,
                          color: scheme.error,
                        ),
                        title: const Text('إلغاء القفل نهائياً'),
                        onTap: _disableLock,
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 16),
          const _Section(
            title: 'المستخدمون والصلاحيات',
            subtitle:
                'أدوار محلية: المالك يرى كل شيء، والمحاسب والمبيعات يرون ما يخصهم، والمشاهدة فقط قراءة.',
            child: _UsersManagerCard(),
          ),
          const SizedBox(height: 16),
        ],
        if (widget.initialSection == SettingsSection.appearance) ...[
          _Section(
            title: 'المظهر',
            child: Consumer<ThemeProvider>(
              builder: (context, theme, _) {
                return Column(
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      secondary: Icon(
                        theme.isDark ? Icons.dark_mode : Icons.light_mode,
                        color: scheme.primary,
                      ),
                      title: const Text(
                        'الوضع الليلي',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(
                        theme.isDark
                            ? 'مُفعّل — مظهر داكن مريح للعين'
                            : 'مُعطّل — مظهر فاتح',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      value: theme.isDark,
                      onChanged: (v) => theme.set(v),
                    ),
                    // مستوى تباين الوضع الداكن (يظهر فقط في الوضع الداكن).
                    if (theme.isDark) ...[
                      const Divider(height: 20),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            Icon(
                              Icons.contrast_rounded,
                              size: 18,
                              color: scheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'مستوى تباين الوضع الداكن',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: scheme.onSurface,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final level in DarkContrastLevel.values)
                            _ContrastChip(
                              level: level,
                              selected: theme.darkContrast == level,
                              onTap: () => theme.setDarkContrast(level),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        theme.darkContrast.description,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: scheme.onSurfaceVariant,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (widget.initialSection == SettingsSection.appearance) ...[
          _AccessibilitySettingsCard(),
          const SizedBox(height: 16),
        ],
        if (widget.initialSection == SettingsSection.backup) ...[
          _Section(
            title: 'النسخ الاحتياطي التلقائي',
            subtitle:
                'نسخة صامتة عند بدء التطبيق وفق التكرار المختار — بلا إنترنت.',
            child: Column(
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: settings.autoBackupEnabled,
                  onChanged: _busy ? null : _toggleAutoBackup,
                  activeColor: scheme.primary,
                  title: const Text('تفعيل النسخ التلقائي'),
                  subtitle: Text(
                    BackupScheduleEngine.humanizeDue(
                      frequency: settings.autoBackupFrequency,
                      lastRunIso: settings.autoBackupLastRunIso,
                      now: DateTime.now(),
                    ),
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ),
                if (settings.autoBackupEnabled) ...[
                  for (final freq in const [
                    AutoBackupFrequency.daily,
                    AutoBackupFrequency.weekly,
                    AutoBackupFrequency.monthly,
                  ])
                    RadioListTile<AutoBackupFrequency>(
                      contentPadding: EdgeInsets.zero,
                      value: freq,
                      groupValue: settings.autoBackupFrequency,
                      onChanged: _busy
                          ? null
                          : (v) {
                              if (v != null) _setAutoBackupFrequency(v);
                            },
                      activeColor: scheme.primary,
                      dense: true,
                      title: Text(
                        freq.arabicName,
                        style: const TextStyle(fontSize: 13.5),
                      ),
                    ),
                ],
                // حالة آخر تشغيل — نجاح أو فشل مع الوقت والمسار.
                if (settings.autoBackupLastRunOk != null)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: (settings.autoBackupLastRunOk == true
                              ? Colors.green
                              : Colors.orange)
                          .withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: (settings.autoBackupLastRunOk == true
                                ? Colors.green
                                : Colors.orange)
                            .withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text(
                      settings.autoBackupLastRunOk == true
                          ? 'آخر نسخة تلقائية: '
                              '${_fmtAutoStamp(settings.autoBackupLastRunIso)}'
                          : (settings.autoBackupLastRunMsg ??
                              'فشل آخر تشغيل تلقائي'),
                      style: const TextStyle(fontSize: 11.5, height: 1.4),
                    ),
                  ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.play_circle_outline,
                    color: scheme.primary,
                  ),
                  title: const Text('تشغيل نسخة تلقائية الآن'),
                  subtitle: const Text(
                    'إنشاء نسخة فورية بغضّ النظر عن موعد الاستحقاق',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  trailing: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.chevron_left),
                  onTap: _busy ? null : _runAutoBackupNow,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _Section(
            title: 'النسخ الاحتياطي والبيانات',
            subtitle:
                'كل البيانات تُحفظ محلياً على جهازك — صدّرها دورياً حتى لا تفقد أي شيء.',
            child: Column(
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.backup_outlined, color: scheme.primary),
                  title: const Text('تصدير نسخة احتياطية (JSON)'),
                  subtitle: const Text(
                    'ملف شامل لكل المستندات والأصناف — يمكنك مشاركته فوراً',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  trailing: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.chevron_left),
                  onTap: _busy ? null : _exportJson,
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.restore_outlined, color: scheme.primary),
                  title: const Text('استعادة نسخة احتياطية'),
                  subtitle: const Text(
                    'اختيار ملف JSON واستبدال البيانات الحالية به',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  trailing: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.chevron_left),
                  onTap: _busy ? null : _importJson,
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.table_view_outlined,
                    color: scheme.primary,
                  ),
                  title: const Text('تصدير المستندات (CSV)'),
                  subtitle: const Text(
                    'جدول ملخص لكل المستندات يفتح في Excel — محمي من حقن الصيغ',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  trailing: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.chevron_left),
                  onTap: _busy ? null : _exportCsv,
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.enhanced_encryption_outlined,
                    color: scheme.primary,
                  ),
                  title: const Text('تصدير نسخة مشفرة (AES-256)'),
                  subtitle: const Text(
                    'نسخة بكلمة مرور لا تُفتح إلا بها — حتى لو تسرب الملف',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  trailing: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.chevron_left),
                  onTap: _busy ? null : _exportEncrypted,
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.key_off_outlined, color: scheme.primary),
                  title: const Text('استعادة نسخة مشفرة'),
                  subtitle: const Text(
                    'اختيار ملف .ftrenc وكلمة المرور الخاصة به',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  trailing: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.chevron_left),
                  onTap: _busy ? null : _importEncrypted,
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.ios_share_rounded,
                    color: scheme.primary,
                  ),
                  title: const Text('مركز التصدير الشامل'),
                  subtitle: const Text(
                    'الأصناف والعملاء والمستندات بصيغ CSV وJSON — '
                    'للمحاسب وExcel وغيرها',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const ExportCenterScreen(),
                      ),
                    );
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.bug_report_rounded,
                    color: scheme.primary,
                  ),
                  title: const Text('تقرير الأعطال المحلي'),
                  subtitle: const Text(
                    'سجل الأعطال الملتقطة على الجهاز — نسخه ومشاركته للمطور',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const CrashReportsScreen(),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (widget.initialSection == SettingsSection.sync) ...[
          _SyncSettingsSection(),
          const SizedBox(height: 16),
        ],
        // بطاقة مساعدة الاختصارات (تظهر في كل الأقسام).
        _ShortcutsHelpCard(),
        const SizedBox(height: 16),
        if (widget.initialSection == SettingsSection.about) ...[
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            leading: Icon(Icons.info_outline, color: scheme.primary),
            title: const Text('حول التطبيق'),
            subtitle: Text(
              '${AppMeta.appName} - الإصدار ${AppMeta.version}\n'
              '${AppMeta.tagline}\n'
              'يعمل بالكامل دون إنترنت وبياناتك على جهازك فقط',
              style: const TextStyle(fontSize: 11.5, height: 1.5),
            ),
          ),
          const SizedBox(height: 12),
          // بطاقة المطور.
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: scheme.primaryContainer,
                  child: Icon(
                    Icons.code_rounded,
                    size: 20,
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppMeta.developer,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'فاتورة 2.1 — صُنع بعناية لأصحاب الأعمال العربية',
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final section = widget.initialSection;
    return Scaffold(
      appBar: AppBar(title: Text(section?.title ?? 'الإعدادات')),
      body: section == null
          ? _buildOverview(context)
          : _buildSectionContent(context),
    );
  }
}

/// بطاقة مساعدة الاختصارات — تفتح شاشة شاملة لكل الاختصارات.
class _ShortcutsHelpCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(Icons.keyboard_rounded, color: const Color(0xFF0F766E), size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'اختصارات لوحة المفاتيح',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                  Text(
                    'عرض كل اختصارات المحرر والتقارير والكاشير والعامة.',
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0F766E),
              ),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const ShortcutsHelpScreen(),
                ),
              ),
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: const Text('عرض'),
            ),
          ],
        ),
      ),
    );
  }
}

/// بطاقة إعدادات الوصول (أحجام خطوط + تباين عالٍ + تقليل حركة).
class _AccessibilitySettingsCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Consumer<ThemeProvider>(
      builder: (context, theme, _) {
        return _Section(
          title: 'الوصول والقراءة',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // حجم الخط.
              Row(
                children: [
                  Icon(Icons.format_size_rounded, size: 18, color: scheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'حجم الخط',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final level in FontSizeLevel.values)
                    _FontSizeChip(
                      level: level,
                      selected: theme.fontSizeLevel == level,
                      onTap: () => theme.setFontSizeLevel(level),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                theme.fontSizeLevel.description,
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
              const Divider(height: 24),
              // تباين عالٍ.
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Icon(Icons.contrast_rounded, color: scheme.primary),
                title: const Text(
                  'تباين عالٍ',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
                subtitle: Text(
                  'يزيد تباين الألوان لضعاف البصر.',
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                ),
                value: theme.highContrast,
                onChanged: (v) => theme.setHighContrast(v),
                activeColor: const Color(0xFF0F766E),
              ),
              // تقليل الحركة.
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Icon(Icons.motion_photos_off_rounded, color: scheme.primary),
                title: const Text(
                  'تقليل الحركة',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
                subtitle: Text(
                  'يعطّل الانتقالات والحركات التزيينية.',
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                ),
                value: theme.reduceMotion,
                onChanged: (v) => theme.setReduceMotion(v),
                activeColor: const Color(0xFF0F766E),
              ),
              // تسميات قارئ الشاشة.
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Icon(Icons.record_voice_over_outlined, color: scheme.primary),
                title: const Text(
                  'تسميات قارئ الشاشة',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
                subtitle: Text(
                  'يضيف أوصافاً عربية للعناصر التفاعلية (TalkBack/VoiceOver).',
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                ),
                value: theme.screenReaderLabels,
                onChanged: (v) => theme.setScreenReaderLabels(v),
                activeColor: const Color(0xFF0F766E),
              ),
              // حركة لونية (بند 14 — دفعة 52).
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Icon(Icons.palette_rounded, color: scheme.primary),
                title: const Text(
                  'حركة لونية',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
                subtitle: Text(
                  'تدرجات لونية وحركات تزيينية — عطّلها لواجهة أبسط.',
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                ),
                value: theme.colorMotion,
                onChanged: (v) => theme.setColorMotion(v),
                activeColor: const Color(0xFF0F766E),
              ),
              // نمط الأيقونات (بند 14 — دفعة 52).
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 8),
                child: Row(
                  children: [
                    Icon(Icons.style_rounded, size: 18, color: scheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'نمط الأيقونات',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final style in IconStyle.values)
                    _IconStyleChip(
                      style: style,
                      selected: theme.iconStyle == style,
                      onTap: () => theme.setIconStyle(style),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => theme.resetAccessibility(),
                  icon: const Icon(Icons.restore_rounded, size: 18),
                  label: const Text('إعادة الضبط'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// رقيقة اختيار نمط أيقونات (بند 14).
class _IconStyleChip extends StatelessWidget {
  const _IconStyleChip({
    required this.style,
    required this.selected,
    required this.onTap,
  });

  final IconStyle style;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFF0F766E) : Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected
                  ? const Color(0xFF0F766E)
                  : const Color(0xFF12B886).withValues(alpha: 0.4),
            ),
          ),
          child: Text(
            style.label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

/// رقيقة اختيار حجم خط.
class _FontSizeChip extends StatelessWidget {
  const _FontSizeChip({
    required this.level,
    required this.selected,
    required this.onTap,
  });

  final FontSizeLevel level;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFF0F766E) : Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected
                  ? const Color(0xFF0F766E)
                  : const Color(0xFF12B886).withValues(alpha: 0.4),
            ),
          ),
          child: Text(
            level.label,
            style: TextStyle(
              fontSize: 12 * level.scale, // معاينة الحجم!
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

/// رقيقة اختيار مستوى تباين الوضع الداكن.
class _ContrastChip extends StatelessWidget {
  const _ContrastChip({
    required this.level,
    required this.selected,
    required this.onTap,
  });

  final DarkContrastLevel level;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const mint = Color(0xFF12B886);
    const teal = Color(0xFF0F766E);
    return Material(
      color: selected ? teal : Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? teal : mint.withValues(alpha: 0.4),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(level.icon, size: 16, color: selected ? Colors.white : teal),
              const SizedBox(width: 6),
              Text(
                level.label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: selected ? Colors.white : scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsCategoryCard extends StatelessWidget {
  const _SettingsCategoryCard({required this.section, required this.onTap});

  final SettingsSection section;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.75),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(section.icon, color: scheme.primary, size: 20),
              ),
              const Spacer(),
              Text(
                section.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.bold,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                section.description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 9.5,
                  height: 1.3,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// قسم بعنوان وشريط ملون.
class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child, this.subtitle});

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
          SectionTitle(title: title),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
            ),
          ],
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// بطاقة إدارة المستخدمين والصلاحيات — تعرض هوية المستخدم الفعّال،
/// وتتيح للمالك إدارة الأدوار والأرقام السرية والتبديل بين الحسابات.
class _UsersManagerCard extends StatefulWidget {
  const _UsersManagerCard();

  @override
  State<_UsersManagerCard> createState() => _UsersManagerCardState();
}

class _UsersManagerCardState extends State<_UsersManagerCard> {
  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// حوار تبديل المستخدم الفعّال.
  Future<void> _switchUser() async {
    final session = context.read<AccessSession>();
    final others = session.users
        .where((u) => u.id != session.current?.id && u.isActive)
        .toList();
    if (others.isEmpty) {
      _toast('لا يوجد مستخدمون آخرون بعد — أضف مستخدماً أولاً');
      return;
    }
    final picked = await showDialog<UserProfile>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('التبديل إلى مستخدم'),
        children: [
          for (final u in others)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, u),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  child: Text(u.name.isEmpty ? '?' : u.name[0]),
                ),
                title: Text(u.name),
                subtitle: Text(u.role.label),
                trailing: u.hasPin ? const Icon(Icons.pin_outlined) : null,
              ),
            ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    var error = await session.switchTo(picked.id!);
    if (error == 'PIN_REQUIRED') {
      if (!mounted) return;
      final pin = await _askPin('أدخل رمز ${picked.name}');
      if (pin == null || !mounted) return;
      error = await session.switchTo(picked.id!, pin: pin);
    }
    if (error.isEmpty) {
      _toast('تم التبديل إلى: ${picked.name} (${picked.role.label})');
    } else {
      _toast(error);
    }
  }

  /// حوار إدخال رمز مستخدم.
  Future<String?> _askPin(String title) => showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      final ctrl = TextEditingController();
      String? error;
      return StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(title),
          content: TextField(
            controller: ctrl,
            obscureText: true,
            keyboardType: TextInputType.number,
            autofocus: true,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              errorText: error,
            ),
            onSubmitted: (_) => Navigator.pop(ctx, ctrl.text.trim()),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('متابعة'),
            ),
          ],
        ),
      );
    },
  );

  /// حوار إضافة أو تعديل مستخدم.
  Future<void> _editUser([UserProfile? existing]) async {
    final session = context.read<AccessSession>();
    final result = await showDialog<_UserDraft>(
      context: context,
      builder: (_) => _UserEditDialog(existing: existing),
    );
    if (result == null || !mounted) return;
    final target =
        (existing ?? const UserProfile(name: '', role: UserRole.sales))
            .copyWith(name: result.name, role: result.role);
    final error = await session.saveUser(
      target,
      actor: session.current,
      newPin: result.newPin,
    );
    if (error.isEmpty) {
      _toast(
        existing == null
            ? 'أُضيف المستخدم: ${result.name}'
            : 'حُدّث المستخدم: ${result.name}',
      );
    } else {
      _toast(error);
    }
  }

  Future<void> _deleteUser(UserProfile u) async {
    final session = context.read<AccessSession>();
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('حذف ${u.name}؟'),
        content: Text(
          'سيُحذف ملف المستخدم ودوره. بيانات الفواتير والعملاء لا تتأثر.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    final error = await session.deleteUser(u.id!, actor: session.current);
    _toast(error.isEmpty ? 'حُذف المستخدم' : error);
  }

  Future<void> _toggleActive(UserProfile u) async {
    final session = context.read<AccessSession>();
    final error = await session.setActive(
      u.id!,
      !u.isActive,
      actor: session.current,
    );
    _toast(
      error.isEmpty
          ? (u.isActive ? 'عُطّل المستخدم' : 'فُعّل المستخدم')
          : error,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final session = context.watch<AccessSession>();
    final current = session.current;
    if (current == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Text('جارٍ تحميل المستخدمين…'),
      );
    }
    final canManage = session.can(AppPermission.manageUsers);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: scheme.primaryContainer.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: scheme.primary,
                foregroundColor: scheme.onPrimary,
                child: Text(
                  current.name.isEmpty
                      ? '?'
                      : String.fromCharCode(current.name.runes.first),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      current.name,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      'الحساب الفعّال — ${current.role.label}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: session.multiUser ? _switchUser : null,
                icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                label: const Text('تبديل'),
              ),
            ],
          ),
        ),
        if (canManage) ...[
          const SizedBox(height: 12),
          for (final u in session.users)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(switch (u.role) {
                UserRole.owner => Icons.verified_user_rounded,
                UserRole.accountant => Icons.calculate_rounded,
                UserRole.sales => Icons.storefront_rounded,
                UserRole.viewer => Icons.visibility_rounded,
              }, color: u.isActive ? scheme.primary : scheme.outlineVariant),
              title: Text(
                '${u.name} — ${u.role.label}',
                style: TextStyle(
                  fontSize: 13,
                  decoration: u.isActive
                      ? TextDecoration.none
                      : TextDecoration.lineThrough,
                ),
              ),
              subtitle: Text(
                u.hasPin ? 'محمي برمز PIN' : 'بلا رمز',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
              trailing: PopupMenuButton<String>(
                onSelected: (a) {
                  if (a == 'edit') _editUser(u);
                  if (a == 'toggle') _toggleActive(u);
                  if (a == 'delete') _deleteUser(u);
                },
                itemBuilder: (ctx) => [
                  const PopupMenuItem(
                    value: 'edit',
                    child: Text('تعديل الاسم أو الدور'),
                  ),
                  if (u.role != UserRole.owner)
                    PopupMenuItem(
                      value: 'toggle',
                      child: Text(u.isActive ? 'تعطيل' : 'تفعيل'),
                    ),
                  if (u.role != UserRole.owner && u.id != session.current?.id)
                    const PopupMenuItem(value: 'delete', child: Text('حذف')),
                ],
              ),
            ),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            onPressed: () => _editUser(),
            icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
            label: const Text('إضافة مستخدم'),
          ),
        ],
      ],
    );
  }
}

/// نتيجة حوار تعديل المستخدم.
class _UserDraft {
  const _UserDraft(this.name, this.role, this.newPin);
  final String name;
  final UserRole role;
  final String? newPin;
}

/// حوار إضافة/تعديل مستخدم: الاسم والدور ورمز اختياري.
class _UserEditDialog extends StatefulWidget {
  const _UserEditDialog({this.existing});

  final UserProfile? existing;

  @override
  State<_UserEditDialog> createState() => _UserEditDialogState();
}

class _UserEditDialogState extends State<_UserEditDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.existing?.name ?? '',
  );
  late UserRole _role = widget.existing?.role ?? UserRole.sales;
  final _pinCtrl = TextEditingController();
  bool _setPin = false;

  @override
  void dispose() {
    _name.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.pop(
      context,
      _UserDraft(
        _name.text.trim(),
        _role,
        _setPin ? _pinCtrl.text.trim() : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isOwner = widget.existing?.role == UserRole.owner;
    return AlertDialog(
      title: Text(
        widget.existing == null
            ? 'إضافة مستخدم'
            : 'تعديل ${widget.existing!.name}',
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'اسم المستخدم',
                border: OutlineInputBorder(),
              ),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<UserRole>(
              initialValue: _role,
              decoration: const InputDecoration(
                labelText: 'الدور والصلاحيات',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final r in UserRole.values)
                  DropdownMenuItem(
                    value: r,
                    child: Text('${r.label} — ${r.description}'),
                  ),
              ],
              onChanged: isOwner
                  ? null
                  : (v) => setState(() => _role = v ?? _role),
            ),
            if (!isOwner) ...[
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('حماية برمز PIN'),
                value: _setPin,
                onChanged: (v) => setState(() => _setPin = v),
              ),
              if (_setPin)
                TextField(
                  controller: _pinCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: 8,
                  decoration: const InputDecoration(
                    labelText: 'الرمز (4 أرقام على الأقل)',
                    border: OutlineInputBorder(),
                    counterText: '',
                  ),
                ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('إلغاء'),
        ),
        FilledButton(onPressed: _submit, child: const Text('حفظ')),
      ],
    );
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
      final payload = '{"storeName":"${settings.org.name}","count":${backup.totalCount}}';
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

  Future<void> _showEmailDialog(EmailSyncSnapshot snapshot, String mailtoLink) async {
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
                    style: const TextStyle(fontSize: 10, fontFamily: 'monospace'),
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
                  onChanged: (v) => setState(() => _channel = v ?? SyncChannel.none),
                  title: Text(
                    ch.label,
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                  subtitle: Text(
                    ch.description,
                    style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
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
                  onPressed: _busy ? null : () {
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
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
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
