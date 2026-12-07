/// مشاركة مستند PDF كصورة PNG بالتخطيط والتوقيع نفسيهما (تُرسَم صفحات الـPDF
/// نفسه، فلا يوجد قالب ثانٍ يمكن أن يختلف عنه).
library;

import 'dart:typed_data';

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
      out.add(await page.toPng());
    }
    if (out.isEmpty) throw StateError('لا صفحات');
    return out;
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
