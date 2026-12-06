/// توقيع العلامة الثابت وختمها لكل ملف PDF يخرج من التطبيق (lib/branding.dart).
library;

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../branding.dart';

/// صورة الختم تُحمَّل مرة واحدة (PdfService.loadFonts تناديها).
class PdfSeal {
  PdfSeal._();
  static pw.MemoryImage? image;

  static Future<void> ensureLoaded() async {
    if (image != null) return;
    try {
      final data = await rootBundle.load('assets/branding/seal.png');
      image = pw.MemoryImage(data.buffer.asUint8List());
    } catch (_) {
      // بلا ختم يبقى التوقيع النصي.
    }
  }
}

/// الختم فوق سطري التوقيع (يسار-لليمين دائماً مهما كان اتجاه الصفحة).
pw.Widget pdfSignature({
  required pw.Font font,
  required double fontSize,
  required PdfColor color,
}) {
  final seal = PdfSeal.image;
  return pw.Directionality(
    textDirection: pw.TextDirection.ltr,
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      mainAxisSize: pw.MainAxisSize.min,
      children: [
        if (seal != null)
          pw.Image(seal, width: fontSize * 4.2, height: fontSize * 4.2),
        for (final line in const [
          kInvoiceSignatureLine1,
          kInvoiceSignatureLine2,
        ])
          pw.Text(
            line,
            textDirection: pw.TextDirection.ltr,
            style: pw.TextStyle(font: font, fontSize: fontSize, color: color),
          ),
      ],
    ),
  );
}
