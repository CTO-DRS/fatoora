import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../commerce/loyalty_engine.dart';
import '../models/currency.dart';
import '../intelligence/backup_schedule_engine.dart';
import '../voice/wake_word_engine.dart';
import 'brand_identity_service.dart';

/// بيانات المؤسسة التي تظهر في ترويسة ملفات PDF.
class OrgInfo {
  const OrgInfo({
    this.name = '',
    this.phone = '',
    this.address = '',
    this.vatNumber = '',
    this.email = '',
    this.website = '',
    this.logoPath = '',
  });

  final String name;
  final String phone;
  final String address;

  /// الرقم الضريبي (15 رقماً) — اختياري، يُستخدم في رمز QR الضريبي.
  final String vatNumber;
  final String email;
  final String website;
  final String logoPath;

  bool get isEmpty =>
      name.trim().isEmpty &&
      phone.trim().isEmpty &&
      address.trim().isEmpty &&
      email.trim().isEmpty &&
      website.trim().isEmpty;
}

/// قالب PDF المفضل (كلاسيكي / عصري / مختصر).
enum PdfTemplate { classic, modern, compact }

extension PdfTemplateX on PdfTemplate {
  String get label {
    switch (this) {
      case PdfTemplate.classic:
        return 'كلاسيكي';
      case PdfTemplate.modern:
        return 'عصري';
      case PdfTemplate.compact:
        return 'مختصر';
    }
  }

  /// وصف مختصر للعرض في اختيار القالب.
  String get hint {
    switch (this) {
      case PdfTemplate.classic:
        return 'مناسب للفواتير التجارية التقليدية — جداول كاملة وترويسة رسمية';
      case PdfTemplate.modern:
        return 'تصميم أنيق بألوان ناعمة وشارات — يبرز الإجمالي والدفعات';
      case PdfTemplate.compact:
        return 'مختصر للبيانات القليلة — أعمدة أساسية فقط بدون توقيعات';
    }
  }

  String get storage => name;
}

PdfTemplate parsePdfTemplate(String value) {
  for (final t in PdfTemplate.values) {
    if (t.name == value) return t;
  }
  return PdfTemplate.classic;
}

/// مقاس ورق ملف PDF. المقاسات الحرارية تحدد عرض الإيصال لا نوع اتصال الطابعة.
enum PdfPaperSize { a4, thermal58mm, thermal80mm }

extension PdfPaperSizeX on PdfPaperSize {
  String get label => switch (this) {
    PdfPaperSize.a4 => 'A4 (210 مم)',
    PdfPaperSize.thermal58mm => 'حراري 58 مم',
    PdfPaperSize.thermal80mm => 'حراري 80 مم',
  };

  String get hint => switch (this) {
    PdfPaperSize.a4 => 'صفحة فواتير وتقارير بالحجم المكتبي المعتاد',
    PdfPaperSize.thermal58mm => 'إيصال حراري بعرض 58 مم وتخطيط عمودي مبسط',
    PdfPaperSize.thermal80mm => 'إيصال حراري بعرض 80 مم وتخطيط عمودي مبسط',
  };

  String get storage => name;
  double get widthMm => switch (this) {
    PdfPaperSize.a4 => 210,
    PdfPaperSize.thermal58mm => 58,
    PdfPaperSize.thermal80mm => 80,
  };
  bool get isThermal => this != PdfPaperSize.a4;
}

PdfPaperSize parsePdfPaperSize(String value) {
  for (final size in PdfPaperSize.values) {
    if (size.name == value) return size;
  }
  return PdfPaperSize.a4;
}

/// نمط عرض الأرقام في الواجهة (لا يؤثر على القيم المخزنة أو الحسابات).
enum DigitStyle { western, arabicIndic }

extension DigitStyleX on DigitStyle {
  String get label {
    switch (this) {
      case DigitStyle.western:
        return '123456789';
      case DigitStyle.arabicIndic:
        return '١٢٣٤٥٦٧٨٩';
    }
  }

  String get storage => name;
}

DigitStyle parseDigitStyle(String value) {
  return value == DigitStyle.arabicIndic.name
      ? DigitStyle.arabicIndic
      : DigitStyle.western;
}

/// حالة إعدادات التطبيق: بيانات المؤسسة + خيارات PDF والعرض (تُحفظ محلياً).
class SettingsProvider extends ChangeNotifier {
  SettingsProvider();

