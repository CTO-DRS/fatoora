/// خدمة تصدير تحليل ذروة المبيعات بصيغة PDF (البند 14).
///
/// تُحوّل تقرير [SalesPeakReport] إلى ملف A4 عربي RTL بخط Amiri وهوية
/// «النعناعي/التيل» نفسها المستخدمة في الشاشة. ترويسة ببيانات المؤسسة،
/// بطاقة ملخص، رسمان بيانيان عموديان (ساعات اليوم وأيام الأسبوع)،
/// وقائمة النصائح الذكية المرقّمة.
///
/// نقي دون Flutter — يعيد `Uint8List` جاهزاً للحفظ أو المشاركة عبر
/// `Printing.sharePdf` أو `FileService.saveBytes`. لا إعادة أي حساب
/// ولا حكم جديد هنا — إخراج محرك مختبر إلى PDF منسق فقط.
library;

import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../intelligence/sales_peak_engine.dart';
import 'pdf_service.dart' show PdfService, PdfTemplateOptions;
import 'settings_provider.dart';

/// خدمة تصدير تحليل ذروة المبيعات PDF.
class SalesPeakPdfService {
  SalesPeakPdfService._();

  // ألوان الهوية — النعناعي والتيل بلا ذهبي.
  static const PdfColor _mint = PdfColor.fromInt(0xFF12B886);
  static const PdfColor _teal = PdfColor.fromInt(0xFF0F766E);
  static const PdfColor _dark = PdfColor.fromInt(0xFF0F2A24);
  static const PdfColor _greyText = PdfColor.fromInt(0xFF64748B);
  static const PdfColor _border = PdfColor.fromInt(0xFFCBD5D1);
  static const PdfColor _surface = PdfColor.fromInt(0xFFF3F7F5);
  static const PdfColor _mintSoft = PdfColor.fromInt(0xFFD1FAE5); // نعناعي بشفافية ~0.12
  static const PdfColor _amberBg = PdfColor.fromInt(0xFFFEF3C7);
  static const PdfColor _amberText = PdfColor.fromInt(0xFFB45309);

  /// اسم ملف التقرير المقترح.
  static String fileName(DateTime at) =>
      'تحليل ذروة المبيعات ${DateFormat('yyyy-MM-dd').format(at)}.pdf';

