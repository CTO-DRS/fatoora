/// تصدير المستند الممسوح كملف PDF: صفحة A4 لكل صورة، وتوقيع العلامة الثابت أسفل كل صفحة.
library;

import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../services/pdf_service.dart' show PdfService;
import '../services/pdf_signature.dart';

class ScanPdf {
  ScanPdf._();

  /// [pages] صور JPEG/PNG بالترتيب. تُحفظ دون إعادة ضغط.
  static Future<Uint8List> build(
    List<Uint8List> pages, {
    String title = '',
  }) async {
    final (regular, bold) = await PdfService.loadFonts();
    final pdf = pw.Document(title: title.isEmpty ? 'مستند ممسوح' : title);
    for (final bytes in pages) {
      final image = pw.MemoryImage(bytes);
      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(24, 24, 24, 16),
          theme: pw.ThemeData.withFont(base: regular, bold: bold),
          build: (ctx) => pw.Column(
            children: [
              pw.Expanded(
                child: pw.Center(
                  child: pw.Image(image, fit: pw.BoxFit.contain),
                ),
              ),
              pw.SizedBox(height: 8),
              pw.Align(
                alignment: pw.Alignment.centerLeft,
                child: pdfSignature(
                  font: regular,
                  fontSize: 7,
                  color: PdfColors.grey700,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Uint8List.fromList(await pdf.save());
  }
}
