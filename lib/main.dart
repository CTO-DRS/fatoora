import 'dart:async';

import 'package:flutter/material.dart';
import 'screens/debts_screen.dart' show loadDebts;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'database/db_helper.dart';
import 'debts/debt_engine.dart';
import 'intelligence/models.dart';
import 'inventory/stock_engine.dart';
import 'intelligence/notification_schedule_engine.dart';
import 'models/invoice.dart';
import 'screens/customer_details_screen.dart';
import 'screens/main_shell.dart';
import 'screens/onboarding_screen.dart';
import 'screens/reports_screen.dart';
import 'security/access_control.dart';
import 'security/app_lock.dart';
import 'diagnostics/crash_log_engine.dart' show CrashSource;
import 'services/crash_log_service.dart';
import 'services/intelligence_provider.dart';
import 'services/inventory_provider.dart';
import 'services/invoices_provider.dart';
import 'services/backup_service.dart';
import 'services/local_notifications_service.dart';
import 'services/settings_provider.dart';
import 'services/store_profile_service.dart';
import 'services/theme_provider.dart';
import 'utils/app_theme.dart';
import 'widgets/common.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // تتبع الأعطال المحلي (البند 13): التقاط أعطال الواجهة وغير المعالجة
  // في سجل JSON على الجهاز قبل أي شيء آخر — بلا إنترنت ولا إرسال خارجي.
  CrashLogService.instance.install();
  // المرحلة 2 (المخاطرة 20): أخطاء الحفظ في قاعدة البيانات تبقى في سجل
  // الأعطال أيضاً — الخطاف يربط طبقة البيانات بالسجل دون استيراد مباشر.
  DbHelper.writeFailureLogger = (error, stackTrace) =>
      CrashLogService.instance.record(
        source: CrashSource.databaseWrite,
        error: error,
        stackTrace: stackTrace,
      );
  // تهيئة المتجر النشط قبل إنشاء المزودين لضمان فتح قاعدة البيانات
  // الصحيحة (fatoora.db للمتجر الافتراضي، fatoora_<id>.db للمتاجر الإضافية).
  await StoreProfileService.init();
  runApp(const FatooraAppRoot());
}

/// تنفيذ أوامر المساعد الذكي التي تكتب في قاعدة البيانات:
/// تحويل عرض سعر إلى فاتورة جديدة بأمر واحد.
/// يعيد نص النتيجة الذي يظهر في حوار المساعد.
Future<String?> _executeIntelligenceAction(
  InvoicesProvider invoices,
  AssistantAction action,
) async {
  if (action.type != AssistantActionType.convertQuote) return null;
  final number = action.docNumber.trim();
  InvoiceDoc? quote;
  for (final d in invoices.allInvoices) {
    if (d.docType == DocType.quotation &&
        (d.docNumber.trim() == number ||
            d.docNumber.trim().toUpperCase() == number.toUpperCase())) {
      quote = d;
      break;
    }
  }
  if (quote == null) {
    return 'تعذر العثور على العرض $number في البيانات الحالية — ربما '
        'حُذف أو عُدل رقمه. حدِّث البيانات وحاول مجدداً.';
  }
  final converted = await invoices.duplicate(quote, asType: DocType.invoice);
  if (converted == null) {
    return 'تعذر إنشاء الفاتورة من العرض ${quote.docNumber} — تحقق من '
        'التخزين المحلي وحاول مجدداً.';
  }
  return 'تم التحويل بنجاح: أنشأت الفاتورة ${converted.docNumber} من '
      'عرض ${quote.docNumber} بتاريخ اليوم، بنفس العميل والأصناف '
      'والضريبة. الفاتورة الجديدة تبدأ غير مسددة ويمكنك تعديلها الآن '
      'من قائمة المستندات.';
}

/// جذر التطبيق مع مزودي الحالة: القائمة الرئيسية + الثيم + الإعدادات.
class FatooraAppRoot extends StatelessWidget {
  const FatooraAppRoot({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<InvoicesProvider>(
          create: (_) => InvoicesProvider(DbHelper.instance)..load(),
        ),
        // محرك الذكاء يعاد حسابه تلقائياً عند أي تغيير في المستندات.
        ChangeNotifierProxyProvider<InvoicesProvider, IntelligenceProvider>(
          create: (_) => IntelligenceProvider()..sync(const []),
          update: (_, invoices, intelligence) {
            final engine = intelligence ?? IntelligenceProvider();
            engine.actionExecutor ??= (action) =>
                _executeIntelligenceAction(invoices, action);
            return engine..sync(invoices.allInvoices);
          },
        ),
        ChangeNotifierProvider<InventoryProvider>(
          create: (_) => InventoryProvider(DbHelper.instance)..load(),
        ),
        ChangeNotifierProvider<ThemeProvider>(
          create: (_) => ThemeProvider()..load(),
        ),
        ChangeNotifierProvider<SettingsProvider>(
          create: (_) => SettingsProvider()..load(),
        ),
        // المستخدمون والصلاحيات: بذر المالك تلقائياً وتحميل الأدوار.
        ChangeNotifierProvider<AccessSession>(
          create: (_) => AccessSession(
            UsersRepository(() => DbHelper.instance.database),
            nowIso: () => DateTime.now().toIso8601String(),
          )..load(),
        ),
      ],
      child: const FatooraApp(),
    );
  }
}