  static const String _keyName = 'orgName';
  static const String _keyPhone = 'orgPhone';
  static const String _keyAddress = 'orgAddress';
  static const String _keyVat = 'orgVatNumber';
  static const String _keyEmail = 'orgEmail';
  static const String _keyWebsite = 'orgWebsite';
  static const String _keyLogoPath = 'orgLogoPath';
  static const String _keyCurrency = 'defaultCurrency';
  static const String _keyTemplate = 'pdfTemplate';
  static const String _keyPaperSize = 'pdfPaperSize';
  static const String _keyHeaderColor = 'pdfHeaderColor';
  static const String _keySecondaryColor = 'pdfSecondaryColor';
  static const String _keyA4Margin = 'pdfA4MarginMm';
  static const String _keyThermalMargin = 'pdfThermalMarginMm';
  static const String _keyFontScale = 'pdfFontScale';
  static const String _keyShowUnit = 'pdfShowUnitColumn';
  static const String _keyShowWholesale = 'pdfShowWholesaleColumns';
  static const String _keyShowNotes = 'pdfShowNotesColumn';
  static const String _keyShowPayments = 'pdfShowPaymentsTable';
  static const String _keyDigitStyle = 'digitStyle';
  static const String _keyAppLockPin = 'appLockPinHash';
  static const String _keyAppLockEnabled = 'appLockEnabled';
  static const String _keyAutoLockSeconds = 'autoLockSeconds';
  static const String _keyHidePreview = 'hideAppPreview';
  static const String _keyVoiceEnabled = 'voiceCommandsEnabled';
  static const String _keyVoiceContinuous = 'voiceContinuousEnabled';
  static const String _keyVoiceWakeWord = 'voiceWakeWordEnabled';
  static const String _keyVoiceWakePhrase = 'voiceWakeWordPhrase';
  static const String _keyOnboardingStep = 'onboardingStep';
  static const String _keyOnboardingStarted = 'onboardingStarted';
  static const String _keyOnboardingDeferred = 'onboardingDeferred';
  static const String _keyOnboardingCompleted = 'onboardingCompleted';
  static const String _keyZatcaStreet = 'zatcaStreet';
  static const String _keyZatcaBuilding = 'zatcaBuildingNumber';
  static const String _keyZatcaPlot = 'zatcaPlotIdentification';
  static const String _keyZatcaDistrict = 'zatcaDistrict';
  static const String _keyZatcaCity = 'zatcaCity';
  static const String _keyZatcaPostal = 'zatcaPostalCode';
  static const String _keyZatcaRegion = 'zatcaRegion';
  static const String _keyZatcaEnvironment = 'zatcaEnvironment';
  static const String _keyAutoBackupEnabled = 'autoBackupEnabled';
  static const String _keyAutoBackupFrequency = 'autoBackupFrequency';
  static const String _keyAutoBackupLastRunIso = 'autoBackupLastRunIso';
  static const String _keyAutoBackupLastRunOk = 'autoBackupLastRunOk';
  static const String _keyAutoBackupLastRunPath = 'autoBackupLastRunPath';
  static const String _keyAutoBackupLastRunMsg = 'autoBackupLastRunMsg';

  // ---------- إعدادات الولاء (البند 11) ----------
  static const String _keyLoyaltyEnabled = 'loyaltyEnabled';
  static const String _keyLoyaltyPointsPerCurrency = 'loyaltyPointsPerCurrency';
  static const String _keyLoyaltyPointValue = 'loyaltyPointValue';
  static const String _keyLoyaltyMinRedeem = 'loyaltyMinRedeemPoints';
  static const String _keyLoyaltyEarnOnPaidOnly = 'loyaltyEarnOnPaidOnly';

  // ---------- عزل إعدادات المتجر ----------
  /// معرّف المتجر النشط — يحدد نطاق مفاتيح SharedPreferences للإعدادات
  /// الخاصة بالمتجر (هوية المنشأة/الرقم الضريبي/الشعار/الألوان/القوالب/
  /// عنوان ZATCA). 'default' يستخدم المفاتيح القديمة (توافق خلفي) مع
  /// ترحيل كسول للمفاتيح المُسمّاة. تُضبط من StoreProfileService.init().
  static String activeStoreId = 'default';

  /// المفاتيح الخاصة بالمتجر (هوية العمل) — تُعزل لكل متجر في SharedPreferences.
  static const Set<String> _perStoreBases = {
    _keyName, _keyPhone, _keyAddress, _keyVat, _keyEmail, _keyWebsite,
    _keyLogoPath, _keyCurrency, _keyTemplate, _keyPaperSize, _keyHeaderColor,
    _keySecondaryColor, _keyA4Margin, _keyThermalMargin, _keyFontScale,
    _keyShowUnit, _keyShowWholesale, _keyShowNotes, _keyShowPayments,
    _keyDigitStyle, _keyZatcaStreet, _keyZatcaBuilding, _keyZatcaPlot,
    _keyZatcaDistrict, _keyZatcaCity, _keyZatcaPostal, _keyZatcaRegion,
    _keyZatcaEnvironment,
    // إعدادات الولاء لكل متجر.
    _keyLoyaltyEnabled, _keyLoyaltyPointsPerCurrency, _keyLoyaltyPointValue,
    _keyLoyaltyMinRedeem, _keyLoyaltyEarnOnPaidOnly,
  };

  /// يبني مفتاح SharedPreferences مُسمّى باسم المتجر النشط.
  static String _ps(String base) => '${activeStoreId}__$base';

  /// قراءة نصية بمفتاح مُسمّى للمتجر، مع تراجع للمفتاح القديم للمتجر الافتراضي
  /// (توافق خلفي: بيانات المتجر الافتراضي محفوظة بمفاتيح غير مُسمّاة قبل هذا التحديث).
  static String? _psStr(SharedPreferences p, String base) {
    final v = p.getString(_ps(base));
    if (v != null) return v;
    if (activeStoreId == 'default' && _perStoreBases.contains(base)) {
      return p.getString(base);
    }
    return null;
  }

  static int? _psInt(SharedPreferences p, String base) {
    final v = p.getInt(_ps(base));
    if (v != null) return v;
    if (activeStoreId == 'default' && _perStoreBases.contains(base)) {
      return p.getInt(base);
    }
    return null;
  }

  static bool? _psBool(SharedPreferences p, String base) {
    final v = p.getBool(_ps(base));
    if (v != null) return v;
    if (activeStoreId == 'default' && _perStoreBases.contains(base)) {
      return p.getBool(base);
    }
    return null;
  }

  static double? _psDbl(SharedPreferences p, String base) {
    final v = p.getDouble(_ps(base));
    if (v != null) return v;
    if (activeStoreId == 'default' && _perStoreBases.contains(base)) {
      return p.getDouble(base);
    }
    return null;
  }

