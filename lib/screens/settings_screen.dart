import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import 'accounts_screen.dart';
import 'owner_marks_section.dart';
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

part 'settings/overview_section.dart';
part 'settings/accessibility_section.dart';
part 'settings/users_section.dart';
part 'settings/sync_section.dart';
part 'settings/common_cards.dart';
part 'settings/sections_content_a.dart';
part 'settings/sections_content_b.dart';
part 'settings/sections_content_c.dart';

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
  /// غلاف [setState] لاستدعائه من امتدادات الحالة في ملفات part —
  /// الامتدادات ليست أعضاء صنف فرعي من State فلا يُسمح لها بـ setState مباشرة.
  void _setState(VoidCallback fn) => setState(fn);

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
      _toast(
        result.ok
            ? 'تم إنشاء النسخة التلقائية'
            : (result.message ?? 'تعذر إنشاء النسخة'),
      );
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

  /// تنبيه بمرفقات لم تدخل النسخة (كبيرة الحجم أو مفقودة)، وإلا نص فارغ.
  String _skippedNote() {
    final n = BackupService.lastSkippedAttachments.length;
    return n == 0
        ? ''
        : ' (تنبيه: $n مرفق لم يدخل النسخة لكبر الحجم أو فقدان الملف)';
  }

  /// تصدير نسخة JSON تشمل جميع جداول الأعمال المحفوظة في SQLite.
  Future<void> _exportJson() async {
    setState(() => _busy = true);
    try {
      final path = await BackupService.exportJson(
        defaultCurrency: context.read<SettingsProvider>().defaultCurrency,
      );
      _toast('تم حفظ النسخة الاحتياطية بنجاح${_skippedNote()}');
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
      final result = await BackupService.importFromJson(
        path,
        safetyCopy: true,
        safetyCurrency: context.read<SettingsProvider>().defaultCurrency,
      );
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
      _toast(
        result.safetyCopyPath != null
            ? 'تم استعادة ${result.documentCount} مستند. حُفظت نسخة من بياناتك '
                  'السابقة في مجلد Fatoora_Backup.'
            : 'تم استعادة ${result.documentCount} مستند بنجاح '
                  '(تعذر حفظ نسخة من البيانات السابقة).',
      );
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
      _toast('تم إنشاء نسخة مشفرة بنجاح${_skippedNote()}');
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
    final controller = TextEditingController(text: settings.voiceWakePhrase);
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