  /// توليد بايتات PDF لتقرير الذروة.
  ///
  /// [report] ناتج [SalesPeakEngine.analyze]. [org] بيانات المؤسسة
  /// في الترويسة. [options] خيارات القالب نفسها المتبعة في كل مستندات
  /// التطبيق (الهامش والألوان والخط والشعار).
  static Future<Uint8List> buildReport(
    SalesPeakReport report, {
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
          _titleBlock(regular, bold, options),
          pw.SizedBox(height: 12),
          if (report.isEmpty)
            _noDataBlock(regular, bold)
          else ...[
            _summaryCard(report, regular, bold),
            pw.SizedBox(height: 12),
              _sectionTitle('المبيعات بالساعة', bold),
              pw.SizedBox(height: 6),
              _hourlyChart(report, regular, bold),
              pw.SizedBox(height: 14),
              _sectionTitle('المبيعات باليوم', bold),
              pw.SizedBox(height: 6),
              _dailyChart(report, regular, bold),
              pw.SizedBox(height: 14),
              _sectionTitle('نصائح ذكية', bold),
              pw.SizedBox(height: 6),
              _insightsCard(report, regular, bold),
          ],
        ],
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
        'تحليل ذروة المبيعات — تطبيق فاتورة',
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
    pw.Font regular,
    pw.Font bold,
    PdfTemplateOptions options,
  ) {
    return _rtl(
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            'تحليل ذروة المبيعات',
            style: pw.TextStyle(
              font: bold,
              fontSize: 18,
              color: _dark,
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            'توزيع المبيعات عبر ساعات اليوم وأيام الأسبوع — '
            'لجدولة الموظفين والعروض وتوزيع الإجازات.',
            style: pw.TextStyle(
              font: regular,
              fontSize: 9,
              color: _greyText,
            ),
          ),
        ],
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
              'لا توجد فواتير كافية للتحليل بعد',
              style: pw.TextStyle(
                font: bold,
                fontSize: 12,
                color: _dark,
              ),
            ),
            pw.SizedBox(height: 6),
            pw.Text(
              'بعد إضافة بضعة فواتير سيظهر هنا تحليل ساعات وأيام الذروة.',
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

  static pw.Widget _summaryCard(
    SalesPeakReport report,
    pw.Font regular,
    pw.Font bold,
  ) {
    return _rtl(
      pw.Container(
        padding: const pw.EdgeInsets.all(12),
        decoration: pw.BoxDecoration(
          color: _surface,
          borderRadius: pw.BorderRadius.circular(10),
          border: pw.Border.all(color: _border),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              'ملخص المبيعات',
              style: pw.TextStyle(
                font: bold,
                fontSize: 12,
                color: _dark,
              ),
            ),
            pw.SizedBox(height: 8),
            pw.Row(
              children: [
                _summaryTile(
                  'الفواتير',
                  '${report.totalCount}',
                  regular,
                  bold,
                ),
                _summaryTile(
                  'الإجمالي',
                  _fmtMoney(report.totalSales),
                  regular,
                  bold,
                  subtitle: report.currency,
                ),
                _summaryTile(
                  'المحصّل',
                  _fmtMoney(report.totalCollected),
                  regular,
                  bold,
                  subtitle: report.currency,
                ),
              ],
            ),
            if (report.mixedCurrencies) ...[
              pw.SizedBox(height: 8),
              pw.Container(
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(
                  color: _amberBg,
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Row(
                  children: [
                    pw.Text(
                      'تنبيه: ',
                      style: pw.TextStyle(
                        font: bold,
                        fontSize: 9,
                        color: _amberText,
                      ),
                    ),
                    pw.Expanded(
                      child: pw.Text(
                        'توجد عملات متعددة — التحليل للعملة الأكثر '
                        'استخداماً (${report.currency}) فقط.',
                        style: pw.TextStyle(
                          font: regular,
                          fontSize: 8,
                          color: _amberText,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (report.dateRangeStart.isNotEmpty) ...[
              pw.SizedBox(height: 6),
              pw.Text(
                'الفترة: ${_shortDate(report.dateRangeStart)} — '
                '${_shortDate(report.dateRangeEnd)}',
                style: pw.TextStyle(
                  font: regular,
                  fontSize: 8.5,
                  color: _greyText,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static pw.Widget _summaryTile(
    String label,
    String value,
    pw.Font regular,
    pw.Font bold, {
    String? subtitle,
  }) {
    return pw.Expanded(
      child: pw.Container(
        margin: const pw.EdgeInsetsDirectional.only(end: 6),
        padding: const pw.EdgeInsets.all(8),
        decoration: pw.BoxDecoration(
          color: _mintSoft,
          borderRadius: pw.BorderRadius.circular(6),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              label,
              style: pw.TextStyle(
                font: regular,
                fontSize: 8,
                color: _greyText,
              ),
            ),
            pw.SizedBox(height: 2),
            pw.Text(
              value,
              style: pw.TextStyle(
                font: bold,
                fontSize: 12,
                color: _dark,
              ),
            ),
            if (subtitle != null && subtitle.isNotEmpty) ...[
              pw.SizedBox(height: 1),
              pw.Text(
                subtitle,
                style: pw.TextStyle(
                  font: regular,
                  fontSize: 7,
                  color: _greyText,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static pw.Widget _sectionTitle(String title, pw.Font bold) {
    return _rtl(
      pw.Text(
        title,
        style: pw.TextStyle(
          font: bold,
          fontSize: 13,
          color: _teal,
        ),
      ),
    );
  }

  /// رسم أعمدة ساعات اليوم — 24 عمود أفقي بسيط (PDF لا يدعم Tooltip،
  /// فالقيمة تُكتب أسفل كل عمود للساعات النشطة فقط).
  static pw.Widget _hourlyChart(
    SalesPeakReport report,
    pw.Font regular,
    pw.Font bold,
  ) {
    final maxTotal = report.hourly.fold<double>(
      0,
      (m, b) => b.total > m ? b.total : m,
    );
    final peakHour = report.peakHour;
    final quietHour = report.quietHour;

    return _rtl(
      pw.Container(
        padding: const pw.EdgeInsets.all(10),
        decoration: pw.BoxDecoration(
          color: _surface,
          borderRadius: pw.BorderRadius.circular(8),
          border: pw.Border.all(color: _border),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            if (peakHour != null) ...[
              _peakRow(
                'ساعة الذروة',
                _hourLabel(peakHour.hour),
                '${peakHour.count} فاتورة، ${_fmtMoney(peakHour.total)} ${report.currency}',
                bold,
                regular,
                _mint,
              ),
              pw.SizedBox(height: 4),
            ],
            if (quietHour != null && peakHour != quietHour) ...[
              _peakRow(
                'الأهدأ',
                _hourLabel(quietHour.hour),
                '${quietHour.count} فاتورة',
                bold,
                regular,
                _greyText,
                isQuiet: true,
              ),
              pw.SizedBox(height: 10),
            ],
            // جدول ساعات نشطة فقط (count > 0) بدل 24 عمود ضيق.
            _hoursTable(report, maxTotal, regular, bold),
          ],
        ),
      ),
    );
  }

  static pw.Widget _peakRow(
    String label,
    String hour,
    String detail,
    pw.Font bold,
    pw.Font regular,
    PdfColor color, {
    bool isQuiet = false,
  }) {
    return pw.Row(
      children: [
        pw.Text(
          isQuiet ? 'هدوء: ' : 'ذروة: ',
          style: pw.TextStyle(
            font: bold,
            fontSize: 9,
            color: color,
          ),
        ),
        pw.Expanded(
          child: pw.Text(
            '$label: $hour ($detail)',
            style: pw.TextStyle(
              font: isQuiet ? regular : bold,
              fontSize: 9,
              color: isQuiet ? _greyText : _dark,
            ),
          ),
        ),
      ],
    );
  }

  /// جدول الساعات النشطة — أنظف من 24 عمود ضيق في PDF.
  static pw.Widget _hoursTable(
    SalesPeakReport report,
    double maxTotal,
    pw.Font regular,
    pw.Font bold,
  ) {
    final active = report.hourly.where((b) => b.count > 0).toList();
    if (active.isEmpty) {
      return pw.Text(
        'لا ساعات نشطة.',
        style: pw.TextStyle(font: regular, fontSize: 8, color: _greyText),
      );
    }
    final rows = <pw.TableRow>[];
    // ترويسة.
    rows.add(_tableRow(
      ['الساعة', 'الفواتير', 'الإجمالي', 'المحصّل', 'النسبة'],
      regular,
      _greyText,
      isHeader: true,
    ));
    for (final b in active) {
      final pct = maxTotal > 0 ? (b.total / maxTotal * 100) : 0.0;
      final isPeak = report.peakHour?.hour == b.hour;
      final isQuiet = report.quietHour?.hour == b.hour &&
          report.peakHour != report.quietHour;
      rows.add(_tableRow(
        [
          _hourLabel(b.hour),
          '${b.count}',
          _fmtMoney(b.total),
          _fmtMoney(b.collected),
          '${pct.toStringAsFixed(0)}%',
        ],
        regular,
        isQuiet ? _greyText : (isPeak ? _teal : _dark),
        isBold: isPeak,
      ));
    }
    return pw.Table(
      border: pw.TableBorder.all(color: _border, width: 0.4),
      defaultColumnWidth: const pw.IntrinsicColumnWidth(),
      children: rows,
    );
  }

  /// رسم أعمدة أيام الأسبوع — جدول 7 أيام.
  static pw.Widget _dailyChart(
    SalesPeakReport report,
    pw.Font regular,
    pw.Font bold,
  ) {
    final maxTotal = report.daily.fold<double>(
      0,
      (m, b) => b.total > m ? b.total : m,
    );
    final peakDay = report.peakDay;

    return _rtl(
      pw.Container(
        padding: const pw.EdgeInsets.all(10),
        decoration: pw.BoxDecoration(
          color: _surface,
          borderRadius: pw.BorderRadius.circular(8),
          border: pw.Border.all(color: _border),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            if (peakDay != null) ...[
              _peakRow(
                'يوم الذروة',
                peakDay.label,
                '${peakDay.count} فاتورة، ${_fmtMoney(peakDay.total)} ${report.currency}',
                bold,
                regular,
                _mint,
              ),
              pw.SizedBox(height: 10),
            ],
            _daysTable(report, maxTotal, regular, bold),
          ],
        ),
      ),
    );
  }

  static pw.Widget _daysTable(
    SalesPeakReport report,
    double maxTotal,
    pw.Font regular,
    pw.Font bold,
  ) {
    final active = report.daily.where((b) => b.count > 0).toList();
    if (active.isEmpty) {
      return pw.Text(
        'لا أيام نشطة.',
        style: pw.TextStyle(font: regular, fontSize: 8, color: _greyText),
      );
    }
    final rows = <pw.TableRow>[];
    rows.add(_tableRow(
      ['اليوم', 'الفواتير', 'الإجمالي', 'المحصّل', 'النسبة'],
      regular,
      _greyText,
      isHeader: true,
    ));
    for (final b in active) {
      final pct = maxTotal > 0 ? (b.total / maxTotal * 100) : 0.0;
      final isPeak = report.peakDay?.weekday == b.weekday;
      final isQuiet = report.quietDay?.weekday == b.weekday &&
          report.peakDay != report.quietDay;
      rows.add(_tableRow(
        [
          b.label,
          '${b.count}',
          _fmtMoney(b.total),
          _fmtMoney(b.collected),
          '${pct.toStringAsFixed(0)}%',
        ],
        regular,
        isQuiet ? _greyText : (isPeak ? _teal : _dark),
        isBold: isPeak,
      ));
    }
    return pw.Table(
      border: pw.TableBorder.all(color: _border, width: 0.4),
      defaultColumnWidth: const pw.IntrinsicColumnWidth(),
      children: rows,
    );
  }

  static pw.Widget _insightsCard(
    SalesPeakReport report,
    pw.Font regular,
    pw.Font bold,
  ) {
    final children = <pw.Widget>[];
    for (var i = 0; i < report.insights.length; i++) {
      if (i > 0) children.add(pw.SizedBox(height: 6));
      children.add(
        _rtl(
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Container(
                width: 18,
                height: 18,
                margin: const pw.EdgeInsetsDirectional.only(end: 8, top: 1),
                decoration: pw.BoxDecoration(
                  color: _mintSoft,
                  shape: pw.BoxShape.circle,
                ),
                alignment: pw.Alignment.center,
                child: pw.Text(
                  '${i + 1}',
                  style: pw.TextStyle(
                    font: bold,
                    fontSize: 8,
                    color: _teal,
                  ),
                ),
              ),
              pw.Expanded(
                child: pw.Text(
                  report.insights[i],
                  style: pw.TextStyle(
                    font: regular,
                    fontSize: 9,
                    color: _dark,
                    lineSpacing: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return _rtl(
      pw.Container(
        padding: const pw.EdgeInsets.all(12),
        decoration: pw.BoxDecoration(
          color: _surface,
          borderRadius: pw.BorderRadius.circular(8),
          border: pw.Border.all(color: _border),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: children,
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
    bool isBold = false,
  }) {
    return pw.TableRow(
      children: [
        for (final c in cells)
          pw.Padding(
            padding: const pw.EdgeInsets.all(5),
            child: pw.Text(
              c,
              style: pw.TextStyle(
                font: isHeader || isBold
                    ? font
                    : font,
                fontSize: isHeader ? 8 : 8.5,
                color: color,
                fontWeight: isHeader || isBold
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

  static String _hourLabel(int hour) {
    if (hour == 0) return '12 منتصف الليل';
    if (hour < 12) return '$hour صباحاً';
    if (hour == 12) return '12 ظهراً';
    return '${hour - 12} مساءً';
  }

  static String _fmtMoney(double v) {
    if (v == v.truncateToDouble()) return v.truncate().toString();
    return v.toStringAsFixed(2);
  }

  static String _shortDate(String iso) {
    if (iso.length < 10) return iso;
    return iso.substring(0, 10);
  }
}
