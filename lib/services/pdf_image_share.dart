/// مشاركة مستند PDF كصورة PNG بالتخطيط والتوقيع نفسيهما (تُرسَم صفحات الـPDF
/// نفسه، فلا يوجد قالب ثانٍ يمكن أن يختلف عنه).
library;

import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import 'file_service.dart';

class PdfImageShare {
  PdfImageShare._();

  /// يحوّل صفحات الـPDF إلى صور PNG (صفحة لكل ملف).
  static Future<List<Uint8List>> rasterize(
    List<int> pdf, {
    double dpi = 170,
  }) async {
    final out = <Uint8List>[];
    await for (final page in Printing.raster(
      Uint8List.fromList(pdf),
      dpi: dpi,
    )) {
      out.add(frame(await page.toPng()));
    }
    if (out.isEmpty) throw StateError('لا صفحات');
    return out;
  }

  /// يضع الصفحة على خلفية بيضاء معتمة (الـPNG الخام شفاف فيظهر أسود في المعاينات
  /// الداكنة) مع هامش وتقارب لنسبة 6:5 حتى لا تقصّ معاينات المشاركة الأطراف.
  static Uint8List frame(
    Uint8List png, {
    double margin = 0.06,
    double maxAspect = 1.2,
  }) {
    final src = img.decodePng(png);
    if (src == null) return png;
    final m = (src.width * margin).round();
    var w = src.width + 2 * m;
    var h = src.height + 2 * m;
    if (w / h > maxAspect) h = (w / maxAspect).round();
    final canvas = img.Image(width: w, height: h, numChannels: 3)
      ..clear(img.ColorRgb8(255, 255, 255));
    img.compositeImage(
      canvas,
      src,
      dstX: ((w - src.width) / 2).round(),
      dstY: ((h - src.height) / 2).round(),
    );
    return Uint8List.fromList(img.encodePng(canvas));
  }

  /// يحفظ الصور ويشاركها. [baseName] بلا امتداد.
  static Future<void> share(
    List<int> pdf, {
    required String baseName,
    String? subject,
  }) async {
    final pages = await rasterize(pdf);
    final files = <XFile>[];
    for (var i = 0; i < pages.length; i++) {
      final suffix = pages.length == 1 ? '' : '_${i + 1}';
      final path = await FileService.saveBytes(
        pages[i],
        '$baseName$suffix.png',
        folder: 'Fatoora_Exports',
      );
      files.add(XFile(path, mimeType: 'image/png'));
    }
    await Share.shareXFiles(files, subject: subject);
  }
}
