/// بيانات عامة ثابتة عن التطبيق (تُستخدم في شاشة "حول" والتصديرات).
class AppMeta {
  AppMeta._();

  /// اسم التطبيق المعروض.
  static const String appName = 'فاتورة';

  /// إصدار التطبيق الحالي (يطابق pubspec.yaml) — تكامل ExtendedAccessibility.
  static const String version = '0.4.2';

  /// نص وصف قصير.
  static const String tagline =
      'نظام محاسبي وتجاري ذكي: فواتير وعروض أسعار ومشتريات ومخزون '
      'ومصروفات وتحصيل وتقارير ودفتر أستاذ ومحرك ذكاء محلي بأوامر '
      'عربية ومسح فواتير بالكاميرا ونسخ مشفرة AES-256 — دون إنترنت';

  /// بطاقة المطور.
  static const String developer = 'المطور: رشيد الحداد';
}