/// تطبيق فاتورة 2.1: واجهة عربية بالكامل مع دعم RTL ووضع ليلي
/// وقسيمة تنقل بخمسة تبويبات، وقفل تلقائي اختياري بالرمز أو البصمة.
class FatooraApp extends StatefulWidget {
  const FatooraApp({super.key});

  @override
  State<FatooraApp> createState() => _FatooraAppState();
}

class _FatooraAppState extends State<FatooraApp> with WidgetsBindingObserver {
  /// هل يظهر شاشة القفل الآن؟
  bool _locked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // تفعيل حجب المعاينة حسب الإعدادات بعد تحميلها.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final settings = context.read<SettingsProvider>();
      AppLockService.instance.hidePreview(settings.hideAppPreview);
      // النسخ الاحتياطي التلقائي (v0.3.5) — صامت ولا يؤخر ولا يوقف بدء التطبيق.
      _maybeRunAutoBackup();
      // إشعارات محلية فورية للتذكيرات المستحقة (ملخص أسبوعي، نسخة احتياطية، فاتورة متأخرة).
      _maybeShowReminders();
    });
  }

  /// فحص وتنفيذ النسخة التلقائية عند بدء التطبيق:
  /// القرار يُقرأ من التفضيلات مباشرة (لا يعتمد على اكتمال تحميل
  /// المزوّد)، والتنفيذ عبر المحرك الأم نفسه، والنتيجة تُسجّل
  /// للعرض في قسم النسخ بالإعدادات — أي فشل يُبتلع بصمت.
  Future<void> _maybeRunAutoBackup() async {
    try {
      final state = await SettingsProvider.readAutoBackupStartupState();
      if (!state.enabled) return;
      final result = await AutoBackupCoordinator.maybeRun(
        frequency: state.frequency,
        lastRunIso: state.lastRunIso,
        defaultCurrency: state.defaultCurrency,
      );
      if (result == null || !mounted) return;
      await context.read<SettingsProvider>().recordAutoBackupRun(result);
    } catch (_) {
      // النسخ التلقائي لا يوقف بدء التطبيق أبداً.
    }
  }

  /// تذكيرات الإشعارات المحلية: يحسب التذكيرات المستحقة الآن ويعرضها.
  /// كل الفشل يُبتلع بصمت — الإشعارات اختيارية ولا توقف التطبيق.
  Future<void> _maybeShowReminders() async {
    try {
      await LocalNotificationsService.instance.init();
      final provider = context.read<InvoicesProvider>();
      final backupState = await SettingsProvider.readAutoBackupStartupState();
      final lastWeekly = await SettingsProvider.readWeeklySummaryLastShown();
      final now = DateTime.now();
      final overdue = provider.allInvoices
          .where((d) => d.docType == DocType.invoice && d.remaining > 0)
          .toList();
      final reminders = NotificationScheduleEngine.computeDueReminders(
        ReminderInputs(
          now: now,
          lastWeeklySummaryIso: lastWeekly,
          lastBackupIso: backupState.lastRunIso,
          backupFrequency: backupState.frequency,
          overdueInvoices: overdue,
        ),
      );
      final all = [...reminders];
      try {
        // الفواتير المتأخرة لها تذكيرها الخاص؛ هنا الديون اليدوية فقط.
        final debtItems = DebtEngine.fromManual(
          await DbHelper.instance.getDebts(),
        );
        final dr = DebtEngine.dueReminder(
          DebtEngine.parties(debtItems),
          now: now,
        );
        if (dr != null) all.add(dr);
        final sr = StockEngine.lowStockReminder(
          StockEngine.lowStockAlerts(
            movements: await DbHelper.instance.getStockMovements(),
            docs: provider.allInvoices,
            now: now,
          ),
        );
        if (sr != null) all.add(sr);
        await LocalNotificationsService.instance.syncDebtAlerts(
          DebtEngine.upcomingAlerts(
            (await loadDebts(context, now: now)).parties,
            now: now,
          ),
        );
      } catch (_) {}
      if (all.isEmpty) return;
      await LocalNotificationsService.instance.showAll(all);
    } catch (_) {
      // تجاهل بأمان.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      AppLockService.instance.markPaused();
    } else if (state == AppLifecycleState.resumed) {
      // فحص القفل التلقائي عند العودة إن كان القفل مفعلاً.
      final settings = context.read<SettingsProvider>();
      if (settings.appLockEnabled && !_locked) {
        final autoLock = Duration(seconds: settings.autoLockSeconds);
        if (AppLockService.instance.shouldLock(autoLock: autoLock)) {
          setState(() => _locked = true);
        }
      }
      AppLockService.instance.markActive();
    }
  }

  /// محاولة الفتح: بصمة إن كانت متاحة وإلا الرمز.
  Future<void> _unlock() async {
    final settings = context.read<SettingsProvider>();
    if (await AppLockService.instance.biometricsAvailable()) {
      final ok = await AppLockService.instance.authenticateBiometric(
        'افتح تطبيق فاتورة',
      );
      if (ok) {
        setState(() => _locked = false);
        return;
      }
    }
    // إدخال الرمز يدوياً.
    if (!mounted) return;
    final entered = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => _PinDialog(
        validate: (pin) async =>
            await AppLockService.verifyPin(pin, settings.appLockPinHash),
      ),
    );
    if (entered != null && mounted) {
      // ترحيل كسول لقفل التطبيق العام: إن كانت التجزئة قديمة (SHA-256)
      // أعِد تجزئتها بـ PBKDF2 بعد التحقق الناجح.
      if (AppLockService.isLegacyPinHash(settings.appLockPinHash)) {
        try {
          final upgraded = await AppLockService.hashPin(entered);
          await settings.updateAppLock(pinHash: upgraded);
        } catch (_) {
          // الترقية اختيارية — لا توقف الفتح.
        }
      }
      setState(() => _locked = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer2<ThemeProvider, SettingsProvider>(
      builder: (context, theme, settings, _) {
        // تفعيل القفل عند البدء إن كان مفعلاً.
        if (settings.appLockEnabled && !_locked && !_checkedInitial) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() => _locked = true);
          });
          _checkedInitial = true;
        }
        return MaterialApp(
          title: 'فاتورة | Fatoora',
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: AppTheme.light,
          darkTheme: AppTheme.darkWith(
            theme.darkProfile,
            highContrast: theme.highContrast,
          ),
          themeMode: theme.mode,
          // تطبيق مقياس الخط من إعدادات الوصول (بند 14 — دفعة 23).
          builder: (context, child) {
            return MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: theme.textScaler),
              child: child!,
            );
          },
          home: _locked ? _LockScreen(onUnlock: _unlock) : const _StartupHome(),
        );
      },
    );
  }

  bool _checkedInitial = false;
}

