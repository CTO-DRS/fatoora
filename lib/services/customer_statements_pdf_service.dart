/// تصدير كشوف حساب العملاء PDF بهوية المتجر (البند 14 — تحسينات عالمية).
///
/// يبني ملف PDF يجمع كشوف حساب عدة عملاء دفعة واحدة، بهوية المتجر
/// (الشعار + الاسم + الهاتف) وخط Amiri عربي RTL. هذا يكمّل
/// [ReportsPdfService.buildStatement] الموجودة لكشف عميل واحد — هنا
/// المستخدم يختار عدة عملاء (أو الكل) ويصدّر كشوفهم في ملف واحد
/// متعدد الصفحات، كل عميل في صفحته أو قسمه.
///
/// نقي بلا Flutter — يعيد `Uint8List` جاهزاً للمشاركة.
library;

import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../intelligence/aging_engine.dart';
import '../models/invoice.dart';
import '../models/payment.dart' show PaymentMethodX;
import 'pdf_service.dart' show PdfService, PdfTemplateOptions;
import 'settings_provider.dart';
import '../utils/formatters.dart';

/// خدمة تصدير كشوف حساب العملاء PDF.
class CustomerStatementsPdfService {
  CustomerStatementsPdfService._();

  // ألوان الهوية — النعناعي والتيل بلا ذهبي.
  static const PdfColor _mint = PdfColor.fromInt(0xFF12B886);
  static const PdfColor _teal = PdfColor.fromInt(0xFF0F766E);
  static const PdfColor _dark = PdfColor.fromInt(0xFF0F2A24);
  static const PdfColor _greyText = PdfColor.fromInt(0xFF64748B);
  static const PdfColor _border = PdfColor.fromInt(0xFFCBD5D1);
  static const PdfColor _surface = PdfColor.fromInt(0xFFF3F7F5);
  static const PdfColor _mintSoft = PdfColor.fromInt(0xFFD1FAE5);
  static const PdfColor _debitBg = PdfColor.fromInt(0xFFFEF2F2);
  static const PdfColor _debitText = PdfColor.fromInt(0xFFB91C1C);
  static const PdfColor _creditBg = PdfColor.fromInt(0xFFEFF6FF);
  static const PdfColor _creditText = PdfColor.fromInt(0xFF1D4ED8);

  /// اسم ملف الكشوف المقترح.
  static String fileName(int customersCount, DateTime at) {
    final date = DateFormat('yyyy-MM-dd').format(at);
    return 'كشوف حساب $customersCount عميل $date.pdf';
  }

