/// ثوابت الخطوط المستخدمة في التطبيق وملفات PDF.
///
/// - Noto Sans Arabic: خط واجهة التطبيق (واضح ومتوازن للأعمال العربية).
/// - Amiri: خط ملفات PDF (يتضمن أشكال العرض العربية U+FE70-FEFF
///   التي تعتمد عليها حزمة pdf لتشكيل الحروف العربية بشكل سليم).
class AppFonts {
  AppFonts._();

  /// عائلة خط الواجهة (مصرَّحة في pubspec.yaml).
  static const String family = 'NotoSansArabic';

  /// خط واجهة إضافي للعناوين إن لزم.
  static const String semiBoldFile = 'NotoSansArabic[wdth,wght].ttf';

  /// ملفات خط PDF (عائلة Amiri).
  static const String pdfRegularFile = 'Amiri-Regular.ttf';
  static const String pdfBoldFile = 'Amiri-Bold.ttf';
  static const String pdfFamily = 'Amiri';
}
