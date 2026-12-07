/// توقيع العلامة الثابت وختمها لكل ملف PDF يخرج من التطبيق (lib/branding.dart).
library;

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../branding.dart';
import 'owner_marks_service.dart';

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

/// توقيع/ختم صاحب المنشأة (اختياري) بالقالب المختار. يُحمَّل مع الخطوط.
class PdfOwnerMarks {
  PdfOwnerMarks._();
  static OwnerMarksState state = const OwnerMarksState();
  static pw.MemoryImage? _sig;
  static pw.MemoryImage? _stamp;

  static Future<void> ensureLoaded() async {
    try {
      final s = await OwnerMarksService.load();
      state = s;
      _sig = s.signature == null ? null : pw.MemoryImage(s.signature!);
      _stamp = s.stamp == null ? null : pw.MemoryImage(s.stamp!);
    } catch (_) {
      state = const OwnerMarksState();
      _sig = null;
      _stamp = null;
    }
  }

  /// الكتلة جاهزة للإدراج، أو null عند التعطيل/الفراغ.
  static pw.Widget? build({required pw.Font font, double scale = 1}) {
    if (!state.active) return null;
    final sig = _sig, stamp = _stamp;
    pw.Widget img(pw.MemoryImage m, double h) =>
        pw.Image(m, height: h * scale, fit: pw.BoxFit.contain);
    pw.Widget cap(String t) => pw.Text(
      t,
      style: pw.TextStyle(font: font, fontSize: 7 * scale),
      textDirection: pw.TextDirection.rtl,
    );
    pw.Widget line(double w) => pw.Container(
      width: w * scale,
      height: 0.6,
      color: PdfColors.grey600,
      margin: pw.EdgeInsets.symmetric(vertical: 1.5 * scale),
    );
    final gap = pw.SizedBox(width: 8 * scale);
    final w = switch (state.layout) {
      OwnerMarkLayout.sideBySide => pw.Row(
        mainAxisSize: pw.MainAxisSize.min,
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        children: [
          if (stamp != null) img(stamp, 42),
          if (stamp != null && sig != null) gap,
          if (sig != null) img(sig, 42),
        ],
      ),
      OwnerMarkLayout.overlap =>
        stamp != null && sig != null
            ? pw.SizedBox(
                width: 96 * scale,
                height: 52 * scale,
                child: pw.Stack(
                  alignment: pw.Alignment.center,
                  children: [
                    pw.Opacity(opacity: 0.8, child: img(stamp, 50)),
                    pw.Transform.translate(
                      offset: PdfPoint(10 * scale, -4 * scale),
                      child: img(sig, 30),
                    ),
                  ],
                ),
              )
            : img((stamp ?? sig)!, 46),
      OwnerMarkLayout.stacked => pw.Column(
        mainAxisSize: pw.MainAxisSize.min,
        children: [
          if (sig != null) img(sig, 26),
          if (stamp != null) img(stamp, 34),
        ],
      ),
      OwnerMarkLayout.captioned => pw.Row(
        mainAxisSize: pw.MainAxisSize.min,
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        children: [
          if (stamp != null)
            pw.Column(
              mainAxisSize: pw.MainAxisSize.min,
              children: [img(stamp, 36), line(54), cap('الختم')],
            ),
          if (stamp != null && sig != null) gap,
          if (sig != null)
            pw.Column(
              mainAxisSize: pw.MainAxisSize.min,
              children: [img(sig, 30), line(70), cap('التوقيع')],
            ),
        ],
      ),
      OwnerMarkLayout.bigStamp => pw.Row(
        mainAxisSize: pw.MainAxisSize.min,
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        children: [
          if (stamp != null) img(stamp, 56),
          if (stamp != null && sig != null) pw.SizedBox(width: 4 * scale),
          if (sig != null) img(sig, 22),
        ],
      ),
    };
    return pw.Directionality(textDirection: pw.TextDirection.ltr, child: w);
  }
}

/// توقيع العلامة الثابت + (اختياري) توقيع/ختم صاحب المنشأة بجواره.
/// [withMarks] = false يُسقط الكتلة الاختيارية فقط (كصفحات وسطى متعددة)؛
/// توقيع العلامة الثابت يُطبع دائماً.
pw.Widget pdfFooterSignature({
  required pw.Font font,
  required double fontSize,
  required PdfColor color,
  bool withMarks = true,
}) {
  final fixed = pdfSignature(font: font, fontSize: fontSize, color: color);
  final marks = withMarks ? PdfOwnerMarks.build(font: font) : null;
  if (marks == null) return fixed;
  return pw.Directionality(
    textDirection: pw.TextDirection.ltr,
    child: pw.Row(
      mainAxisSize: pw.MainAxisSize.min,
      crossAxisAlignment: pw.CrossAxisAlignment.end,
      children: [fixed, pw.SizedBox(width: 14), marks],
    ),
  );
}
