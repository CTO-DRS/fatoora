/// تقارير PDF إضافية: التدفق النقدي والميزانية العمومية (البند 14).
///
/// يبني ملف PDF يجمع:
/// - **تقرير التدفق النقدي المتوقع**: توقعات تحصيل 4 أسابيع لكل عملة.
/// - **الميزانية العمومية**: أصول، التزامات، حقوق ملكية، ناتج الفترة.
/// - **قائمة الدخل**: إيرادات، مصروفات، صافي الربح.
///
/// بهوية المتجر (الشعار + الاسم + الهاتف) وخط Amiri عربي RTL.
/// نقي بلا Flutter — يعيد `Uint8List` جاهزاً للمشاركة.
library;

import 'pdf_signature.dart';
import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../accounting/financial_statements.dart';
import '../intelligence/cashflow_engine.dart';
import 'pdf_service.dart' show PdfService, PdfTemplateOptions;
import 'settings_provider.dart';
import '../utils/formatters.dart';

/// خدمة تقارير PDF الإضافية (تدفق نقدي + ميزانية + قائمة دخل).
class ExtraReportsPdfService {
  ExtraReportsPdfService._();

  // ألوان الهوية — النعناعي والتيل بلا ذهبي.
  static const PdfColor _mint = PdfColor.fromInt(0xFF12B886);
  static const PdfColor _teal = PdfColor.fromInt(0xFF0F766E);
  static const PdfColor _dark = PdfColor.fromInt(0xFF0F2A24);
  static const PdfColor _greyText = PdfColor.fromInt(0xFF64748B);
  static const PdfColor _border = PdfColor.fromInt(0xFFCBD5D1);
  static const PdfColor _surface = PdfColor.fromInt(0xFFF3F7F5);
  static const PdfColor _mintSoft = PdfColor.fromInt(0xFFD1FAE5);
  static const PdfColor _redText = PdfColor.fromInt(0xFFB91C1C);
  static const PdfColor _redBg = PdfColor.fromInt(0xFFFEF2F2);
  static const PdfColor _amberText = PdfColor.fromInt(0xFFB45309);
  static const PdfColor _amberBg = PdfColor.fromInt(0xFFFEF3C7);

  /// اسم ملف التدفق النقدي.
  static String cashFlowFileName(DateTime at) =>
      'تقرير التدفق النقدي ${DateFormat('yyyy-MM-dd').format(at)}.pdf';

  /// اسم ملف الميزانية العمومية.
  static String balanceSheetFileName(String currency, DateTime at) =>
      'الميزانية العمومية $currency ${DateFormat('yyyy-MM-dd').format(at)}.pdf';

  /// اسم ملف قائمة الدخل.
  static String incomeStatementFileName(String currency, DateTime at) =>
      'قائمة الدخل $currency ${DateFormat('yyyy-MM-dd').format(at)}.pdf';

  // ---------- التدفق النقدي ----------