  /// بناء PDF لكشوف حساب عدة عملاء.
  ///
  /// [statements] قائمة كشوف حساب جاهزة (من `StatementBuilder.build`).
  /// [org] بيانات المؤسسة. [options] خيارات القالب (الهامش والشعار).
  /// كل كشف يبدأ في صفحة جديدة تلقائياً عبر `MultiPage`.
  static Future<Uint8List> buildReport(
    List<CustomerStatement> statements, {
    OrgInfo org = const OrgInfo(),
    PdfTemplateOptions options = PdfTemplateOptions.defaults,
  }) async {
    final (regular, bold) = await PdfService.loadFonts();
    final pdf = pw.Document();

    if (statements.isEmpty) {
      pdf.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: pw.EdgeInsets.all(
            options.a4MarginMm.clamp(3.0, 24.0).toDouble() * PdfPageFormat.mm,
          ),
          textDirection: pw.TextDirection.rtl,
          header: (ctx) => _pageHeader(ctx, regular, bold, org, options),
          build: (ctx) => [
            _titleBlock(0, regular, bold),
            pw.SizedBox(height: 12),
            _noDataBlock(regular, bold),
          ],
        ),
      );
      return pdf.save();
    }

    // لكل عميل: صفحة جديدة (newPage) مع كشفه الكامل.
    final pages = <pw.Widget>[];
    for (var i = 0; i < statements.length; i++) {
      if (i > 0) {
        // فاصل صفحة بين العملاء.
        pages.add(pw.NewPage());
      }
      pages.add(_titleBlock(i + 1, regular, bold));
      pages.add(pw.SizedBox(height: 8));
      pages.add(_customerHeader(statements[i], regular, bold));
      pages.add(pw.SizedBox(height: 10));
      pages.add(_statementTable(statements[i], regular, bold));
      pages.add(pw.SizedBox(height: 10));
      pages.add(_statementSummary(statements[i], regular, bold));
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: pw.EdgeInsets.all(
          options.a4MarginMm.clamp(3.0, 24.0).toDouble() * PdfPageFormat.mm,
        ),
        textDirection: pw.TextDirection.rtl,
        header: (ctx) => _pageHeader(ctx, regular, bold, org, options),
        footer: (ctx) => _pageFooter(ctx, regular),
        build: (ctx) => pages,
      ),
    );
    return pdf.save();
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
        'كشوف حساب العملاء — تطبيق فاتورة',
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
        border: pw.Border(
          bottom: pw.BorderSide(color: _teal, width: 1),
        ),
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
        border: pw.Border(
          top: pw.BorderSide(color: _border, width: 0.5),
        ),
      ),
      child: _rtl(
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'أُنشئ بواسطة تطبيق فاتورة',
              style: pw.TextStyle(
                font: regular,
                fontSize: 7.5,
                color: _greyText,
              ),
            ),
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

  // ---------- الأقسام ----------

  static pw.Widget _titleBlock(
    int index,
    pw.Font regular,
    pw.Font bold,
  ) {
    return _rtl(
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            index == 0 ? 'كشوف حساب العملاء' : 'كشف حساب عميل',
            style: pw.TextStyle(
              font: bold,
              fontSize: 18,
              color: _dark,
            ),
          ),
          if (index > 0) ...[
            pw.SizedBox(height: 2),
            pw.Text(
              'كشف رقم $index',
              style: pw.TextStyle(
                font: regular,
                fontSize: 9,
                color: _greyText,
              ),
            ),
          ],
        ],
      ),
    );
  }

  static pw.Widget _customerHeader(
    CustomerStatement s,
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
        child: pw.Row(
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'العميل: ${s.customerName}',
                    style: pw.TextStyle(
                      font: bold,
                      fontSize: 13,
                      color: _dark,
                    ),
                  ),
                  pw.SizedBox(height: 3),
                  pw.Text(
                    s.currency.isEmpty
                        ? 'العملة: غير محددة'
                        : 'العملة: ${s.currency}',
                    style: pw.TextStyle(
                      font: regular,
                      fontSize: 9,
                      color: _greyText,
                    ),
                  ),
                ],
              ),
            ),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(
                  'الرصيد الختامي',
                  style: pw.TextStyle(
                    font: regular,
                    fontSize: 8,
                    color: _greyText,
                  ),
                ),
                pw.SizedBox(height: 2),
                pw.Text(
                  '${fmtMoney(s.closingBalance)} ${s.currency}',
                  style: pw.TextStyle(
                    font: bold,
                    fontSize: 14,
                    color: s.closingBalance > 0
                        ? _debitText
                        : _teal,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static pw.Widget _statementTable(
    CustomerStatement s,
    pw.Font regular,
    pw.Font bold,
  ) {
    if (s.isEmpty) {
      return _rtl(
        pw.Container(
          padding: const pw.EdgeInsets.all(12),
          decoration: pw.BoxDecoration(
            color: _surface,
            borderRadius: pw.BorderRadius.circular(6),
          ),
          child: pw.Text(
            'لا توجد حركات لهذا العميل.',
            style: pw.TextStyle(
              font: regular,
              fontSize: 9,
              color: _greyText,
            ),
          ),
        ),
      );
    }

    final rows = <pw.TableRow>[
      _tableRow(
        ['التاريخ', 'البيان', 'مدين', 'دائن', 'الرصيد'],
        regular,
        _greyText,
        isHeader: true,
      ),
    ];

    for (final line in s.lines) {
      final dateStr = DateFormat('yyyy/MM/dd').format(line.doc.date);
      final description = line.isDebit
          ? '${line.doc.docType.label} ${line.doc.docNumber}'
          : 'دفعة — ${line.payment?.method.label ?? ''}';
      rows.add(_tableRow(
        [
          dateStr,
          description,
          line.isDebit ? fmtMoney(line.amount) : '',
          !line.isDebit ? fmtMoney(line.amount) : '',
          fmtMoney(line.balanceAfter),
        ],
        regular,
        _dark,
        isDebit: line.isDebit,
        isCredit: !line.isDebit,
      ));
    }

    return pw.Table(
      border: pw.TableBorder.all(color: _border, width: 0.4),
      defaultColumnWidth: const pw.IntrinsicColumnWidth(),
      children: rows,
    );
  }

  static pw.Widget _statementSummary(
    CustomerStatement s,
    pw.Font regular,
    pw.Font bold,
  ) {
    final suffix = s.currency.isEmpty ? '' : ' ${s.currency}';
    return _rtl(
      pw.Row(
        children: [
          _summaryBox(
            'إجمالي مدين',
            '${fmtMoney(s.totalBilled)}$suffix',
            regular,
            bold,
            color: _debitText,
          ),
          pw.SizedBox(width: 6),
          _summaryBox(
            'إجمالي دائن',
            '${fmtMoney(s.totalPaid)}$suffix',
            regular,
            bold,
            color: _creditText,
          ),
          pw.SizedBox(width: 6),
          _summaryBox(
            'الرصيد',
            '${fmtMoney(s.closingBalance)}$suffix',
            regular,
            bold,
            color: _teal,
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
    PdfColor color = _dark,
    bool emphasized = false,
  }) {
    return pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.all(8),
        decoration: pw.BoxDecoration(
          color: emphasized ? _mintSoft : _surface,
          borderRadius: pw.BorderRadius.circular(6),
          border: emphasized
              ? pw.Border.all(color: _mint, width: 0.8)
              : pw.Border.all(color: _border, width: 0.4),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              label,
              style: pw.TextStyle(
                font: regular,
                fontSize: 7.5,
                color: _greyText,
              ),
            ),
            pw.SizedBox(height: 2),
            pw.Text(
              value,
              style: pw.TextStyle(
                font: bold,
                fontSize: 11,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static pw.Widget _noDataBlock(pw.Font regular, pw.Font bold) {
    return _rtl(
      pw.Container(
        padding: const pw.EdgeInsets.all(20),
        decoration: pw.BoxDecoration(
          color: _surface,
          borderRadius: pw.BorderRadius.circular(8),
          border: pw.Border.all(color: _border),
        ),
        child: pw.Column(
          children: [
            pw.Text(
              'لا توجد كشوف حساب للتصدير',
              style: pw.TextStyle(
                font: bold,
                fontSize: 12,
                color: _dark,
              ),
            ),
            pw.SizedBox(height: 6),
            pw.Text(
              'اختر عميلاً واحداً أو أكثر من قائمة العملاء.',
              style: pw.TextStyle(
                font: regular,
                fontSize: 9,
                color: _greyText,
              ),
              textAlign: pw.TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  // ---------- أدوات مساعدة ----------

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

  static pw.TableRow _tableRow(
    List<String> cells,
    pw.Font font,
    PdfColor color, {
    bool isHeader = false,
    bool isDebit = false,
    bool isCredit = false,
  }) {
    return pw.TableRow(
      children: [
        for (var i = 0; i < cells.length; i++)
          pw.Container(
            color: isHeader
                ? _surface
                : (isDebit
                    ? _debitBg
                    : (isCredit ? _creditBg : null)),
            padding: const pw.EdgeInsets.all(5),
            child: pw.Text(
              cells[i],
              style: pw.TextStyle(
                font: font,
                fontSize: isHeader ? 7.5 : 8,
                color: isHeader
                    ? _greyText
                    : (isDebit && i == 2
                        ? _debitText
                        : (isCredit && i == 3 ? _creditText : color)),
                fontWeight:
                    isHeader ? pw.FontWeight.bold : pw.FontWeight.normal,
              ),
              textDirection: pw.TextDirection.rtl,
              textAlign: pw.TextAlign.center,
            ),
          ),
      ],
    );
  }
}