  /// جسر اختباري: قراءة نصية بمفتاح مُسمّى للمتجر النشط (للاختبارات فقط).
  static String? testReadString(SharedPreferences p, String base) =>
      _psStr(p, base);

  static const Set<String> _existingPreferenceKeys = {
    _keyName,
    _keyPhone,
    _keyAddress,
    _keyVat,
    _keyEmail,
    _keyWebsite,
    _keyLogoPath,
    _keyCurrency,
    _keyTemplate,
    _keyPaperSize,
    _keyHeaderColor,
    _keySecondaryColor,
    _keyA4Margin,
    _keyThermalMargin,
    _keyFontScale,
    _keyShowUnit,
    _keyShowWholesale,
    _keyShowNotes,
    _keyShowPayments,
    _keyDigitStyle,
    _keyAppLockPin,
    _keyAppLockEnabled,
    _keyAutoLockSeconds,
    _keyHidePreview,
    _keyVoiceEnabled,
    _keyVoiceContinuous,
    _keyZatcaStreet,
    _keyZatcaBuilding,
    _keyZatcaPlot,
    _keyZatcaDistrict,
    _keyZatcaCity,
    _keyZatcaPostal,
    _keyZatcaRegion,
    _keyZatcaEnvironment,
    'themeMode',
  };

  OrgInfo _org = const OrgInfo();

  /// العملة الافتراضية للمستندات الجديدة (رمز نصي مثل "ر.س").
  String _defaultCurrency = CurrencyCatalog.defaultCurrency.symbol;

  /// قالب PDF المفضل.
  PdfTemplate _pdfTemplate = PdfTemplate.classic;
  PdfPaperSize _pdfPaperSize = PdfPaperSize.a4;

  /// لون الترويسة (يمكن مطابقته مع ألوان الشعار) — Int مصفوفة 0xRRGGBB.
  int _headerColor = 0xFF059669;
  int _secondaryColor = 0xFFB7791F;
  double _a4MarginMm = 10.6;
  double _thermalMarginMm = 3.5;
  double _fontScale = 1.0;
  Uint8List? _logoBytes;

  /// إظهار/إخفاء الأعمدة في جدول PDF.
  bool _showUnitColumn = true;
  bool _showWholesaleColumns = true;
  bool _showNotesColumn = true;
  bool _showPaymentsTable = true;

  /// نمط عرض الأرقام في الواجهة.
  DigitStyle _digitStyle = DigitStyle.western;

  /// قفل التطبيق: رمز PIN مشفر وقفل تلقائي.
  String _appLockPinHash = '';
  bool _appLockEnabled = false;
  int _autoLockSeconds = 60;
  bool _hideAppPreview = false;
  bool _voiceCommandsEnabled = true;
  bool _voiceContinuous = false;
  /// بوابة كلمة السحرية للأوامر الصوتية — افتراضياً معطلة لأنها
  /// تغيّر سلوك من يعتمد على الأمر المباشر.
  bool _voiceWakeWord = false;

  /// عبارة كلمة السحرية المخصصة (v0.3.16) — تُبدل من لوحة التخصيص
  /// في الإعدادات، وتُرفض أي عبارة لا تجتاز التحقق فتبقى السابقة.
  String _voiceWakePhrase = WakeWordEngine.defaultWakePhrase;
  /// إعدادات ختم الفاتورة الإلكترونية (ZATCA المرحلة الثانية):
  /// العنوان الضريبي للبائع وبيئة الإبلاغ.
  String _zatcaStreet = '';
  String _zatcaBuildingNumber = '';
  String _zatcaPlotIdentification = '';
  String _zatcaDistrict = '';
  String _zatcaCity = '';
  String _zatcaPostalCode = '';
  String _zatcaRegion = '';
  String _zatcaEnvironment = 'compliance';

  /// النسخ الاحتياطي التلقائي (v0.3.5): التفعيل والتكرار وآخر نتيجة تشغيل.
  bool _autoBackupEnabled = false;
  AutoBackupFrequency _autoBackupFrequency = AutoBackupFrequency.daily;
  String? _autoBackupLastRunIso;
  bool? _autoBackupLastRunOk;
  String? _autoBackupLastRunPath;
  String? _autoBackupLastRunMsg;
  bool _settingsLoaded = false;
  bool _hasExistingPreferences = false;
  bool _onboardingStarted = false;
  bool _onboardingDeferred = false;
  bool _onboardingCompleted = false;
  int _onboardingStep = 0;

  OrgInfo get org => _org;
  String get defaultCurrency => _defaultCurrency;
  PdfTemplate get pdfTemplate => _pdfTemplate;
  PdfPaperSize get pdfPaperSize => _pdfPaperSize;
  int get headerColor => _headerColor;
  int get secondaryColor => _secondaryColor;
  double get a4MarginMm => _a4MarginMm;
  double get thermalMarginMm => _thermalMarginMm;
  double get fontScale => _fontScale;
  Uint8List? get logoBytes => _logoBytes;
  bool get showUnitColumn => _showUnitColumn;
  bool get showWholesaleColumns => _showWholesaleColumns;
  bool get showNotesColumn => _showNotesColumn;
  bool get showPaymentsTable => _showPaymentsTable;
  DigitStyle get digitStyle => _digitStyle;
  String get appLockPinHash => _appLockPinHash;
  bool get appLockEnabled => _appLockEnabled && _appLockPinHash.isNotEmpty;
  bool get appLockConfigured => _appLockPinHash.isNotEmpty;
  int get autoLockSeconds => _autoLockSeconds;
  bool get hideAppPreview => _hideAppPreview;
  bool get voiceCommandsEnabled => _voiceCommandsEnabled;
  bool get voiceContinuous => _voiceContinuous;
  bool get voiceWakeWord => _voiceWakeWord;

