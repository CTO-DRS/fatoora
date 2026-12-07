import 'pdf_signature.dart';
import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../intelligence/smart_report_engine.dart';
import '../services/pdf_service.dart' show PdfService, PdfTemplateOptions;
import '../services/settings_provider.dart';

/// خدمة تصدير التقرير الذكي الشامل بصيغة PDF — دفعة v0.3.14.
///
/// تغلق القيد المعلن في قيود v0.3.13 («التقرير نص لا PDF بعد»): نفس
/// أقسام [SmartReportEngine] بترتيبها الثابت وخطورة كل قسم وأسطره
/// **كما هي** — لا إعادة أي حساب ولا حكم جديد هنا، وإنما إخراج
/// محرك مختبر إلى ملف عربي منسق RTL بخط Amiri نفسه المستخدم في
/// المستندات والتقارير الأخرى، وبلوطة «الأخضر المالي» نفسها.
/// الأقسام تُعرض كما في مركز التقارير: بطاقة لكل قسم بلون خطورته،
/// وكل سطر نقطة مستقلة تلتف عند الطول، وآخر قسم فارغ حارسه الصريح
/// من المحرك الأم يبقى كما هو — لا إيجابيات زائفة.
class SmartReportPdfService {
  SmartReportPdfService._();

  static const PdfColor _dark = PdfColor.fromInt(0xFF064E3B);
  static const PdfColor _greyText = PdfColor.fromInt(0xFF64748B);
  static const PdfColor _zebra = PdfColor.fromInt(0xFFF3F7F5);
  static const PdfColor _border = PdfColor.fromInt(0xFFCBD5D1);
  static const PdfColor _accentBg = PdfColor.fromInt(0xFFD1FAE5);

  /// اسم ملف التقرير المقترح.
  static String fileName(DateTime at) =>
      'التقرير الذكي الشامل ${DateFormat('yyyy-MM-dd').format(at)}.pdf';

  /// لون الخطورة في PDF — نفس معاني الواجهة بلوحة التقارير:
  /// حرج أحمر، تحذير برتقالي، معلومة زرقاء، سليم أخضر.
  static PdfColor severityColor(SmartReportSeverity s) {
    switch (s) {
      case SmartReportSeverity.critical:
        return const PdfColor.fromInt(0xFFB91C1C);
      case SmartReportSeverity.warning:
        return const PdfColor.fromInt(0xFFB45309);
      case SmartReportSeverity.info:
        return const PdfColor.fromInt(0xFF1D4ED8);
      case SmartReportSeverity.ok:
        return const PdfColor.fromInt(0xFF047857);
    }
  }

  /// لون خلفية بطاقة القسم — نفس منطق الواجهة (خطورة بشفافية).
  static PdfColor _severitySurface(SmartReportSeverity s) {
    switch (s) {
      case SmartReportSeverity.critical:
        return const PdfColor.fromInt(0xFFFDF2F2);
      case SmartReportSeverity.warning:
        return const PdfColor.fromInt(0xFFFDF8F2);
      case SmartReportSeverity.info:
        return const PdfColor.fromInt(0xFFF2F6FD);
      case SmartReportSeverity.ok:
        return const PdfColor.fromInt(0xFFF2FAF6);
    }
  }

