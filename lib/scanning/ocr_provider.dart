/// واجهة موحدة لمزودي OCR — Document Intelligence.
///
/// المبادئ الصارمة:
/// 1. لا مفاتيح API داخل التطبيق إطلاقاً.
/// 2. المحرك المحلي أولاً (يعمل دون إنترنت عبر ML Kit on-device).
/// 3. الخدمات السحابية اختيارية تماماً ولا تُستدعى دون موافقة صريحة
///    من المستخدم (لا تُرسل صور الفواتير لأي جهة تلقائياً).
/// 4. سلسلة مزودين مع إعادة محاولة وتقييم جودة النتائج.
library;

import 'ocr_parser.dart';

/// نتيجة قراءة موحدة من أي مزود.
class OcrResult {
  const OcrResult({
    required this.text,
    required this.provider,
    required this.confidence,
    this.pagesProcessed = 1,
    this.error,
  });

  /// النص الخام المستخرج.
  final String text;

  /// اسم المزود (local_mlkit, cloud_tesseract ...).
  final String provider;

  /// ثقة إجمالية 0..1 (تقدير جودة النتائج).
  final double confidence;

  final int pagesProcessed;

  /// خطأ إن فشل المزود (null عند النجاح).
  final String? error;

  bool get ok => error == null && text.trim().isNotEmpty;

  /// تحويل مباشر إلى بيانات فاتورة منظمة.
  OcrInvoiceData toInvoiceData() => OcrInvoiceParser.parse(text);
}

/// واجهة مزود OCR.
abstract class OcrProvider {
  /// اسم المزود للعرض والسجلات.
  String get name;

  /// هل يعمل دون إنترنت؟
  bool get worksOffline;

  /// هل يتطلب موافقة المستخدم قبل الإرسال (السحابية دائماً)؟
  bool get requiresUserConsent => !worksOffline;

  /// قراءة صورة (بايتات أو مسار حسب المزود) وإرجاع نص.
  Future<OcrResult> recognize(Object source, {String? language});
}

/// سلسلة المزودين: محلي أولاً ثم البدائل مع إعادة المحاولة.
class OcrPipeline {
  OcrPipeline({required this.providers, this.maxRetries = 1});

  /// المزودون بالترتيب المفضل.
  final List<OcrProvider> providers;

  final int maxRetries;

  /// تشغيل السلسلة على مصدر (مسار ملف عادة).
  ///
  /// [allowCloud]: موافقة المستخدم الصريحة — الافتراضي false إجباري،
  /// فلا يُجرّب أي مزود سحابي دونها.
  Future<OcrResult> run(
    Object source, {
    bool allowCloud = false,
    String? language,
  }) async {
    OcrResult? lastError;
    for (final p in providers) {
      if (!p.worksOffline && !allowCloud) continue;
      for (var attempt = 0; attempt <= maxRetries; attempt++) {
        try {
          final result = await p.recognize(source, language: language);
          if (result.ok) {
            return result;
          }
          lastError = result;
        } catch (e) {
          lastError = OcrResult(
            text: '',
            provider: p.name,
            confidence: 0,
            error: '$e',
          );
        }
      }
    }
    return lastError ??
        const OcrResult(
          text: '',
          provider: 'none',
          confidence: 0,
          error: 'لا يوجد مزود OCR متاح',
        );
  }
}

/// تقييم جودة نتيجة OCR (نقي قابل للاختبار).
class OcrQuality {
  OcrQuality._();

  /// درجة جودة 0..1 بناءً على البيانات المستخرجة.
  static double score(OcrInvoiceData data) {
    var s = 0.0;
    var weight = 0.0;
    void add(String key, double w, bool present) {
      weight += w;
      if (present) s += w;
    }

    add('اسم العميل', 0.2, data.clientName.isNotEmpty);
    add('رقم الفاتورة', 0.1, data.invoiceNumber.isNotEmpty);
    add('التاريخ', 0.1, data.dateIso.isNotEmpty);
    add('أسطر الأصناف', 0.35, data.lines.isNotEmpty);
    add('الإجمالي', 0.15, data.total != null);
    add('الضريبة', 0.1, data.vatAmount != null || data.vatRate != null);
    final base = weight > 0 ? s / weight : 0.0;
    // خصم الصفوف المشبوهة.
    final suspects = data.lines.where((l) => l.suspect).length;
    final penalty = data.lines.isEmpty
        ? 0.0
        : (suspects / data.lines.length) * 0.3;
    return (base - penalty).clamp(0, 1);
  }
}