  /// العبارة المخصصة الحالية — تُعرض في مركز الأوامر والإعدادات.
  String get voiceWakePhrase => _voiceWakePhrase;
  bool get settingsLoaded => _settingsLoaded;
  bool get hasExistingPreferences => _hasExistingPreferences;
  bool get onboardingStarted => _onboardingStarted;
  bool get onboardingDeferred => _onboardingDeferred;
  bool get onboardingCompleted => _onboardingCompleted;
  int get onboardingStep => _onboardingStep;
  String get zatcaStreet => _zatcaStreet;
  String get zatcaBuildingNumber => _zatcaBuildingNumber;
  String get zatcaPlotIdentification => _zatcaPlotIdentification;
  String get zatcaDistrict => _zatcaDistrict;
  String get zatcaCity => _zatcaCity;
  String get zatcaPostalCode => _zatcaPostalCode;
  String get zatcaRegion => _zatcaRegion;
  String get zatcaEnvironment => _zatcaEnvironment;

  /// حالة النسخ الاحتياطي التلقائي — للعرض في قسم النسخ بالإعدادات.
  bool get autoBackupEnabled => _autoBackupEnabled;
  AutoBackupFrequency get autoBackupFrequency => _autoBackupFrequency;
  String? get autoBackupLastRunIso => _autoBackupLastRunIso;
  bool? get autoBackupLastRunOk => _autoBackupLastRunOk;
  String? get autoBackupLastRunPath => _autoBackupLastRunPath;
  String? get autoBackupLastRunMsg => _autoBackupLastRunMsg;

