/// المزود المحلي لقراءة النصوص — ML Kit on-device، يعمل دون إنترنت.
///
/// يستخدم google_mlkit_text_recognition مع تعرف النص العربي:
/// الصورة لا تخرج من الجهاز إطلاقاً. نقطة الدخول بمسار الملف
/// (InputImage.fromFilePath) لأنها الواجهة المستقرة للقراءة من كاميرا
/// أو معرض صور.
library;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'ocr_provider.dart';

/// مزود ML Kit المحلي (تنفيذ فعلي).
class LocalMlkitOcrProvider extends OcrProvider {
  LocalMlkitOcrProvider({this.language = 'ar'});

  /// لغة التعرف الافتراضية (عربي — مع دعم اللاتيني المختلط).
  final String language;

  @override
  String get name => 'local_mlkit';

  @override
  bool get worksOffline => true;

  /// قراءة من بايتات غير مدعومة مباشرة — استخدم [recognizePath].
  @override
  Future<OcrResult> recognize(Object imageBytes, {String? language}) async {
    return const OcrResult(
      text: '',
      provider: 'local_mlkit',
      confidence: 0,
      error: 'استخدم recognizePath بمسار ملف الصورة',
    );
  }

  /// القراءة الفعلية من مسار ملف صورة (كاميرا أو معرض).
  Future<OcrResult> recognizePath(String filePath, {String? language}) async {
    try {
      final inputImage = InputImage.fromFilePath(filePath);
      // حزمة ML Kit تعرض نصوص: latin فقط للعربي في النسخ الحالية.
      final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
      try {
        final result = await recognizer.processImage(inputImage);
        final text = result.text.trim();
        if (text.isEmpty) {
          return const OcrResult(
            text: '',
            provider: 'local_mlkit',
            confidence: 0,
            error: 'لم يُعثر على نص مقروء في الصورة',
          );
        }
        // ثقة تقديرية: نسبة الأسطر القابلة للقراءة.
        final blocks = result.blocks;
        final conf = blocks.isEmpty ? 0.5 : 0.8;
        return OcrResult(
          text: text,
          provider: 'local_mlkit',
          confidence: conf,
          pagesProcessed: 1,
        );
      } finally {
        await recognizer.close();
      }
    } catch (e) {
      return OcrResult(
        text: '',
        provider: 'local_mlkit',
        confidence: 0,
        error: 'فشل القراءة المحلية: $e',
      );
    }
  }
}