/// يقرر مرة واحدة هل التثبيت جديد فعلاً؛ لا يوقف مستخدم الترقية عند المعالج.
class _StartupHome extends StatefulWidget {
  const _StartupHome();

  @override
  State<_StartupHome> createState() => _StartupHomeState();
}

class _StartupHomeState extends State<_StartupHome> {
  bool? _showOnboarding;
  bool _checkingBusinessData = false;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final invoices = context.watch<InvoicesProvider>();
    final inventory = context.watch<InventoryProvider>();

    if (!settings.settingsLoaded) {
      return const Scaffold(
        body: LoadingState(message: 'جارٍ تحميل الإعدادات المحلية…'),
      );
    }
    if (settings.onboardingCompleted || settings.onboardingDeferred) {
      return const MainShell();
    }
    if (settings.onboardingStarted) return const OnboardingScreen();
    if (settings.hasExistingPreferences) return const MainShell();

    if (invoices.loading || !invoices.registriesLoaded || !inventory.loaded) {
      return const Scaffold(
        body: LoadingState(message: 'جارٍ التحقق من بياناتك المحلية…'),
      );
    }
    if (_showOnboarding != null) {
      return _showOnboarding! ? const OnboardingScreen() : const MainShell();
    }
    if (!_checkingBusinessData) {
      _checkingBusinessData = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _checkFreshInstall());
    }
    return const Scaffold(
      body: LoadingState(message: 'جارٍ التحقق من بياناتك المحلية…'),
    );
  }

  Future<void> _checkFreshInstall() async {
    var hasBusinessData = true;
    try {
      hasBusinessData = await DbHelper.instance.hasBusinessData();
    } catch (_) {
      // عند تعذر فحص قاعدة البيانات افتح التطبيق بدلاً من حجب المستخدم.
    }
    if (!mounted) return;
    if (!hasBusinessData) {
      await context.read<SettingsProvider>().startOnboarding();
      if (!mounted) return;
    }
    setState(() => _showOnboarding = !hasBusinessData);
  }
}

