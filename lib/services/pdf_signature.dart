/// توقيع العلامة الثابت لكل ملف PDF يخرج من التطبيق (انظر lib/branding.dart).
library;

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../branding.dart';

/// سطرا توقيع الوثائق، يسار-لليمين دائماً مهما كان اتجاه الصفحة.
pw.Widget pdfSignature({
  required pw.Font font,
  required double fontSize,
  required PdfColor color,
}) {
  return pw.Directionality(
    textDirection: pw.TextDirection.ltr,
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      mainAxisSize: pw.MainAxisSize.min,
      children: [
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