  /// بناء PDF لتقرير التدفق النقدي المتوقع.
  static Future<Uint8List> buildCashFlowReport(
    CashFlowForecast forecast, {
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
          _titleBlock(
            'تقرير التدفق النقدي المتوقع',
            'توقعات تحصيل 4 أسابيع قادمة',
            regular,
            bold,
          ),
          pw.SizedBox(height: 12),
          if (forecast.weeks.isEmpty)
            _noDataBlock(regular, bold, 'لا توجد مستحقات لتوقع التحصيل.')
          else ...[
            _cashFlowSummaryCard(forecast, regular, bold),
            pw.SizedBox(height: 14),
            for (var i = 0; i < forecast.weeks.length; i++) ...[
              _weekSection(forecast.weeks[i], regular, bold),
              if (i < forecast.weeks.length - 1) pw.SizedBox(height: 12),
            ],
            pw.SizedBox(height: 14),
            _riskSection(forecast, regular, bold),
          ],
        ],
      ),
    );
    return pdf.save();
  }

  static pw.Widget _cashFlowSummaryCard(
    CashFlowForecast f,
    pw.Font regular,
    pw.Font bold,
  ) {
    return _rtl(
      pw.Container(
        padding: const pw.EdgeInsets.all(12),
        decoration: pw.BoxDecoration(
          color: _mintSoft,
          borderRadius: pw.BorderRadius.circular(10),
          border: pw.Border.all(color: _mint, width: 0.6),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              'ملخص التوقع',
              style: pw.TextStyle(font: bold, fontSize: 12, color: _dark),
            ),
            pw.SizedBox(height: 8),
            pw.Row(
              children: [
                _summaryBox(
                  'المستندات المفتوحة',
                  '${f.openCount}',
                  regular,
                  bold,
                ),
                pw.SizedBox(width: 6),
                _summaryBox(
                  'إجمالي المتوقع',
                  _fmtCurrencies(f.expectedByCurrency),
                  regular,
                  bold,
                  emphasized: true,
                ),
                pw.SizedBox(width: 6),
                _summaryBox(
                  'في خطر',
                  _fmtCurrencies(f.atRiskByCurrency),
                  regular,
                  bold,
                  color: _amberText,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static pw.Widget _weekSection(
    CashFlowWeek week,
    pw.Font regular,
    pw.Font bold,
  ) {
    final rows = <pw.TableRow>[
      _tableRow(
        ['العملة', 'المبلغ المتوقع', 'عدد المستندات'],
        regular,
        _greyText,
        isHeader: true,
      ),
    ];
    week.expectedByCurrency.forEach((currency, amount) {
      final count = week.docsByCurrency[currency] ?? 0;
      rows.add(
        _tableRow(
          [
            currency.isEmpty ? 'غير محددة' : currency,
            fmtMoney(amount),
            '$count',
          ],
          regular,
          _dark,
        ),
      );
    });

    return _rtl(
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            week.label,
            style: pw.TextStyle(font: bold, fontSize: 12, color: _teal),
          ),
          pw.SizedBox(height: 6),
          pw.Table(
            border: pw.TableBorder.all(color: _border, width: 0.4),
            defaultColumnWidth: const pw.IntrinsicColumnWidth(),
            children: rows,
          ),
        ],
      ),
    );
  }

  static pw.Widget _riskSection(
    CashFlowForecast f,
    pw.Font regular,
    pw.Font bold,
  ) {
    if (f.atRiskByCurrency.isEmpty) return pw.SizedBox.shrink();
    return _rtl(
      pw.Container(
        padding: const pw.EdgeInsets.all(10),
        decoration: pw.BoxDecoration(
          color: _amberBg,
          borderRadius: pw.BorderRadius.circular(8),
          border: pw.Border.all(color: _amberText, width: 0.5),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              'تنبيه: مبالغ في خطر',
              style: pw.TextStyle(font: bold, fontSize: 11, color: _amberText),
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              'مستحقات عمرها أكثر من 90 يوماً مع احتمال تحصيل منخفض (30%). '
              'هذه المبالغ قد لا تُحصّل كاملة — تابعها مع العملاء.',
              style: pw.TextStyle(font: regular, fontSize: 9, color: _dark),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- الميزانية العمومية ----------

  /// بناء PDF للميزانية العمومية.
  static Future<Uint8List> buildBalanceSheetReport(
    BalanceSheet bs, {
    OrgInfo org = const OrgInfo(),
    PdfTemplateOptions options = PdfTemplateOptions.defaults,
  }) async {
    final (regular, bold) = await PdfService.loadFonts();
    final suffix = bs.currency.isEmpty ? '' : ' ${bs.currency}';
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
          _titleBlock(
            'الميزانية العمومية',
            'العملة: ${bs.currency.isEmpty ? "غير محددة" : bs.currency}',
            regular,
            bold,
          ),
          pw.SizedBox(height: 12),
          if (bs.isEmpty)
            _noDataBlock(regular, bold, 'لا توجد حركات دفتر لعرض الميزانية.')
          else ...[
            _statementSection('الأصول', bs.assetLines, suffix, regular, bold),
            pw.SizedBox(height: 12),
            _statementSection(
              'الالتزامات',
              bs.liabilityLines,
              suffix,
              regular,
              bold,
            ),
            pw.SizedBox(height: 12),
            _statementSection(
              'حقوق الملكية',
              bs.equityLines,
              suffix,
              regular,
              bold,
            ),
            pw.SizedBox(height: 12),
            _balanceTotals(bs, suffix, regular, bold),
            if (bs.hasUnclassified) ...[
              pw.SizedBox(height: 12),
              _unclassifiedSection(bs.unclassified, suffix, regular, bold),
            ],
          ],
        ],
      ),
    );
    return pdf.save();
  }

  static pw.Widget _balanceTotals(
    BalanceSheet bs,
    String suffix,
    pw.Font regular,
    pw.Font bold,
  ) {
    final isBalanced = bs.isBalanced;
    return _rtl(
      pw.Container(
        padding: const pw.EdgeInsets.all(12),
        decoration: pw.BoxDecoration(
          color: isBalanced ? _mintSoft : _redBg,
          borderRadius: pw.BorderRadius.circular(10),
          border: pw.Border.all(
            color: isBalanced ? _mint : _redText,
            width: 0.6,
          ),
        ),
        child: pw.Column(
          children: [
            pw.Row(
              children: [
                _summaryBox(
                  'إجمالي الأصول',
                  '${fmtMoney(bs.totalAssets)}$suffix',
                  regular,
                  bold,
                ),
                pw.SizedBox(width: 6),
                _summaryBox(
                  'الالتزامات',
                  '${fmtMoney(bs.totalLiabilities)}$suffix',
                  regular,
                  bold,
                ),
                pw.SizedBox(width: 6),
                _summaryBox(
                  'حقوق الملكية',
                  '${fmtMoney(bs.totalEquity)}$suffix',
                  regular,
                  bold,
                ),
              ],
            ),
            pw.SizedBox(height: 8),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'فرق التوازن: ${fmtMoney(bs.balanceDifference)}$suffix',
                  style: pw.TextStyle(
                    font: bold,
                    fontSize: 10,
                    color: isBalanced ? _teal : _redText,
                  ),
                ),
                pw.Text(
                  isBalanced ? 'متوازنة ✓' : 'غير متوازنة',
                  style: pw.TextStyle(
                    font: bold,
                    fontSize: 11,
                    color: isBalanced ? _teal : _redText,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ---------- قائمة الدخل ----------

  /// بناء PDF لقائمة الدخل.
  static Future<Uint8List> buildIncomeStatementReport(
    IncomeStatement is_, {
    OrgInfo org = const OrgInfo(),
    PdfTemplateOptions options = PdfTemplateOptions.defaults,
  }) async {
    final (regular, bold) = await PdfService.loadFonts();
    final suffix = is_.currency.isEmpty ? '' : ' ${is_.currency}';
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
          _titleBlock(
            'قائمة الدخل',
            'العملة: ${is_.currency.isEmpty ? "غير محددة" : is_.currency}',
            regular,
            bold,
          ),
          pw.SizedBox(height: 12),
          if (is_.isEmpty)
            _noDataBlock(regular, bold, 'لا توجد حركات دفتر لعرض قائمة الدخل.')
          else ...[
            _statementSection(
              'الإيرادات',
              is_.revenueLines,
              suffix,
              regular,
              bold,
            ),
            pw.SizedBox(height: 12),
            _statementSection(
              'المصروفات',
              is_.expenseLines,
              suffix,
              regular,
              bold,
            ),
            pw.SizedBox(height: 12),
            _incomeSummary(is_, suffix, regular, bold),
            if (is_.hasUnclassified) ...[
              pw.SizedBox(height: 12),
              _unclassifiedSection(is_.unclassified, suffix, regular, bold),
            ],
          ],
        ],
      ),
    );
    return pdf.save();
  }

  static pw.Widget _incomeSummary(
    IncomeStatement is_,
    String suffix,
    pw.Font regular,
    pw.Font bold,
  ) {
    final isProfit = is_.netProfit >= 0;
    return _rtl(
      pw.Container(
        padding: const pw.EdgeInsets.all(12),
        decoration: pw.BoxDecoration(
          color: isProfit ? _mintSoft : _redBg,
          borderRadius: pw.BorderRadius.circular(10),
          border: pw.Border.all(color: isProfit ? _mint : _redText, width: 0.6),
        ),
        child: pw.Row(
          children: [
            _summaryBox(
              'إجمالي الإيرادات',
              '${fmtMoney(is_.totalRevenue)}$suffix',
              regular,
              bold,
            ),
            pw.SizedBox(width: 6),
            _summaryBox(
              'إجمالي المصروفات',
              '${fmtMoney(is_.totalExpenses)}$suffix',
              regular,
              bold,
            ),
            pw.SizedBox(width: 6),
            _summaryBox(
              isProfit ? 'صافي الربح' : 'صافي الخسارة',
              '${fmtMoney(is_.netProfit.abs())}$suffix',
              regular,
              bold,
              emphasized: true,
              color: isProfit ? _teal : _redText,
            ),
          ],
        ),
      ),
    );
  }

  // ---------- أدوات مشتركة ----------

  static pw.Widget _statementSection(
    String title,
    List<StatementLine> lines,
    String suffix,
    pw.Font regular,
    pw.Font bold,
  ) {
    if (lines.isEmpty) {
      return _rtl(
        pw.Container(
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            color: _surface,
            borderRadius: pw.BorderRadius.circular(6),
          ),
          child: pw.Text(
            '$title: لا حركات.',
            style: pw.TextStyle(font: regular, fontSize: 9, color: _greyText),
          ),
        ),
      );
    }
    final rows = <pw.TableRow>[
      _tableRow(
        ['الحساب', 'الوصف', 'المبلغ'],
        regular,
        _greyText,
        isHeader: true,
      ),
    ];
    for (final l in lines) {
      rows.add(
        _tableRow(
          [l.account, l.label, '${fmtMoney(l.signed)}$suffix'],
          regular,
          _dark,
        ),
      );
    }
    final total = lines.fold(0.0, (s, l) => s + l.signed);
    rows.add(
      _tableRow(
        ['المجموع', '', '${fmtMoney(total)}$suffix'],
        regular,
        _teal,
        isHeader: true,
      ),
    );

    return _rtl(
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            title,
            style: pw.TextStyle(font: bold, fontSize: 13, color: _teal),
          ),
          pw.SizedBox(height: 6),
          pw.Table(
            border: pw.TableBorder.all(color: _border, width: 0.4),
            defaultColumnWidth: const pw.IntrinsicColumnWidth(),
            children: rows,
          ),
        ],
      ),
    );
  }

  static pw.Widget _unclassifiedSection(
    List<StatementLine> lines,
    String suffix,
    pw.Font regular,
    pw.Font bold,
  ) {
    return _rtl(
      pw.Container(
        padding: const pw.EdgeInsets.all(10),
        decoration: pw.BoxDecoration(
          color: _amberBg,
          borderRadius: pw.BorderRadius.circular(8),
          border: pw.Border.all(color: _amberText, width: 0.5),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              'تنبيه: حسابات غير مصنّفة',
              style: pw.TextStyle(font: bold, fontSize: 11, color: _amberText),
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              'هذه الحسابات لا تصنيف لها في الدليل — صنّفها لتحسين دقة القوائم.',
              style: pw.TextStyle(font: regular, fontSize: 9, color: _dark),
            ),
          ],
        ),
      ),
    );
  }

  static pw.Widget _titleBlock(
    String title,
    String subtitle,
    pw.Font regular,
    pw.Font bold,
  ) {
    return _rtl(
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            title,
            style: pw.TextStyle(font: bold, fontSize: 18, color: _dark),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            subtitle,
            style: pw.TextStyle(font: regular, fontSize: 10, color: _teal),
          ),
        ],
      ),
    );
  }

  static pw.Widget _noDataBlock(pw.Font regular, pw.Font bold, String message) {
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
              message,
              style: pw.TextStyle(font: bold, fontSize: 12, color: _dark),
              textAlign: pw.TextAlign.center,
            ),
          ],
        ),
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
              style: pw.TextStyle(font: bold, fontSize: 10, color: color),
            ),
          ],
        ),
      ),
    );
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
        'تقرير مالي — تطبيق فاتورة',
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
  }) {
    return pw.TableRow(
      children: [
        for (final c in cells)
          pw.Padding(
            padding: const pw.EdgeInsets.all(5),
            child: pw.Text(
              c,
              style: pw.TextStyle(
                font: font,
                fontSize: isHeader ? 7.5 : 8,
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

  static String _fmtCurrencies(Map<String, double> m) {
    if (m.isEmpty) return '0';
    return m.entries.map((e) => '${fmtMoney(e.value)} ${e.key}').join(' / ');
  }
}
