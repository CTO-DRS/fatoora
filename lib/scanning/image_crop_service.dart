/// خدمة قص صورة الفاتورة قبل القراءة الضوئية — نقي Dart بلا إضافات أصلية.
///
/// تستخدم حزمة `image` لفك تشفير الصورة وقص مستطيل منها وإعادة تشفيرها،
/// فتُحسَّن دقة OCR بتركيز المنطقة المهمة (نص الفاتورة) وحذف الحواف
/// والخلفية غير ذات الصلة. الدوال النقية قابلة للاختبار بلا جهاز.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

/// مستطيل قص كسور من أبعاد الصورة الأصلية (0..1)، فتبقى القيمة
/// مستقلة عن دقة الصورة وقابلة للاختبار بلا فك تشفير فعلي.
class CropRect {
  const CropRect({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  /// الإزاحة الأفقية للزاوية اليسرى ككسر من العرض (0..1).
  final double x;
  final double y;
  final double width;
  final double height;

  bool get isValid =>
      x >= 0 &&
      y >= 0 &&
      width > 0 &&
      height > 0 &&
      (x + width) <= 1.0001 &&
      (y + height) <= 1.0001;

  /// مستطيل القص الكامل (الصورة كما هي).
  static const CropRect full = CropRect(x: 0, y: 0, width: 1, height: 1);
}

/// نتيجة القص: بايتات الصورة المقصوصة ودقتها.
class CropResult {
  const CropResult({
    required this.bytes,
    required this.width,
    required this.height,
  });

  final Uint8List bytes;
  final int width;
  final int height;
}

/// يدمج الشفافية فوق خلفية بيضاء معتمة حتى لا تظهر الصور الشفافة سوداء.
img.Image flattenOnWhite(img.Image src) {
  final base = img.Image(width: src.width, height: src.height, numChannels: 3);
  img.fill(base, color: img.ColorRgb8(255, 255, 255));
  img.compositeImage(base, src);
  return base;
}

/// قص بايتات صورة وفق مستطيل كسري. يعيد PNG مقصوصاً أو null عند فشل
/// فك التشفير. دالة نقية (لا تلمس القرص) قابلة للاختبار.
CropResult? cropBytes(Uint8List src, CropRect rect) {
  if (!rect.isValid) return null;
  final decoded = img.decodeImage(src);
  if (decoded == null) return null;
  final px = (rect.x * decoded.width).round();
  final py = (rect.y * decoded.height).round();
  final pw = (rect.width * decoded.width).round();
  final ph = (rect.height * decoded.height).round();
  if (pw < 1 || ph < 1) return null;
  var cropped = img.copyCrop(decoded, x: px, y: py, width: pw, height: ph);
  cropped = flattenOnWhite(cropped);
  final out = img.encodePng(cropped);
  return CropResult(
    bytes: Uint8List.fromList(out),
    width: cropped.width,
    height: cropped.height,
  );
}

/// قص صورة من مسار وحفظ الناتج في ملف مؤقت وإرجاع مساره.
/// يعيد مسار الصورة الأصلية كما هي إن فشل القص (تحلّم بلا فقدان).
Future<String> cropImageFile(String sourcePath, CropRect rect) async {
  final src = await File(sourcePath).readAsBytes();
  final result = cropBytes(src, rect);
  if (result == null) return sourcePath;
  final dir = await Directory.systemTemp.createTemp('fatoora-crop-');
  final name =
      'cropped_${DateTime.now().millisecondsSinceEpoch}${p.extension(sourcePath)}';
  final out = File(p.join(dir.path, '$name.png'));
  await out.writeAsBytes(result.bytes, flush: true);
  return out.path;
}
