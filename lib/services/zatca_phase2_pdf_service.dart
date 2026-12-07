/// تصدير تقرير ZATCA مرحلة 2 كـ PDF (البند 14 — توسيع شاشة ZATCA).
///
/// يبني ملف PDF عربي RTL من [ZatcaPhase2Report] بهوية المتجر وخط Amiri،
/// يكمّل تصدير XML/CSV الموجود في الشاشة بخيار PDF قابل للطباعة.
///
/// نقي بلا Flutter للعرض — يعيد `Uint8List` جاهزاً للمشاركة.
library;

import 'pdf_signature.dart';
import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../services/pdf_service.dart' show PdfService, PdfTemplateOptions;
import '../services/settings_provider.dart';
import '../utils/formatters.dart';
import '../zatca/zatca_phase2_report.dart';

/// خدمة تصدير تقرير ZATCA مرحلة 2 كـ PDF.
class ZatcaPhase2PdfService {
  ZatcaPhase2PdfService._();

  static const PdfColor _mint = PdfColor.fromInt(0xFF12B886);
  static const PdfColor _teal = PdfColor.fromInt(0xFF0F766E);
  static const PdfColor _dark = PdfColor.fromInt(0xFF0F2A24);
  static const PdfColor _greyText = PdfColor.fromInt(0xFF64748B);
  static const PdfColor _border = PdfColor.fromInt(0xFFCBD5D1);
  static const PdfColor _surface = PdfColor.fromInt(0xFFF3F7F5);
  static const PdfColor _mintSoft = PdfColor.fromInt(0xFFD1FAE5);

  /// اسم ملف التقرير.
  static String fileName(DateTime at) =>
      'تقرير ZATCA مرحلة 2 ${DateFormat('yyyy-MM-dd').format(at)}.pdf';

