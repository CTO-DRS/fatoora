/// نموذج ملف تعريف متجر — هوية متجر مستقلة (اسم، شعار، ألوان، عملة،
/// نشاط، لغة) ضمن نظام المتاجر المتعددة.
///
/// كل ملف تعريف مرتبط بقاعدة بيانات SQLite منفصلة:
/// - المتجر الافتراضي (id = 'default') يستخدم `fatoora.db` الموجودة
///   (توافق خلفي كامل، بلا ترحيل ولا فقدان بيانات).
/// - المتاجر الإضافية تستخدم `fatoora_<id>.db`.
///
/// الألوان الافتراضية: النعناعي #12B886 والتيل #0F766E (لا ذهبي).
library;

import 'dart:math';

import 'store_time_zone.dart';

/// أنواع النشاط المدعومة (تُستخدم لاقتراح قوالب الأصناف).
class StoreActivity {
  const StoreActivity._(this.id, this.label);
  final String id;
  final String label;

  static const StoreActivity general = StoreActivity._('general', 'عام');
  static const StoreActivity jewelry = StoreActivity._('jewelry', 'مجوهرات');
  static const StoreActivity clothing = StoreActivity._('clothing', 'ملابس');
  static const StoreActivity restaurant = StoreActivity._('restaurant', 'مطعم');
  static const StoreActivity wholesale = StoreActivity._('wholesale', 'جملة');
  static const StoreActivity grocery = StoreActivity._('grocery', 'بقالة');

  static const List<StoreActivity> all = [
    general,
    jewelry,
    clothing,
    restaurant,
    wholesale,
    grocery,
  ];

  static StoreActivity byId(String id) {
    for (final a in all) {
      if (a.id == id) return a;
    }
    return general;
  }
}

/// ملف تعريف متجر واحد.
class StoreProfile {
  StoreProfile({
    required this.id,
    required this.name,
    this.phone = '',
    this.address = '',
    this.vatNumber = '',
    this.email = '',
    this.website = '',
    this.logoPath = '',
    this.accentColorValue = 0xFF12B886,
    this.darkColorValue = 0xFF0F766E,
    this.currency = 'SAR',
    this.activityId = 'general',
    this.locale = 'ar',
    this.timeZoneId = StoreTimeZone.systemId,
    this.pdfTemplateIndex = 0,
    this.createdAtIso = '',
  });

  /// معرّف فريد (ثابت للمتجر الافتراضي = 'default').
  final String id;

  /// اسم المتجر (يظهر في الفواتير والبطاقات).
  String name;

  String phone;
  String address;
  String vatNumber;
  String email;
  String website;

  /// مسار الشعار (نسبي لمجلد brand الخاص بـ BrandIdentityService).
  String logoPath;

  /// لون الإطار/الترويسة (افتراضي: النعناعي #12B886).
  int accentColorValue;

  /// لون النصوص الداكنة (افتراضي: التيل #0F766E).
  int darkColorValue;

  /// العملة الافتراضية للمتجر.
  String currency;

  /// نوع النشاط (general/jewelry/clothing/restaurant/wholesale/grocery).
  String activityId;

  /// اللغة المفضلة ('ar' أو 'en').
  String locale;

  /// معرّف منطقة IANA للمتجر أو `system` لاستخدام توقيت الجهاز.
  String timeZoneId;

  /// قالب PDF المفضل (0=classic, 1=modern, 2=compact).
  int pdfTemplateIndex;

  String createdAtIso;

  /// هل هذا هو المتجر الافتراضي؟
  bool get isDefault => id == 'default';

  StoreActivity get activity => StoreActivity.byId(activityId);

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'phone': phone,
    'address': address,
    'vat_number': vatNumber,
    'email': email,
    'website': website,
    'logo_path': logoPath,
    'accent_color': accentColorValue,
    'dark_color': darkColorValue,
    'currency': currency,
    'activity_id': activityId,
    'locale': locale,
    'time_zone_id': timeZoneId,
    'pdf_template': pdfTemplateIndex,
    'created_at': createdAtIso,
  };

  factory StoreProfile.fromMap(Map<String, Object?> map) => StoreProfile(
    id: '${map['id'] ?? 'default'}',
    name: '${map['name'] ?? ''}',
    phone: '${map['phone'] ?? ''}',
    address: '${map['address'] ?? ''}',
    vatNumber: '${map['vat_number'] ?? ''}',
    email: '${map['email'] ?? ''}',
    website: '${map['website'] ?? ''}',
    logoPath: '${map['logo_path'] ?? ''}',
    accentColorValue: _toInt(map['accent_color']) ?? 0xFF12B886,
    darkColorValue: _toInt(map['dark_color']) ?? 0xFF0F766E,
    currency: '${map['currency'] ?? 'SAR'}',
    activityId: '${map['activity_id'] ?? 'general'}',
    locale: '${map['locale'] ?? 'ar'}',
    timeZoneId: StoreTimeZone.normalize(
      '${map['time_zone_id'] ?? StoreTimeZone.systemId}',
    ),
    pdfTemplateIndex: _toInt(map['pdf_template']) ?? 0,
    createdAtIso: '${map['created_at'] ?? ''}',
  );

  StoreProfile copyWith({
    String? name,
    String? phone,
    String? address,
    String? vatNumber,
    String? email,
    String? website,
    String? logoPath,
    int? accentColorValue,
    int? darkColorValue,
    String? currency,
    String? activityId,
    String? locale,
    String? timeZoneId,
    int? pdfTemplateIndex,
  }) => StoreProfile(
    id: id,
    name: name ?? this.name,
    phone: phone ?? this.phone,
    address: address ?? this.address,
    vatNumber: vatNumber ?? this.vatNumber,
    email: email ?? this.email,
    website: website ?? this.website,
    logoPath: logoPath ?? this.logoPath,
    accentColorValue: accentColorValue ?? this.accentColorValue,
    darkColorValue: darkColorValue ?? this.darkColorValue,
    currency: currency ?? this.currency,
    activityId: activityId ?? this.activityId,
    locale: locale ?? this.locale,
    timeZoneId: timeZoneId ?? this.timeZoneId,
    pdfTemplateIndex: pdfTemplateIndex ?? this.pdfTemplateIndex,
    createdAtIso: createdAtIso,
  );

  /// يولّد معرّفاً فريداً لمتجر جديد (طابع زمني بالميكروثانية + 8 أحرف عشوائية).
  static String generateId() {
    final r = Random();
    final ts = DateTime.now().microsecondsSinceEpoch.toRadixString(16);
    final suffix = List.generate(
      8,
      (_) => r.nextInt(16).toRadixString(16),
    ).join();
    return '${ts.substring(ts.length > 10 ? ts.length - 10 : 0)}$suffix';
  }

  static int? _toInt(Object? v) {
    if (v == null) return null;
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse('$v');
  }
}