  /// إعادة قراءة حالة النسخ التلقائي من التفضيلات بعد تشغيل المنسّق
  /// عند بدء التطبيق (المنسّق يكتب التفضيلات مباشرة بعيداً عن دورة
  /// تحميل المزوّد) — تستدعيها شاشة الإعدادات قبل عرض الحالة.
  Future<void> refreshAutoBackupStatus() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _autoBackupEnabled = prefs.getBool(_keyAutoBackupEnabled) ?? false;
      _autoBackupFrequency = parseAutoBackupFrequency(
        prefs.getString(_keyAutoBackupFrequency),
      );
      _autoBackupLastRunIso = prefs.getString(_keyAutoBackupLastRunIso);
      final okRaw = prefs.getInt(_keyAutoBackupLastRunOk);
      _autoBackupLastRunOk = okRaw == null ? null : okRaw == 1;
      _autoBackupLastRunPath = prefs.getString(_keyAutoBackupLastRunPath);
      _autoBackupLastRunMsg = prefs.getString(_keyAutoBackupLastRunMsg);
      notifyListeners();
    } catch (_) {
      // الفحص غير متاح — تبقى الحالة كما تُحمل عند بدء التطبيق.
    }
  }

  /// هل العنوان الضريبي للبائع مكتمل بما يكفي للختم (شارع ومدينة)؟
  bool get zatcaSellerTaxAddressComplete =>
      _zatcaStreet.trim().isNotEmpty && _zatcaCity.trim().isNotEmpty;

  /// قراءة حالة النسخ التلقائي مباشرة من التفضيلات لمنسّق بدء التشغيل —
  /// لا تعتمد على اكتمال load() للمزوّد، فالتشغيل التلقائي يجب ألا
  /// يُفوَّت إن استُدعي قبل اكتمال التحميل ولا يقرأ قيم افتراضية.
  static Future<AutoBackupStartupState> readAutoBackupStartupState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return AutoBackupStartupState(
        enabled: prefs.getBool(_keyAutoBackupEnabled) ?? false,
        frequency: parseAutoBackupFrequency(
          prefs.getString(_keyAutoBackupFrequency),
        ),
        lastRunIso: prefs.getString(_keyAutoBackupLastRunIso),
        defaultCurrency:
            _psStr(prefs, _keyCurrency) ??
            CurrencyCatalog.defaultCurrency.symbol,
      );
    } catch (_) {
      // التفضيلات غير متاحة — تعامل معها كأن النسخ التلقائي معطل.
      return const AutoBackupStartupState(
        enabled: false,
        frequency: AutoBackupFrequency.disabled,
        lastRunIso: null,
        defaultCurrency: '',
      );
    }
  }

  /// تحميل الإعدادات المحفوظة مسبقاً.
  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _hasExistingPreferences = prefs.getKeys().any((k) {
        if (_existingPreferenceKeys.contains(k)) return true;
        // مفاتيح مُسمّاة باسم المتجر (مثل default__orgName) — تُعد موجودة.
        if (k.startsWith('${activeStoreId}__')) {
          final base = k.substring(activeStoreId.length + 2);
          return _perStoreBases.contains(base);
        }
        return false;
      });
      _onboardingStep = (prefs.getInt(_keyOnboardingStep) ?? 0)
          .clamp(0, 3)
          .toInt();
      _onboardingStarted = prefs.getBool(_keyOnboardingStarted) ?? false;
      _onboardingDeferred = prefs.getBool(_keyOnboardingDeferred) ?? false;
      _onboardingCompleted = prefs.getBool(_keyOnboardingCompleted) ?? false;
      _org = OrgInfo(
        name: _psStr(prefs, _keyName) ?? '',
        phone: _psStr(prefs, _keyPhone) ?? '',
        address: _psStr(prefs, _keyAddress) ?? '',
        vatNumber: _psStr(prefs, _keyVat) ?? '',
        email: _psStr(prefs, _keyEmail) ?? '',
        website: _psStr(prefs, _keyWebsite) ?? '',
        logoPath: _psStr(prefs, _keyLogoPath) ?? '',
      );
      _defaultCurrency = _psStr(prefs, _keyCurrency) ?? _defaultCurrency;
      _pdfTemplate = parsePdfTemplate(_psStr(prefs, _keyTemplate) ?? '');
      _pdfPaperSize = parsePdfPaperSize(_psStr(prefs, _keyPaperSize) ?? '');
      _headerColor = _psInt(prefs, _keyHeaderColor) ?? _headerColor;
      _secondaryColor = _psInt(prefs, _keySecondaryColor) ?? _secondaryColor;
      _a4MarginMm = (_psDbl(prefs, _keyA4Margin) ?? _a4MarginMm)
          .clamp(3.0, 24.0)
          .toDouble();
      _thermalMarginMm =
          (_psDbl(prefs, _keyThermalMargin) ?? _thermalMarginMm)
              .clamp(1.0, 8.0)
              .toDouble();
      _fontScale = (_psDbl(prefs, _keyFontScale) ?? _fontScale)
          .clamp(0.8, 1.4)
          .toDouble();
      _logoBytes = await BrandIdentityService.readStoredLogo(_org.logoPath);
      _showUnitColumn = _psBool(prefs, _keyShowUnit) ?? true;
      _showWholesaleColumns = _psBool(prefs, _keyShowWholesale) ?? true;
      _showNotesColumn = _psBool(prefs, _keyShowNotes) ?? true;
      _showPaymentsTable = _psBool(prefs, _keyShowPayments) ?? true;
      _digitStyle = parseDigitStyle(_psStr(prefs, _keyDigitStyle) ?? '');
      _appLockPinHash = prefs.getString(_keyAppLockPin) ?? '';
      _appLockEnabled = prefs.getBool(_keyAppLockEnabled) ?? false;
      _autoLockSeconds = prefs.getInt(_keyAutoLockSeconds) ?? 60;
      _hideAppPreview = prefs.getBool(_keyHidePreview) ?? false;
      _voiceCommandsEnabled = prefs.getBool(_keyVoiceEnabled) ?? true;
      _voiceContinuous = prefs.getBool(_keyVoiceContinuous) ?? false;
      _voiceWakeWord = prefs.getBool(_keyVoiceWakeWord) ?? false;
      _voiceWakePhrase = _sanitizeWakePhrase(
        prefs.getString(_keyVoiceWakePhrase),
      );
      _zatcaStreet = _psStr(prefs, _keyZatcaStreet) ?? '';
      _zatcaBuildingNumber = _psStr(prefs, _keyZatcaBuilding) ?? '';
      _zatcaPlotIdentification = _psStr(prefs, _keyZatcaPlot) ?? '';
      _zatcaDistrict = _psStr(prefs, _keyZatcaDistrict) ?? '';
      _zatcaCity = _psStr(prefs, _keyZatcaCity) ?? '';
      _zatcaPostalCode = _psStr(prefs, _keyZatcaPostal) ?? '';
      _zatcaRegion = _psStr(prefs, _keyZatcaRegion) ?? '';
      _zatcaEnvironment = _sanitizeZatcaEnvironment(
        _psStr(prefs, _keyZatcaEnvironment),
      );
      _autoBackupEnabled = prefs.getBool(_keyAutoBackupEnabled) ?? false;
      _autoBackupFrequency = parseAutoBackupFrequency(
        prefs.getString(_keyAutoBackupFrequency),
      );
      _autoBackupLastRunIso = prefs.getString(_keyAutoBackupLastRunIso);
      final okRaw = prefs.getInt(_keyAutoBackupLastRunOk);
      _autoBackupLastRunOk = okRaw == null ? null : okRaw == 1;
      _autoBackupLastRunPath = prefs.getString(_keyAutoBackupLastRunPath);
      _autoBackupLastRunMsg = prefs.getString(_keyAutoBackupLastRunMsg);
      // إعدادات الولاء (لكل متجر).
      _loyaltyEnabled = _psBool(prefs, _keyLoyaltyEnabled) ?? false;
      _loyaltyPointsPerCurrency =
          _psDbl(prefs, _keyLoyaltyPointsPerCurrency) ?? 1.0;
      _loyaltyPointValue = _psDbl(prefs, _keyLoyaltyPointValue) ?? 0.10;
      _loyaltyMinRedeem = _psDbl(prefs, _keyLoyaltyMinRedeem) ?? 100;
      _loyaltyEarnOnPaidOnly = _psBool(prefs, _keyLoyaltyEarnOnPaidOnly) ?? true;
      _settingsLoaded = true;
      notifyListeners();
    } catch (_) {
      // تعذر فحص التفضيلات: افشل باتجاه فتح التطبيق لا فرض معالج جديد.
      _hasExistingPreferences = true;
      _settingsLoaded = true;
      notifyListeners();
    }
  }

  Future<void> _set(String key, Object value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // المفاتيح الخاصة بالمتجر تُكتب في نطاق مُسمّى باسم المتجر النشط
      // لعزل هوية كل متجر (اسم المنشأة/الرقم الضريبي/الشعار/الألوان/القوالب).
      final storeKey = _perStoreBases.contains(key) ? _ps(key) : key;
      if (value is String) {
        await prefs.setString(storeKey, value);
      } else if (value is bool) {
        await prefs.setBool(storeKey, value);
      } else if (value is int) {
        await prefs.setInt(storeKey, value);
      } else if (value is double) {
        await prefs.setDouble(storeKey, value);
      }
    } catch (_) {
      // الحفظ غير متاح — القيمة تبقى للجلسة الحالية فقط.
    }
  }

  /// تحديث العملة الافتراضية.
  Future<void> updateDefaultCurrency(String currency) async {
    final value = currency.trim();
    if (_defaultCurrency == value) return;
    _defaultCurrency = value;
    notifyListeners();
    await _set(_keyCurrency, value);
  }

  /// تحديث تفضيلات النسخ الاحتياطي التلقائي (التفعيل والتكرار معاً
  /// بكتابة واحدة حتى تبقى الحالة المخزنة متسقة دائماً).
  Future<void> updateAutoBackup({
    required bool enabled,
    required AutoBackupFrequency frequency,
  }) async {
    _autoBackupEnabled = enabled;
    _autoBackupFrequency = frequency;
    notifyListeners();
    await _set(_keyAutoBackupEnabled, enabled);
    await _set(_keyAutoBackupFrequency, frequency.storageKey);
  }

  /// تسجيل نتيجة تشغيل نسخة تلقائية (نجاح أو فشل) في التفضيلات.
  Future<void> recordAutoBackupRun(AutoBackupRunResult result) async {
    _autoBackupLastRunIso = result.startedAt.toIso8601String();
    _autoBackupLastRunOk = result.ok;
    _autoBackupLastRunPath = result.path;
    _autoBackupLastRunMsg = result.message;
    notifyListeners();
    await _set(_keyAutoBackupLastRunIso, _autoBackupLastRunIso!);
    await _set(_keyAutoBackupLastRunOk, result.ok ? 1 : 0);
    if (result.path != null) {
      await _set(_keyAutoBackupLastRunPath, result.path!);
    }
    if (result.message != null) {
      await _set(_keyAutoBackupLastRunMsg, result.message!);
    }
  }

  // ---------- تذكيرات الإشعارات المحلية: آخر عرض للملخص الأسبوعي ----------

  static const String _keyWeeklySummaryLastShownIso =
      'weeklySummaryLastShownIso';

  /// آخر مرة عُرض فيها ملخص الأسبوع (ISO) — لقراءة جدولة التذكيرات.
  static Future<String?> readWeeklySummaryLastShown() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_keyWeeklySummaryLastShownIso);
    } catch (_) {
      return null;
    }
  }

  /// تسجيل أنّ الملخص الأسبوعي عُرض الآن (لإعادة ضبط مؤقت التذكير).
  Future<void> recordWeeklySummaryShown() async {
    final iso = DateTime.now().toIso8601String();
    await _set(_keyWeeklySummaryLastShownIso, iso);
  }

  // ---------- إعدادات الولاء (البند 11) ----------
  bool _loyaltyEnabled = false;
  double _loyaltyPointsPerCurrency = 1.0;
  double _loyaltyPointValue = 0.10;
  double _loyaltyMinRedeem = 100;
  bool _loyaltyEarnOnPaidOnly = true;

  bool get loyaltyEnabled => _loyaltyEnabled;
  double get loyaltyPointsPerCurrency => _loyaltyPointsPerCurrency;
  double get loyaltyPointValue => _loyaltyPointValue;
  double get loyaltyMinRedeem => _loyaltyMinRedeem;
  bool get loyaltyEarnOnPaidOnly => _loyaltyEarnOnPaidOnly;

  /// سياسة الولاء الفعّالة (تُمرّر للمحرك عند كسب/استرداد النقاط).
  LoyaltyPolicy loyaltyPolicy() => LoyaltyPolicy(
        pointsPerCurrency: _loyaltyPointsPerCurrency,
        pointValue: _loyaltyPointValue,
        minRedeemPoints: _loyaltyMinRedeem,
        earnOnPaidOnly: _loyaltyEarnOnPaidOnly,
      );

  /// تحديث إعدادات الولاء (null يعني إبقاء القيمة كما هي).
  Future<void> updateLoyaltySettings({
    bool? enabled,
    double? pointsPerCurrency,
    double? pointValue,
    double? minRedeem,
    bool? earnOnPaidOnly,
  }) async {
    if (enabled != null) {
      _loyaltyEnabled = enabled;
      await _set(_keyLoyaltyEnabled, enabled);
    }
    if (pointsPerCurrency != null && pointsPerCurrency > 0) {
      _loyaltyPointsPerCurrency = pointsPerCurrency;
      await _set(_keyLoyaltyPointsPerCurrency, pointsPerCurrency);
    }
    if (pointValue != null) {
      final safePv = pointValue < 0 ? 0.0 : pointValue;
      _loyaltyPointValue = safePv;
      await _set(_keyLoyaltyPointValue, safePv);
    }
    if (minRedeem != null) {
      final safeMr = minRedeem < 0 ? 0.0 : minRedeem;
      _loyaltyMinRedeem = safeMr;
      await _set(_keyLoyaltyMinRedeem, safeMr);
    }
    if (earnOnPaidOnly != null) {
      _loyaltyEarnOnPaidOnly = earnOnPaidOnly;
      await _set(_keyLoyaltyEarnOnPaidOnly, earnOnPaidOnly);
    }
    notifyListeners();
  }

  /// تحديث بيانات المؤسسة (null يعني إبقاء القيمة كما هي).
  Future<void> updateOrg({
    String? name,
    String? phone,
    String? address,
    String? vatNumber,
    String? email,
    String? website,
    String? logoPath,
  }) async {
    _org = OrgInfo(
      name: name ?? _org.name,
      phone: phone ?? _org.phone,
      address: address ?? _org.address,
      vatNumber: vatNumber ?? _org.vatNumber,
      email: email ?? _org.email,
      website: website ?? _org.website,
      logoPath: logoPath ?? _org.logoPath,
    );
    if (logoPath != null) {
      _logoBytes = await BrandIdentityService.readStoredLogo(logoPath);
    }
    notifyListeners();
    if (name != null) await _set(_keyName, name);
    if (phone != null) await _set(_keyPhone, phone);
    if (address != null) await _set(_keyAddress, address);
    if (vatNumber != null) await _set(_keyVat, vatNumber);
    if (email != null) await _set(_keyEmail, email);
    if (website != null) await _set(_keyWebsite, website);
    if (logoPath != null) await _set(_keyLogoPath, logoPath);
  }

  /// تحديث إعدادات PDF دفعة واحدة.
  Future<void> updatePdfOptions({
    PdfTemplate? template,
    PdfPaperSize? paperSize,
    int? headerColor,
    int? secondaryColor,
    double? a4MarginMm,
    double? thermalMarginMm,
    double? fontScale,
    bool? showUnitColumn,
    bool? showWholesaleColumns,
    bool? showNotesColumn,
    bool? showPaymentsTable,
  }) async {
    if (template != null && template != _pdfTemplate) {
      _pdfTemplate = template;
      await _set(_keyTemplate, template.storage);
    }
    if (paperSize != null && paperSize != _pdfPaperSize) {
      _pdfPaperSize = paperSize;
      await _set(_keyPaperSize, paperSize.storage);
    }
    if (headerColor != null && headerColor != _headerColor) {
      _headerColor = headerColor;
      await _set(_keyHeaderColor, headerColor);
    }
    if (secondaryColor != null && secondaryColor != _secondaryColor) {
      _secondaryColor = secondaryColor;
      await _set(_keySecondaryColor, secondaryColor);
    }
    if (a4MarginMm != null) {
      final value = a4MarginMm.clamp(3.0, 24.0).toDouble();
      if (value != _a4MarginMm) {
        _a4MarginMm = value;
        await _set(_keyA4Margin, value);
      }
    }
    if (thermalMarginMm != null) {
      final value = thermalMarginMm.clamp(1.0, 8.0).toDouble();
      if (value != _thermalMarginMm) {
        _thermalMarginMm = value;
        await _set(_keyThermalMargin, value);
      }
    }
    if (fontScale != null) {
      final value = fontScale.clamp(0.8, 1.4).toDouble();
      if (value != _fontScale) {
        _fontScale = value;
        await _set(_keyFontScale, value);
      }
    }
    if (showUnitColumn != null && showUnitColumn != _showUnitColumn) {
      _showUnitColumn = showUnitColumn;
      await _set(_keyShowUnit, showUnitColumn);
    }
    if (showWholesaleColumns != null &&
        showWholesaleColumns != _showWholesaleColumns) {
      _showWholesaleColumns = showWholesaleColumns;
      await _set(_keyShowWholesale, showWholesaleColumns);
    }
    if (showNotesColumn != null && showNotesColumn != _showNotesColumn) {
      _showNotesColumn = showNotesColumn;
      await _set(_keyShowNotes, showNotesColumn);
    }
    if (showPaymentsTable != null && showPaymentsTable != _showPaymentsTable) {
      _showPaymentsTable = showPaymentsTable;
      await _set(_keyShowPayments, showPaymentsTable);
    }
    notifyListeners();
  }

  /// تحديث نمط الأرقام.
  Future<void> updateDigitStyle(DigitStyle style) async {
    if (_digitStyle == style) return;
    _digitStyle = style;
    notifyListeners();
    await _set(_keyDigitStyle, style.storage);
  }

  /// البيئات الصالحة لخزنة الإعدادات (مطابقة لقيم ZatcaEnvironment).
  static const Set<String> zatcaEnvironmentValues = {
    'compliance',
    'simulation',
    'production',
  };

  static String _sanitizeZatcaEnvironment(String? value) {
    final v = value?.trim() ?? '';
    return zatcaEnvironmentValues.contains(v) ? v : 'compliance';
  }

  /// تحديث إعدادات ختم ZATCA (null يعني إبقاء القيمة كما هي).
  Future<void> updateZatca({
    String? street,
    String? buildingNumber,
    String? plotIdentification,
    String? district,
    String? city,
    String? postalCode,
    String? region,
    String? environment,
  }) async {
    if (street != null) _zatcaStreet = street.trim();
    if (buildingNumber != null) {
      _zatcaBuildingNumber = buildingNumber.trim();
    }
    if (plotIdentification != null) {
      _zatcaPlotIdentification = plotIdentification.trim();
    }
    if (district != null) _zatcaDistrict = district.trim();
    if (city != null) _zatcaCity = city.trim();
    if (postalCode != null) _zatcaPostalCode = postalCode.trim();
    if (region != null) _zatcaRegion = region.trim();
    if (environment != null) {
      _zatcaEnvironment = _sanitizeZatcaEnvironment(environment);
      await _set(_keyZatcaEnvironment, _zatcaEnvironment);
    }
    notifyListeners();
    if (street != null) await _set(_keyZatcaStreet, _zatcaStreet);
    if (buildingNumber != null) {
      await _set(_keyZatcaBuilding, _zatcaBuildingNumber);
    }
    if (plotIdentification != null) {
      await _set(_keyZatcaPlot, _zatcaPlotIdentification);
    }
    if (district != null) await _set(_keyZatcaDistrict, _zatcaDistrict);
    if (city != null) await _set(_keyZatcaCity, _zatcaCity);
    if (postalCode != null) await _set(_keyZatcaPostal, _zatcaPostalCode);
    if (region != null) await _set(_keyZatcaRegion, _zatcaRegion);
  }

  /// تفضيلات الأوامر الصوتية (تُحفظ محلياً وتُطبّق في مركز الأوامر).
  ///
  /// [wakePhrase] (v0.3.16): عبارة كلمة السحرية المخصصة — تُرفض أي
  /// عبارة لا تجتاز [WakeWordEngine.validateCustomPhrase] فلا تتغير
  /// القيمة ولا تُحفظ شيئاً (المستدعي يتحقق أولاً في الواجهة ليعرض
  /// الخطأ، والمصحِّح هنا شبكة أمان للقيم التالفة من التخزين).
  Future<void> updateVoiceOptions({
    bool? enabled,
    bool? continuous,
    bool? wakeWord,
    String? wakePhrase,
  }) async {
    var changed = false;
    if (enabled != null && enabled != _voiceCommandsEnabled) {
      _voiceCommandsEnabled = enabled;
      changed = true;
    }
    if (continuous != null && continuous != _voiceContinuous) {
      _voiceContinuous = continuous;
      changed = true;
    }
    if (wakeWord != null && wakeWord != _voiceWakeWord) {
      _voiceWakeWord = wakeWord;
      changed = true;
    }
    if (wakePhrase != null && wakePhrase.trim() != _voiceWakePhrase) {
      if (WakeWordEngine.validateCustomPhrase(wakePhrase) == null) {
        _voiceWakePhrase = wakePhrase.trim();
        changed = true;
      }
    }
    if (!changed) return;
    notifyListeners();
    if (enabled != null) await _set(_keyVoiceEnabled, _voiceCommandsEnabled);
    if (continuous != null) {
      await _set(_keyVoiceContinuous, _voiceContinuous);
    }
    if (wakeWord != null) await _set(_keyVoiceWakeWord, _voiceWakeWord);
    if (wakePhrase != null &&
        WakeWordEngine.validateCustomPhrase(wakePhrase) == null) {
      await _set(_keyVoiceWakePhrase, _voiceWakePhrase);
    }
  }

  /// تنقية العبارة المقروءة من التخزين: فارغة أو غير صالحة → الافتراضية.
  static String _sanitizeWakePhrase(String? stored) {
    final t = (stored ?? '').trim();
    if (t.isEmpty) return WakeWordEngine.defaultWakePhrase;
    return WakeWordEngine.validateCustomPhrase(t) == null
        ? t
        : WakeWordEngine.defaultWakePhrase;
  }

  /// إعدادات قفل التطبيق.
  Future<void> updateAppLock({
    String? pinHash,
    bool? enabled,
    int? autoLockSeconds,
    bool? hideAppPreview,
  }) async {
    if (pinHash != null) {
      _appLockPinHash = pinHash;
      await _set(_keyAppLockPin, pinHash);
    }
    if (enabled != null) {
      _appLockEnabled = enabled;
      await _set(_keyAppLockEnabled, enabled);
    }
    if (autoLockSeconds != null) {
      _autoLockSeconds = autoLockSeconds;
      await _set(_keyAutoLockSeconds, autoLockSeconds);
    }
    if (hideAppPreview != null) {
      _hideAppPreview = hideAppPreview;
      await _set(_keyHidePreview, hideAppPreview);
    }
    notifyListeners();
  }

  /// بدء إعداد أول مرة أو الاستكمال التلقائي بعد إغلاق التطبيق.
  Future<void> startOnboarding() async {
    _onboardingStarted = true;
    _onboardingDeferred = false;
    notifyListeners();
    await _set(_keyOnboardingStarted, true);
    await _set(_keyOnboardingDeferred, false);
  }

  /// حفظ الخطوة الحالية كي يعود المستخدم إليها بعد إعادة فتح التطبيق.
  Future<void> saveOnboardingStep(int step) async {
    final value = step.clamp(0, 3).toInt();
    if (_onboardingStep == value) return;
    _onboardingStep = value;
    notifyListeners();
    await _set(_keyOnboardingStep, value);
  }

  /// إغلاق المعالج مؤقتاً مع إبقاء الخطوة قابلة للاستئناف من الإعدادات.
  Future<void> deferOnboarding() async {
    _onboardingStarted = true;
    _onboardingDeferred = true;
    notifyListeners();
    await _set(_keyOnboardingStarted, true);
    await _set(_keyOnboardingDeferred, true);
  }

  /// إنهاء الإعداد أو تخطيه؛ يمكن فتحه مجدداً من شاشة الإعدادات.
  Future<void> completeOnboarding() async {
    _onboardingStarted = true;
    _onboardingDeferred = false;
    _onboardingCompleted = true;
    notifyListeners();
    await _set(_keyOnboardingStarted, true);
    await _set(_keyOnboardingDeferred, false);
    await _set(_keyOnboardingCompleted, true);
  }

  /// تجهيز رابط الإعدادات: يحتفظ بالتقدم، ويبدأ من البداية عند المراجعة.
  Future<void> prepareOnboardingFromSettings() async {
    if (_onboardingCompleted) {
      _onboardingCompleted = false;
      _onboardingStep = 0;
      await _set(_keyOnboardingCompleted, false);
      await _set(_keyOnboardingStep, 0);
    }
    _onboardingStarted = true;
    _onboardingDeferred = true;
    notifyListeners();
    await _set(_keyOnboardingStarted, true);
    await _set(_keyOnboardingDeferred, true);
  }
}