  /// بناء PDF لتقرير ZATCA.
  static Future<Uint8List> buildReport(
    ZatcaPhase2Report report, {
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
        footer: (ctx) => _pageFooter(ctx, regular),
        build: (ctx) => [
          _titleBlock(regular, bold),
          pw.SizedBox(height: 10),
          _sellerBlock(report, regular, bold),
          pw.SizedBox(height: 10),
          _summaryBlock(report, regular, bold),
          pw.SizedBox(height: 14),
          _sectionTitle('تفاصيل الفواتير', bold),
          pw.SizedBox(height: 6),
          if (report.rows.isEmpty)
            _noDataBlock(regular, bold)
          else
            _invoicesTable(report, regular, bold),
        ],
      ),
    );
    return pdf.save();
  }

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
        'تقرير ZATCA — تطبيق فاتورة',
        style: pw.TextStyle(font: bold, fontSize: 9, color: _teal),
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
        ],
      );
    }
    final logo = _logoImage(options);
    return pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 8),
      padding: const pw.EdgeInsets.only(bottom: 6),
      decoration: pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _teal, width: 1)),
      ),
      child: _rtl(
        pw.Row(
          children: [
            if (logo != null)
              pw.Container(
                width: 28,
                height: 28,
                margin: const pw.EdgeInsetsDirectional.only(end: 8),
                child: pw.Image(logo, fit: pw.BoxFit.contain),
              ),
            pw.Expanded(child: rightSide),
            pw.SizedBox(width: 8),
            pw.Text(
              'صفحة ${ctx.pageNumber} من ${ctx.pagesCount}',
              style: pw.TextStyle(
                font: regular,
                fontSize: 7.5,
                color: _greyText,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static pw.Widget _pageFooter(pw.Context ctx, pw.Font regular) {
    return pw.Container(
      margin: const pw.EdgeInsets.only(top: 8),
      padding: const pw.EdgeInsets.only(top: 4),
      decoration: pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: _border, width: 0.5)),
      ),
      child: _rtl(
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pdfFooterSignature(font: regular, fontSize: 7.5, color: _greyText),
            pw.Text(
              DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now()),
              style: pw.TextStyle(
                font: regular,
                fontSize: 7.5,
                color: _greyText,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static pw.Widget _titleBlock(pw.Font regular, pw.Font bold) {
    return _rtl(
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            'تقرير ZATCA مرحلة 2',
            style: pw.TextStyle(font: bold, fontSize: 18, color: _dark),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            'تقرير الفواتير المختومة بحالاتها والإجماليات الضريبية',
            style: pw.TextStyle(font: regular, fontSize: 9, color: _greyText),
          ),
        ],
      ),
    );
  }

  static pw.Widget _sellerBlock(
    ZatcaPhase2Report report,
    pw.Font regular,
    pw.Font bold,
  ) {
    return _rtl(
      pw.Container(
        padding: const pw.EdgeInsets.all(10),
        decoration: pw.BoxDecoration(
          color: _mintSoft,
          borderRadius: pw.BorderRadius.circular(8),
          border: pw.Border.all(color: _mint, width: 0.6),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              'البائع: ${report.sellerName}',
              style: pw.TextStyle(font: bold, fontSize: 12, color: _dark),
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              'الرقم الضريبي: ${report.sellerVat.isEmpty ? "غير محدد" : report.sellerVat}',
              style: pw.TextStyle(font: regular, fontSize: 9, color: _greyText),
            ),
            pw.Text(
              'الفترة: ${report.fromDate} — ${report.toDate}',
              style: pw.TextStyle(font: regular, fontSize: 9, color: _greyText),
            ),
          ],
        ),
      ),
    );
  }

  static pw.Widget _summaryBlock(
    ZatcaPhase2Report report,
    pw.Font regular,
    pw.Font bold,
  ) {
    return _rtl(
      pw.Row(
        children: [
          _summaryBox('الفواتير', '${report.rows.length}', regular, bold),
          pw.SizedBox(width: 6),
          _summaryBox('مُبلّغ', '${report.reportedCount}', regular, bold),
          pw.SizedBox(width: 6),
          _summaryBox('مُخلّص', '${report.clearedCount}', regular, bold),
          pw.SizedBox(width: 6),
          _summaryBox('ملغى', '${report.cancelledCount}', regular, bold),
          pw.SizedBox(width: 6),
          _summaryBox(
            'إجمالي الضريبة',
            fmtMoney(report.totalVatCollected),
            regular,
            bold,
            emphasized: true,
          ),
        ],
      ),
    );
  }

  static pw.Widget _summaryBox(
    String label,
    String value,
    pw.Font regular,
    pw.Font bold, {
    bool emphasized = false,
  }) {
    return pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.all(6),
        decoration: pw.BoxDecoration(
          color: emphasized ? _mintSoft : _surface,
          borderRadius: pw.BorderRadius.circular(6),
          border: emphasized
              ? pw.Border.all(color: _mint, width: 0.6)
              : pw.Border.all(color: _border, width: 0.4),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              label,
              style: pw.TextStyle(font: regular, fontSize: 7, color: _greyText),
            ),
            pw.SizedBox(height: 2),
            pw.Text(
              value,
              style: pw.TextStyle(font: bold, fontSize: 9, color: _dark),
            ),
          ],
        ),
      ),
    );
  }

  static pw.Widget _sectionTitle(String title, pw.Font bold) {
    return _rtl(
      pw.Text(
        title,
        style: pw.TextStyle(font: bold, fontSize: 13, color: _teal),
      ),
    );
  }

  static pw.Widget _noDataBlock(pw.Font regular, pw.Font bold) {
    return _rtl(
      pw.Container(
        padding: const pw.EdgeInsets.all(16),
        decoration: pw.BoxDecoration(
          color: _surface,
          borderRadius: pw.BorderRadius.circular(8),
        ),
        child: pw.Text(
          'لا توجد فواتير مختومة في هذه الفترة.',
          style: pw.TextStyle(font: regular, fontSize: 10, color: _greyText),
          textAlign: pw.TextAlign.center,
        ),
      ),
    );
  }

  static pw.Widget _invoicesTable(
    ZatcaPhase2Report report,
    pw.Font regular,
    pw.Font bold,
  ) {
    final rows = <pw.TableRow>[
      _tableRow(
        [
          'الرقم',
          'المستند',
          'العميل',
          'التاريخ',
          'الإجمالي',
          'الضريبة',
          'الحالة',
        ],
        regular,
        _greyText,
        isHeader: true,
      ),
    ];
    for (var i = 0; i < report.rows.length; i++) {
      final row = report.rows[i];
      final dateStr = row.dateIso.length >= 10
          ? row.dateIso.substring(0, 10)
          : row.dateIso;
      rows.add(
        _tableRow(
          [
            '${i + 1}',
            row.docNumber,
            row.clientName,
            dateStr,
            fmtMoney(row.totalWithVat),
            fmtMoney(row.vatAmount),
            row.status.label,
          ],
          regular,
          _dark,
        ),
      );
    }
    return pw.Table(
      border: pw.TableBorder.all(color: _border, width: 0.4),
      defaultColumnWidth: const pw.IntrinsicColumnWidth(),
      children: rows,
    );
  }

  static pw.TableRow _tableRow(
    List<String> cells,
    pw.Font font,
    PdfColor color, {
    bool isHeader = false,
  }) {
    return pw.TableRow(
      children: [
        for (final c in cells)
          pw.Padding(
            padding: const pw.EdgeInsets.all(4),
            child: pw.Text(
              c,
              style: pw.TextStyle(
                font: font,
                fontSize: isHeader ? 7 : 7.5,
                color: color,
                fontWeight: isHeader
                    ? pw.FontWeight.bold
                    : pw.FontWeight.normal,
              ),
              textDirection: pw.TextDirection.rtl,
              textAlign: pw.TextAlign.center,
            ),
          ),
      ],
    );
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
}
