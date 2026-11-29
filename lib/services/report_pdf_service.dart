import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../intelligence/aging_engine.dart';
import '../intelligence/models.dart';
import '../intelligence/proactive_engine.dart';
import '../intelligence/text_utils.dart' show fmtCompactEngine;
import '../services/pdf_service.dart' show PdfService, PdfTemplateOptions;
import '../services/settings_provider.dart';
import '../utils/formatters.dart';

/// تقرير الذكاء الأسبوعي بصيغة PDF: يجمّع كل نتائج محرك الذكاء
/// (المؤشرات، الصحة، الإيراد والتنبؤ، تصنيف الأصناف ABC، النمط
/// الأسبوعي، أعلى العملاء والأصناف، والرؤى) في ملف عربي منسق RTL
/// بخط Amiri نفسه المستخدم في المستندات — للأرشفة أو المشاركة
/// مع المحاسب.
class ReportPdfService {
  ReportPdfService._();

  static const PdfColor _dark = PdfColor.fromInt(0xFF064E3B);
  static const PdfColor _greyText = PdfColor.fromInt(0xFF64748B);
  static const PdfColor _zebra = PdfColor.fromInt(0xFFF3F7F5);
  static const PdfColor _border = PdfColor.fromInt(0xFFCBD5D1);
  static const PdfColor _boxBg = PdfColor.fromInt(0xFFF8FAF9);
  static const PdfColor _accentBg = PdfColor.fromInt(0xFFD1FAE5);
  static const PdfColor _warnBg = PdfColor.fromInt(0xFFFFF7ED);

  /// اسم ملف التقرير المقترح.
  static String fileName(DateTime at) =>
      'تقرير الذكاء ${DateFormat('yyyy-MM-dd').format(at)}.pdf';