/// شاشة القفل البسيطة.
class _LockScreen extends StatelessWidget {
  const _LockScreen({required this.onUnlock});

  final VoidCallback onUnlock;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: Container(
        width: double.infinity,
        color: scheme.surface,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.lock_rounded, size: 64, color: scheme.primary),
            const SizedBox(height: 16),
            Text(
              'التطبيق مقفل',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              'البيانات المالية محمية — افتح القفل للمتابعة',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onUnlock,
              icon: const Icon(Icons.fingerprint),
              label: const Text('فتح القفل'),
            ),
          ],
        ),
      ),
    );
  }
}

/// حوار إدخال رمز القفل.
class _PinDialog extends StatefulWidget {
  const _PinDialog({required this.validate});

  final Future<bool> Function(String pin) validate;

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  final _controller = TextEditingController();
  String? _error;
  Timer? _countdown;

  @override
  void initState() {
    super.initState();
    _startCountdownIfNeeded();
  }

  @override
  void dispose() {
    _countdown?.cancel();
    super.dispose();
  }

  /// تنسيق مدة القفل للعرض (د:ث).
  String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return m > 0 ? '$m:${s.toString().padLeft(2, '0')} د' : '$s ث';
  }

  bool get _lockedOut =>
      AppLockService.instance.pinLockoutRemaining() > Duration.zero;

  /// عدّ تنازلي للعرض فقط — القرار الأمني في PinThrottle نفسها.
  void _startCountdownIfNeeded() {
    _countdown?.cancel();
    if (!_lockedOut) return;
    _countdown = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (AppLockService.instance.pinLockoutRemaining() <= Duration.zero) {
        t.cancel();
        setState(() => _error = null);
      } else {
        setState(() {}); // تحديث العرض.
      }
    });
  }

  Future<void> _submit() async {
    // R5 (المرحلة 1): عزل المحاولات — لا تحقق إطلاقاً خلال نافذة القفل
    // التصاعدي، فلا تُستخدم عملية التحقق نفسها قناة للتخمين.
    final remaining = AppLockService.instance.pinLockoutRemaining();
    if (remaining > Duration.zero) {
      setState(
        () => _error =
            'محاولات كثيرة فاشلة — انتظر ${_fmt(remaining)} قبل المحاولة',
      );
      return;
    }
    final pin = _controller.text.trim();
    final ok = await widget.validate(pin);
    if (!mounted) return;
    if (ok) {
      AppLockService.instance.resetPinAttempts();
      Navigator.of(context).pop(pin);
    } else {
      AppLockService.instance.recordFailedPinAttempt();
      final attempts = AppLockService.instance.failedPinAttempts;
      final rem = AppLockService.instance.pinLockoutRemaining();
      setState(() {
        _error = rem > Duration.zero
            ? 'الرمز غير صحيح — قفل تصاعدي ${_fmt(rem)} بعد $attempts محاولة فاشلة'
            : 'الرمز غير صحيح';
      });
      _controller.clear();
      _startCountdownIfNeeded();
    }
  }

  @override
  Widget build(BuildContext context) {
    final lockedOut = _lockedOut;
    final remaining = lockedOut
        ? AppLockService.instance.pinLockoutRemaining()
        : Duration.zero;
    return AlertDialog(
      title: const Text('أدخل رمز القفل'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (lockedOut) ...[
            Icon(
              Icons.timer_off_rounded,
              color: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(height: 6),
            Text(
              'تم إيقاف المحاولات مؤقتاً — متبقٍ ${_fmt(remaining)} '
              '(حماية تصاعدية من التخمين)',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.error,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
          ],
          TextField(
            controller: _controller,
            obscureText: true,
            keyboardType: TextInputType.number,
            autofocus: true,
            readOnly: lockedOut,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              errorText: _error,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إغلاق'),
        ),
        FilledButton(
          onPressed: lockedOut ? null : _submit,
          child: const Text('فتح'),
        ),
      ],
    );
  }
}

/// مساعد التنقل الذكي من أوامر المساعد: فتح التقارير أو كشف حساب.
/// تُستدعى من شاشة الذكاء عند استلام أوامر فتح الشاشات.
class IntelligenceNavigator {
  IntelligenceNavigator._();

  /// فتح مركز التقارير من أي مكان.
  static void openReports(BuildContext context) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const ReportsScreen()));
  }

  /// فتح كشف حساب عميل: ينتقل لتبويب العملاء ويفتح تفاصيل العميل.
  static void openStatement(BuildContext context, String customerName) {
    final provider = context.read<InvoicesProvider>();
    final summary = provider.customerSummaryByName(customerName);
    if (summary == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('لم أجد العميل "$customerName" في السجل الحالي'),
        ),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CustomerDetailsScreen(summary: summary),
      ),
    );
  }
}