  /// توليد بايتات التقرير الذكي الشامل PDF.
  ///
  /// [org] بيانات المؤسسة التي تظهر في الترويسة، و[options] خيارات
  /// القالب نفسها المتبعة في كل مستندات التطبيق (الهامش والألوان
  /// والخط والشعار).
  static Future<Uint8List> buildReport(
    SmartReport report, {
    OrgInfo org = const OrgInfo(),
    PdfTemplateOptions options = PdfTemplateOptions.defaults,
  }) async {
    final (regular, bold) = await PdfService.loadFonts();
    final pdf = pw.Document();
    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: pw.EdgeInsets.all(
          options.a4MarginMm.clamp(3.0, 24.0).toDouble() * PdfPageFormat.mm,
        ),
        textDirection: pw.TextDirection.rtl,
        header: (ctx) => _pageHeader(ctx, regular, bold, org, options),
        footer: (ctx) => _pageFooter(ctx, regular, report.generatedAt),
        build: (ctx) => [
          _titleBlock(report, regular, bold, options),
          pw.SizedBox(height: 12),
          if (report.noData)
            _noDataBlock(report, regular, bold, options)
          else
            for (final s in report.sections)
              if (!s.isEmpty) ...[
                _sectionCard(s, regular, bold),
                pw.SizedBox(height: 10),
              ],
        ],
      ),
    );
    return pdf.save();
  }

  static pw.Widget _rtl(pw.Widget child) =>
      pw.Directionality(textDirection: pw.TextDirection.rtl, child: child);

  static pw.MemoryImage? _logoImage(PdfTemplateOptions options) {
    final bytes = options.logoBytes;
    if (bytes == null || bytes.isEmpty) return null;
    try {
      return pw.MemoryImage(bytes);
    } catch (_) {
      return null;
    }
  }

  // ---------- الترويسة والتذييل ----------

  static pw.Widget _pageHeader(
    pw.Context ctx,
    pw.Font regular,
    pw.Font bold,
    OrgInfo org,
    PdfTemplateOptions options,
  ) {
    final pw.Widget rightSide;
    if (org.name.trim().isEmpty) {
      rightSide = pw.Text(
        'التقرير الذكي الشامل — تطبيق فاتورة',
        style: pw.TextStyle(font: bold, fontSize: 9, color: _dark),
      );
    } else {
      rightSide = pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            org.name.trim(),
            style: pw.TextStyle(font: bold, fontSize: 10, color: _dark),
          ),
          if (org.phone.trim().isNotEmpty)
            pw.Text(
              'هاتف: ${org.phone.trim()}',
              style: pw.TextStyle(
                font: regular,
                fontSize: 7.5,
                color: _greyText,
              ),
            ),
          if (org.email.trim().isNotEmpty)
            pw.Text(
              'البريد: ${org.email.trim()}',
              style: pw.TextStyle(
                font: regular,
                fontSize: 7.5,
                color: _greyText,
              ),
            ),
        ],
      );
    }
    final logo = _logoImage(options);
    return pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 8),
      padding: const pw.EdgeInsets.only(bottom: 6),
      decoration: pw.BoxDecoration(
        border: pw.Border(
          bottom: pw.BorderSide(color: options.headerColor, width: 1),
        ),
      ),
      child: _rtl(
        pw.Row(
          children: [
            if (logo != null)
              pw.Container(
                width: 30,
                height: 30,
                margin: const pw.EdgeInsetsDirectional.only(end: 8),
                child: pw.Image(logo, fit: pw.BoxFit.contain),
              ),
            pw.Expanded(child: rightSide),
            pw.SizedBox(width: 8),
            pw.Text(
              'صفحة ${ctx.pageNumber} من ${ctx.pagesCount}',
              style: pw.TextStyle(
                font: regular,
                fontSize: 8.5,
                color: _greyText,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static pw.Widget _pageFooter(pw.Context ctx, pw.Font regular, DateTime at) {
    return pw.Container(
      padding: const pw.EdgeInsets.only(top: 6),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: _border, width: 0.6)),
      ),
      child: _rtl(
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pdfFooterSignature(font: regular, fontSize: 8, color: _greyText),
            pw.Text(
              'تاريخ التوليد: ${DateFormat('yyyy/MM/dd - HH:mm').format(at)}',
              style: pw.TextStyle(font: regular, fontSize: 8, color: _greyText),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- العنوان ----------

  static pw.Widget _titleBlock(
    SmartReport report,
    pw.Font regular,
    pw.Font bold,
    PdfTemplateOptions options,
  ) {
    final logo = _logoImage(options);
    final worst = report.worst;
    final worstColor = severityColor(worst);
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.all(14),
      decoration: pw.BoxDecoration(
        color: options.headerColor,
        borderRadius: pw.BorderRadius.circular(10),
      ),
      child: _rtl(
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'التقرير الذكي الشامل',
                    style: pw.TextStyle(
                      font: bold,
                      fontSize: 18,
                      color: PdfColors.white,
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    report.noData
                        ? 'لا بيانات أعمال بعد'
                        : 'أسوأ خطورة: ${worst.label} — '
                              'أقسام حرجة: ${report.criticalCount} — '
                              'تحذيرات: ${report.warningCount}',
                    style: pw.TextStyle(
                      font: regular,
                      fontSize: 10,
                      color: PdfColors.white,
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    'مولد من مخرجات محركات التطبيق المختبرة — '
                    'كل الأرقام محسوبة داخل الجهاز',
                    style: pw.TextStyle(
                      font: regular,
                      fontSize: 9,
                      color: _accentBg,
                    ),
                  ),
                ],
              ),
            ),
            if (!report.noData) ...[
              pw.SizedBox(width: 10),
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: pw.BoxDecoration(
                  color: worstColor,
                  borderRadius: pw.BorderRadius.circular(20),
                ),
                child: pw.Text(
                  worst.label,
                  style: pw.TextStyle(
                    font: bold,
                    fontSize: 10,
                    color: PdfColors.white,
                  ),
                ),
              ),
            ],
            if (logo != null) ...[
              pw.SizedBox(width: 10),
              pw.Container(
                width: 46,
                height: 46,
                padding: const pw.EdgeInsets.all(4),
                decoration: pw.BoxDecoration(
                  color: PdfColors.white,
                  borderRadius: pw.BorderRadius.circular(7),
                ),
                child: pw.Image(logo, fit: pw.BoxFit.contain),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ---------- حارس لا بيانات ----------

  static pw.Widget _noDataBlock(
    SmartReport report,
    pw.Font regular,
    pw.Font bold,
    PdfTemplateOptions options,
  ) {
    // نص الحارس نفسه من المحرك الأم كما يعرضه مركز التقارير —
    // لا صياغة بديلة هنا حتى لا تظهر إيجابية زائفة.
    final line =
        report.sections.isNotEmpty && report.sections.first.lines.isNotEmpty
        ? report.sections.first.lines.first
        : 'لا توجد بيانات';
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.all(14),
      decoration: pw.BoxDecoration(
        color: _zebra,
        border: pw.Border.all(color: _border, width: 0.6),
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: _rtl(
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.Text(
              'التقرير الذكي الشامل',
              style: pw.TextStyle(font: bold, fontSize: 13, color: _dark),
            ),
            pw.SizedBox(height: 6),
            pw.Text(
              line,
              style: pw.TextStyle(
                font: regular,
                fontSize: 11,
                color: _greyText,
              ),
              textAlign: pw.TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  // ---------- بطاقة قسم ----------

  static pw.Widget _sectionCard(
    SmartReportSection s,
    pw.Font regular,
    pw.Font bold,
  ) {
    final color = severityColor(s.severity);
    final surface = _severitySurface(s.severity);
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        color: surface,
        border: pw.Border.all(color: color, width: 0.8),
        borderRadius: pw.BorderRadius.circular(10),
      ),
      child: _rtl(
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.Expanded(
                  child: pw.Text(
                    s.title,
                    style: pw.TextStyle(
                      font: bold,
                      fontSize: 12.5,
                      color: _dark,
                    ),
                  ),
                ),
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: pw.BoxDecoration(
                    color: color,
                    borderRadius: pw.BorderRadius.circular(12),
                  ),
                  child: pw.Text(
                    s.severity.label,
                    style: pw.TextStyle(
                      font: bold,
                      fontSize: 9,
                      color: PdfColors.white,
                    ),
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 6),
            for (final line in s.lines)
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 4),
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      '• ',
                      style: pw.TextStyle(
                        font: regular,
                        fontSize: 10.5,
                        color: color,
                      ),
                    ),
                    pw.Expanded(
                      child: pw.Paragraph(
                        text: line,
                        style: pw.TextStyle(
                          font: regular,
                          fontSize: 10.5,
                          lineSpacing: 2,
                          color: PdfColors.black,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