  /// توليد بايتات تقرير الذكاء.
  ///
  /// [org] بيانات المؤسسة التي تظهر في الترويسة.
  static Future<Uint8List> buildReport(
    IntelligenceReport report, {
    OrgInfo org = const OrgInfo(),
    PdfTemplateOptions options = PdfTemplateOptions.defaults,
  }) async {
    final (regular, bold) = await PdfService.loadFonts();
    final classes = report.classification;
    final weekday = report.weekday;
    final at = report.generatedAt;

    final pdf = pw.Document();
    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: pw.EdgeInsets.all(
          options.a4MarginMm.clamp(3.0, 24.0).toDouble() * PdfPageFormat.mm,
        ),
        textDirection: pw.TextDirection.rtl,
        header: (ctx) => _pageHeader(ctx, regular, bold, org, at, options),
        footer: (ctx) => _pageFooter(ctx, regular),
        build: (ctx) => [
          _titleBlock(report, regular, bold, options),
          pw.SizedBox(height: 12),
          _kpiSection(report, regular, bold, options),
          pw.SizedBox(height: 12),
          if (report.health != null)
            _healthSection(report, regular, bold, options),
          pw.SizedBox(height: 12),
          _monthlySection(report, regular, bold, options),
          pw.SizedBox(height: 12),
          if (report.forecast != null)
            _forecastSection(report.forecast!, regular, bold, options),
          pw.SizedBox(height: 12),
          if (weekday != null) _weekdaySection(weekday, regular, bold, options),
          pw.SizedBox(height: 12),
          if (classes != null && !classes.isEmpty)
            _classificationSection(classes, regular, bold, options),
          pw.SizedBox(height: 12),
          _topSection(report, regular, bold),
          pw.SizedBox(height: 12),
          // جديد 2.0: أعمار الديون والتوقعات الاستباقية.
          if (report.aging != null && report.aging!.entries.isNotEmpty)
            _agingSection(report.aging!, regular, bold, options),
          pw.SizedBox(height: 12),
          if (report.proactive != null && report.proactive!.insights.isNotEmpty)
            _proactiveSection(report.proactive!, regular, bold, options),
          pw.SizedBox(height: 12),
          if (report.insights.isNotEmpty)
            _insightsSection(report, regular, bold),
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
    DateTime at,
    PdfTemplateOptions options,
  ) {
    final pw.Widget rightSide;
    if (org.isEmpty) {
      rightSide = pw.Text(
        'تقرير الذكاء الأسبوعي — تطبيق فاتورة',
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
          if (org.website.trim().isNotEmpty)
            pw.Text(
              org.website.trim(),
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

  static pw.Widget _pageFooter(pw.Context ctx, pw.Font regular) {
    return pw.Container(
      padding: const pw.EdgeInsets.only(top: 6),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: _border, width: 0.6)),
      ),
      child: _rtl(
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'تقرير محلي مولد داخل جهازك بواسطة محرك الذكاء — تطبيق فاتورة',
              style: pw.TextStyle(font: regular, fontSize: 8, color: _greyText),
            ),
            pw.Text(
              'تاريخ التوليد: '
              '${DateFormat('yyyy/MM/dd - HH:mm').format(DateTime.now())}',
              style: pw.TextStyle(font: regular, fontSize: 8, color: _greyText),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- العنوان ----------

  static pw.Widget _titleBlock(
    IntelligenceReport report,
    pw.Font regular,
    pw.Font bold,
    PdfTemplateOptions options,
  ) {
    final logo = _logoImage(options);
    final at = report.generatedAt;
    final periodEnd = at;
    final periodStart = at.subtract(const Duration(days: 6));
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
                    'تقرير الذكاء الأسبوعي',
                    style: pw.TextStyle(
                      font: bold,
                      fontSize: 18,
                      color: PdfColors.white,
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    'فترة العرض: ${DateFormat('yyyy/MM/dd').format(periodStart)} '
                    '— ${DateFormat('yyyy/MM/dd').format(periodEnd)}',
                    style: pw.TextStyle(
                      font: regular,
                      fontSize: 10,
                      color: PdfColors.white,
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    'مولد تلقائياً من بيانات ${report.kpis.docsCount} مستند '
                    'محفوظة محلياً — كل الأرقام محسوبة داخل الجهاز',
                    style: pw.TextStyle(
                      font: regular,
                      fontSize: 9,
                      color: _accentBg,
                    ),
                  ),
                ],
              ),
            ),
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

  // ---------- المؤشرات ----------

  static pw.Widget _kpiSection(
    IntelligenceReport report,
    pw.Font regular,
    pw.Font bold,
    PdfTemplateOptions options,
  ) {
    final k = report.kpis;
    pw.Widget cell(String label, String value, {bool accent = false}) {
      return pw.Expanded(
        child: pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 9),
          decoration: pw.BoxDecoration(
            color: accent ? _accentBg : _boxBg,
            border: pw.Border.all(
              color: accent ? options.headerColor : _border,
              width: accent ? 1.2 : 0.6,
            ),
            borderRadius: pw.BorderRadius.circular(8),
          ),
          child: pw.Column(
            children: [
              pw.Text(
                label,
                style: pw.TextStyle(
                  font: regular,
                  fontSize: 8,
                  color: _greyText,
                ),
              ),
              pw.SizedBox(height: 3),
              pw.Text(
                value,
                style: pw.TextStyle(
                  font: bold,
                  fontSize: 12.5,
                  color: accent ? _dark : null,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        _sectionHeading('مؤشرات الأداء الرئيسية', bold),
        pw.Row(
          children: [
            cell('عدد الفواتير', fmtInt(k.invoicesCount)),
            pw.SizedBox(width: 6),
            cell('إجمالي الإيراد', fmtMoney(k.revenueTotal), accent: true),
            pw.SizedBox(width: 6),
            cell('المحصّل', fmtMoney(k.collected)),
          ],
        ),
        pw.SizedBox(height: 6),
        pw.Row(
          children: [
            cell('المتبقي', fmtMoney(k.outstanding)),
            pw.SizedBox(width: 6),
            cell('نسبة التحصيل', '${(k.collectionRate * 100).round()}%'),
            pw.SizedBox(width: 6),
            cell('متوسط الفاتورة', fmtMoney(k.avgInvoiceValue)),
          ],
        ),
        pw.SizedBox(height: 6),
        pw.Row(
          children: [
            cell('عروض الأسعار', '${k.quotationsCount} عرض'),
            pw.SizedBox(width: 6),
            cell('الضريبة المسجلة', fmtMoney(k.vatTotal)),
            pw.SizedBox(width: 6),
            cell(
              'نمو هذا الشهر',
              k.momGrowthPct == null
                  ? '—'
                  : '${k.momGrowthPct! >= 0 ? '+' : ''}${k.momGrowthPct!.round()}%',
              accent: (k.momGrowthPct ?? 0) >= 10,
            ),
          ],
        ),
      ],
    );
  }

  // ---------- الصحة ----------

  static pw.Widget _healthSection(
    IntelligenceReport report,
    pw.Font regular,
    pw.Font bold,
    PdfTemplateOptions options,
  ) {
    final h = report.health!;
    pw.Widget bar(String label, double value) {
      return pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 4),
        child: pw.Row(
          children: [
            pw.SizedBox(
              width: 92,
              child: pw.Text(
                label,
                style: pw.TextStyle(font: regular, fontSize: 9),
              ),
            ),
            pw.Expanded(
              child: pw.Row(
                children: [
                  pw.Expanded(
                    flex: (value * 100).round().clamp(0, 100),
                    child: pw.Container(
                      height: 8,
                      decoration: pw.BoxDecoration(
                        color: options.headerColor,
                        borderRadius: pw.BorderRadius.horizontal(
                          left: pw.Radius.circular(4),
                        ),
                      ),
                    ),
                  ),
                  pw.Expanded(
                    flex: 100 - (value * 100).round().clamp(0, 100),
                    child: pw.Container(
                      height: 8,
                      decoration: pw.BoxDecoration(
                        color: _zebra,
                        border: pw.Border.all(color: _border, width: 0.4),
                        borderRadius: pw.BorderRadius.horizontal(
                          right: pw.Radius.circular(4),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(width: 6),
            pw.SizedBox(
              width: 34,
              child: pw.Text(
                '${(value * 100).round()}%',
                textAlign: pw.TextAlign.left,
                style: pw.TextStyle(font: bold, fontSize: 9),
              ),
            ),
          ],
        ),
      );
    }

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        _sectionHeading('مؤشر صحة النشاط', bold),
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            color: _boxBg,
            border: pw.Border.all(color: _border, width: 0.6),
            borderRadius: pw.BorderRadius.circular(8),
          ),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Container(
                width: 64,
                padding: const pw.EdgeInsets.symmetric(vertical: 10),
                decoration: pw.BoxDecoration(
                  color: _accentBg,
                  borderRadius: pw.BorderRadius.circular(10),
                  border: pw.Border.all(color: options.headerColor, width: 1),
                ),
                child: pw.Column(
                  children: [
                    pw.Text(
                      '${h.score}',
                      style: pw.TextStyle(
                        font: bold,
                        fontSize: 20,
                        color: _dark,
                      ),
                    ),
                    pw.Text(
                      h.label,
                      style: pw.TextStyle(
                        font: regular,
                        fontSize: 8,
                        color: _dark,
                      ),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(width: 12),
              pw.Expanded(
                child: pw.Column(
                  children: [
                    bar('التحصيل', h.collectionPart),
                    bar('النمو', h.growthPart),
                    bar('النشاط', h.activityPart),
                    bar('اكتمال البيانات', h.qualityPart),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------- الإيراد الشهري + التنبؤ ----------

  static pw.Widget _monthlySection(
    IntelligenceReport report,
    pw.Font regular,
    pw.Font bold,
    PdfTemplateOptions options,
  ) {
    final points = report.monthly;
    final maxRev = points.fold<double>(
      0.000001,
      (m, p) => p.revenue > m ? p.revenue : m,
    );
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        _sectionHeading('الإيراد الشهري — آخر 6 أشهر', bold),
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: _border, width: 0.6),
            borderRadius: pw.BorderRadius.circular(8),
          ),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < points.length; i++) ...[
                if (i > 0) pw.SizedBox(width: 8),
                pw.Expanded(
                  child: pw.Column(
                    mainAxisAlignment: pw.MainAxisAlignment.end,
                    children: [
                      pw.Text(
                        points[i].revenue > 0
                            ? fmtCompactEngine(points[i].revenue)
                            : '0',
                        style: pw.TextStyle(
                          font: regular,
                          fontSize: 6.5,
                          color: _greyText,
                        ),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Container(
                        height: 8 + 52 * (points[i].revenue / maxRev),
                        width: double.infinity,
                        decoration: pw.BoxDecoration(
                          color: points[i].revenue > 0
                              ? options.headerColor
                              : _zebra,
                          borderRadius: pw.BorderRadius.circular(3),
                        ),
                      ),
                      pw.SizedBox(height: 3),
                      pw.Text(
                        points[i].label,
                        style: pw.TextStyle(
                          font: regular,
                          fontSize: 7.5,
                          color: _dark,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  static pw.Widget _forecastSection(
    ForecastResult f,
    pw.Font regular,
    pw.Font bold,
    PdfTemplateOptions options,
  ) {
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        color: _warnBg,
        border: pw.Border.all(color: options.headerColor, width: 0.8),
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            'التنبؤ بإيراد ${f.nextPoint.labelWithYear}',
            style: pw.TextStyle(font: bold, fontSize: 11, color: _dark),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            'المتوقع: ${fmtMoney(f.forecastValue)}  •  '
            'النطاق: ${fmtMoney(f.lower)} — ${fmtMoney(f.upper)}  •  '
            'الثقة: ${f.confidenceLabel}',
            style: pw.TextStyle(font: regular, fontSize: 9.5),
          ),
          pw.SizedBox(height: 2),
          pw.Text(
            'الطريقة: ${f.methodNote}.',
            style: pw.TextStyle(font: regular, fontSize: 8.5, color: _greyText),
          ),
        ],
      ),
    );
  }

  // ---------- النمط الأسبوعي ----------

  static pw.Widget _weekdaySection(
    WeekdayPattern w,
    pw.Font regular,
    pw.Font bold,
    PdfTemplateOptions options,
  ) {
    final maxRev = w.days.fold<double>(
      0.000001,
      (m, d) => d.revenue > m ? d.revenue : m,
    );
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        _sectionHeading('النمط الأسبوعي — توزيع النشاط على أيام الأسبوع', bold),
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: _border, width: 0.6),
            borderRadius: pw.BorderRadius.circular(8),
          ),
          child: pw.Column(
            children: [
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < w.days.length; i++) ...[
                    if (i > 0) pw.SizedBox(width: 6),
                    pw.Expanded(
                      child: pw.Column(
                        mainAxisAlignment: pw.MainAxisAlignment.end,
                        children: [
                          pw.Container(
                            height: 6 + 40 * (w.days[i].revenue / maxRev),
                            width: double.infinity,
                            decoration: pw.BoxDecoration(
                              color: w.days[i].revenue > 0
                                  ? options.headerColor
                                  : _zebra,
                              borderRadius: pw.BorderRadius.circular(3),
                            ),
                          ),
                          pw.SizedBox(height: 3),
                          pw.Text(
                            '${(w.days[i].share * 100).round()}%',
                            style: pw.TextStyle(font: bold, fontSize: 6.5),
                          ),
                          pw.Text(
                            w.days[i].label,
                            style: pw.TextStyle(
                              font: regular,
                              fontSize: 7,
                              color: _dark,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              pw.SizedBox(height: 6),
              pw.Text(
                w.summary,
                style: pw.TextStyle(font: regular, fontSize: 9),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------- تصنيف الأصناف ----------

  static pw.Widget _classificationSection(
    ItemClassReport c,
    pw.Font regular,
    pw.Font bold,
    PdfTemplateOptions options,
  ) {
    final shown = c.items.length > 12 ? c.items.sublist(0, 12) : c.items;
    pw.Widget classChip(
      String label,
      String desc,
      String count, {
      required PdfColor color,
    }) {
      return pw.Expanded(
        child: pw.Container(
          padding: const pw.EdgeInsets.all(6),
          decoration: pw.BoxDecoration(
            color: color,
            borderRadius: pw.BorderRadius.circular(6),
          ),
          child: pw.Column(
            children: [
              pw.Text(
                '$label — $count',
                style: pw.TextStyle(
                  font: bold,
                  fontSize: 9,
                  color: PdfColors.white,
                ),
              ),
              pw.Text(
                desc,
                style: pw.TextStyle(
                  font: regular,
                  fontSize: 7,
                  color: PdfColors.white,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        _sectionHeading('تصنيف الأصناف ABC (مبدأ باريتو)', bold),
        pw.Row(
          children: [
            classChip(
              'فئة A',
              '${(c.shareA * 100).round()}% من الإيراد',
              '${c.countA} صنف',
              color: options.headerColor,
            ),
            pw.SizedBox(width: 6),
            classChip(
              'فئة B',
              '${(c.shareB * 100).round()}%',
              '${c.countB} صنف',
              color: const PdfColor.fromInt(0xFFD97706),
            ),
            pw.SizedBox(width: 6),
            classChip(
              'فئة C',
              '${(c.shareC * 100).round()}%',
              '${c.countC} صنف',
              color: const PdfColor.fromInt(0xFF64748B),
            ),
          ],
        ),
        pw.SizedBox(height: 8),
        pw.Table(
          border: pw.TableBorder.all(color: _border, width: 0.5),
          columnWidths: const {
            // الترتيب الفعلي من اليسار إلى اليمين (عرض RTL).
            0: pw.FlexColumnWidth(1.2), // آخر بيع
            1: pw.FlexColumnWidth(1.0), // سرعة الدوران
            2: pw.FlexColumnWidth(0.9), // الحصة
            3: pw.FlexColumnWidth(1.3), // الإيراد
            4: pw.FlexColumnWidth(3.2), // الصنف
            5: pw.FlexColumnWidth(0.6), // الفئة
            6: pw.FlexColumnWidth(0.5), // م
          },
          children: [
            _tableRow(
              cells: const [
                'آخر بيع',
                'سرعة الدوران',
                'الحصة',
                'الإيراد',
                'الصنف',
                'الفئة',
                'م',
              ],
              font: bold,
              isHeader: true,
              options: options,
            ),
            for (var i = 0; i < shown.length; i++)
              _tableRow(
                cells: [
                  shown[i].lastSold == null
                      ? '—'
                      : DateFormat('yyyy/MM/dd').format(shown[i].lastSold!),
                  shown[i].speedLabel,
                  '${(shown[i].revenueShare * 100).round()}%',
                  fmtMoney(shown[i].revenue),
                  shown[i].label,
                  shown[i].abcLabel,
                  '${i + 1}',
                ],
                font: regular,
                zebra: i.isOdd,
                options: options,
              ),
          ],
        ),
        if (c.items.length > 12)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 4),
            child: pw.Text(
              '+ ${c.items.length - 12} صنفاً آخر يظهر في التطبيق',
              style: pw.TextStyle(font: regular, fontSize: 8, color: _greyText),
            ),
          ),
        if (c.deadLabels.isNotEmpty)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 5),
            child: pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(8),
              decoration: pw.BoxDecoration(
                color: _warnBg,
                border: pw.Border.all(color: _border, width: 0.5),
                borderRadius: pw.BorderRadius.circular(6),
              ),
              child: pw.Text(
                'أصناف راكدة (45 يوماً أو أكثر بلا بيع): '
                '${c.deadLabels.join('، ')}',
                style: pw.TextStyle(font: regular, fontSize: 9),
              ),
            ),
          ),
      ],
    );
  }

  // ---------- أعلى العملاء والأصناف ----------

  static pw.Widget _topSection(
    IntelligenceReport report,
    pw.Font regular,
    pw.Font bold,
  ) {
    final clients = report.topClients;
    final items = report.topItems;
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              _sectionHeading('أعلى العملاء', bold),
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: _border, width: 0.5),
                  borderRadius: pw.BorderRadius.circular(8),
                ),
                child: clients.isEmpty
                    ? pw.Text(
                        'لا يوجد عملاء بعد',
                        style: pw.TextStyle(font: regular, fontSize: 9),
                      )
                    : pw.Column(
                        children: [
                          for (var i = 0; i < clients.length; i++)
                            pw.Padding(
                              padding: const pw.EdgeInsets.only(bottom: 3),
                              child: pw.Row(
                                mainAxisAlignment:
                                    pw.MainAxisAlignment.spaceBetween,
                                children: [
                                  pw.Text(
                                    clients[i].name,
                                    style: pw.TextStyle(
                                      font: regular,
                                      fontSize: 9,
                                    ),
                                  ),
                                  pw.Text(
                                    '${fmtMoney(clients[i].total)} '
                                    '(${clients[i].docsCount})',
                                    style: pw.TextStyle(
                                      font: bold,
                                      fontSize: 9,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
        pw.SizedBox(width: 10),
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              _sectionHeading('أعلى الأصناف', bold),
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: _border, width: 0.5),
                  borderRadius: pw.BorderRadius.circular(8),
                ),
                child: items.isEmpty
                    ? pw.Text(
                        'لا توجد أصناف بعد',
                        style: pw.TextStyle(font: regular, fontSize: 9),
                      )
                    : pw.Column(
                        children: [
                          for (var i = 0; i < items.length; i++)
                            pw.Padding(
                              padding: const pw.EdgeInsets.only(bottom: 3),
                              child: pw.Row(
                                mainAxisAlignment:
                                    pw.MainAxisAlignment.spaceBetween,
                                children: [
                                  pw.Text(
                                    items[i].label,
                                    style: pw.TextStyle(
                                      font: regular,
                                      fontSize: 9,
                                    ),
                                  ),
                                  pw.Text(
                                    fmtMoney(items[i].revenue),
                                    style: pw.TextStyle(
                                      font: bold,
                                      fontSize: 9,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------- الرؤى ----------

  static pw.Widget _insightsSection(
    IntelligenceReport report,
    pw.Font regular,
    pw.Font bold,
  ) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        _sectionHeading('الرؤى والتنبيهات', bold),
        for (var i = 0; i < report.insights.length; i++)
          pw.Container(
            width: double.infinity,
            margin: const pw.EdgeInsets.only(bottom: 5),
            padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 7),
            decoration: pw.BoxDecoration(
              color: _boxBg,
              border: pw.Border.all(color: _border, width: 0.5),
              borderRadius: pw.BorderRadius.circular(6),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  '${i + 1}. ${report.insights[i].title} '
                  '(${report.insights[i].severity.label})',
                  style: pw.TextStyle(font: bold, fontSize: 9.5, color: _dark),
                ),
                pw.SizedBox(height: 2),
                pw.Text(
                  report.insights[i].body,
                  style: pw.TextStyle(font: regular, fontSize: 8.8),
                ),
              ],
            ),
          ),
      ],
    );
  }

  // ---------- عناصر مشتركة ----------

  static pw.Widget _sectionHeading(String title, pw.Font bold) {
    return pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 4),
      margin: const pw.EdgeInsets.only(bottom: 6),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _border, width: 0.8)),
      ),
      child: pw.Text(
        title,
        style: pw.TextStyle(font: bold, fontSize: 12, color: _dark),
      ),
    );
  }

  static pw.TableRow _tableRow({
    required List<String> cells,
    required pw.Font font,
    required PdfTemplateOptions options,
    bool isHeader = false,
    bool zebra = false,
  }) {
    final bg = isHeader
        ? options.headerColor
        : (zebra ? _zebra : PdfColors.white);
    final fg = isHeader ? PdfColors.white : PdfColors.black;
    return pw.TableRow(
      decoration: pw.BoxDecoration(color: bg),
      children: [
        for (var j = 0; j < cells.length; j++)
          pw.Container(
            alignment: j == 4 ? pw.Alignment.centerRight : pw.Alignment.center,
            padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: pw.Text(
              cells[j],
              textAlign: j == 4 ? pw.TextAlign.right : pw.TextAlign.center,
              style: pw.TextStyle(font: font, fontSize: 8.6, color: fg),
            ),
          ),
      ],
    );
  }

  // ---------- أعمار الديون والتوقعات الاستباقية (جديد 2.0) ----------

  /// قسم أعمار الديون: جدول الشرائح مع النسب.
  static pw.Widget _agingSection(
    AgingReport aging,
    pw.Font regular,
    pw.Font bold,
    PdfTemplateOptions options,
  ) {
    final entries = <List<String>>[
      const ['الشريحة الزمنية', 'عدد الفواتير', 'المبلغ'],
    ];
    for (final e in aging.entries) {
      final suffix = e.currency.isEmpty ? '' : ' ${e.currency}';
      entries.add([
        e.bucket.label,
        '${e.docsCount}',
        '${fmtMoney(e.amount)}$suffix',
      ]);
    }
    return _simpleTableSection(
      title: 'أعمار الديون (توزيع المستحقات حسب التأخير)',
      rows: entries,
      regular: regular,
      bold: bold,
      options: options,
    );
  }

  /// قسم الرؤى الاستباقية: تحصيل متوقع، متابعة عروض، ضريبة غير محصلة.
  static pw.Widget _proactiveSection(
    ProactiveReport proactive,
    pw.Font regular,
    pw.Font bold,
    PdfTemplateOptions options,
  ) {
    final buf = <pw.Widget>[];
    for (final ins in proactive.insights) {
      buf.add(
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 4),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                '• ${ins.title}',
                style: pw.TextStyle(
                  font: bold,
                  fontSize: 10,
                  color: options.secondaryColor,
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                ins.body,
                style: pw.TextStyle(font: regular, fontSize: 9.5),
              ),
            ],
          ),
        ),
      );
    }
    return _sectionBox(
      title: 'التوقعات الاستباقية (تحليل المستقبل القريب)',
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: buf,
      ),
      regular: regular,
      bold: bold,
    );
  }

  /// صندوق قسم عام بعنوان ومحتوى.
  static pw.Widget _sectionBox({
    required String title,
    required pw.Widget child,
    required pw.Font regular,
    required pw.Font bold,
  }) {
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.all(12),
      decoration: pw.BoxDecoration(
        color: _boxBg,
        border: pw.Border.all(color: _border, width: 0.6),
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Container(
            padding: const pw.EdgeInsets.only(bottom: 5),
            margin: const pw.EdgeInsets.only(bottom: 6),
            decoration: const pw.BoxDecoration(
              border: pw.Border(
                bottom: pw.BorderSide(color: _border, width: 0.8),
              ),
            ),
            child: pw.Text(
              title,
              style: pw.TextStyle(font: bold, fontSize: 12, color: _dark),
            ),
          ),
          child,
        ],
      ),
    );
  }

  /// جدول مبسط بعنوان قسم (للأعمار وما شابه).
  static pw.Widget _simpleTableSection({
    required String title,
    required List<List<String>> rows,
    required pw.Font regular,
    required pw.Font bold,
    required PdfTemplateOptions options,
  }) {
    return _sectionBox(
      title: title,
      regular: regular,
      bold: bold,
      child: pw.Table(
        border: pw.TableBorder.all(color: _border, width: 0.6),
        columnWidths: const {
          0: pw.FlexColumnWidth(2),
          1: pw.FlexColumnWidth(1),
          2: pw.FlexColumnWidth(1.6),
        },
        children: [
          for (var i = 0; i < rows.length; i++)
            pw.TableRow(
              decoration: pw.BoxDecoration(
                color: i == 0
                    ? options.headerColor
                    : (i.isOdd ? _zebra : PdfColors.white),
              ),
              children: [
                for (final cell in rows[i])
                  pw.Container(
                    alignment: pw.Alignment.center,
                    padding: const pw.EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 4,
                    ),
                    child: pw.Text(
                      cell,
                      style: pw.TextStyle(
                        font: i == 0 ? bold : regular,
                        fontSize: 9.5,
                        color: i == 0 ? PdfColors.white : PdfColors.black,
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
