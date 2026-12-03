/// تقرير فترة مخصص PDF بهوية المتجر (البند 14 — تحسينات عالمية).
///
/// يبني تقرير مبيعات PDF لأي فترة زمنية مخصصة (تاريخ من/إلى) يحددها
/// المستخدم، بهوية المتجر (الشعار + الاسم + الهاتف) وخط Amiri عربي RTL.
/// هذا يكمّل [ReportsPdfService.buildPeriodReport] الموجودة التي تستخدم
/// نطاقات ثابتة (هذا الشهر/الشهر الماضي...) — هنا المستخدم يختار أي
/// تواريخ.
///
/// يعيد استخدام [PeriodEngine.build] بتمرير نطاق مخصص عبر
/// [PeriodRange.all] ثم فلترة النتائج، لكن أبسط: نمرر النطاق المخصص
/// مباشرة. لذا نضيف `PeriodEngine.buildCustomRange` يأخذ from/to مباشرة.
///
/// نقي بلا Flutter — يعيد `Uint8List` جاهزاً للمشاركة.
library;

import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../intelligence/period_engine.dart';
import '../models/invoice.dart';
import '../models/payment.dart';
import 'pdf_service.dart' show PdfService, PdfTemplateOptions;
import 'settings_provider.dart';
import '../utils/formatters.dart';

/// خدمة تقرير فترة مخصص PDF.
class CustomPeriodPdfService {
  CustomPeriodPdfService._();

  // ألوان الهوية — النعناعي والتيل بلا ذهبي.
  static const PdfColor _mint = PdfColor.fromInt(0xFF12B886);
  static const PdfColor _teal = PdfColor.fromInt(0xFF0F766E);
  static const PdfColor _dark = PdfColor.fromInt(0xFF0F2A24);
  static const PdfColor _greyText = PdfColor.fromInt(0xFF64748B);
  static const PdfColor _border = PdfColor.fromInt(0xFFCBD5D1);
  static const PdfColor _surface = PdfColor.fromInt(0xFFF3F7F5);
  static const PdfColor _mintSoft = PdfColor.fromInt(0xFFD1FAE5);

  /// اسم ملف التقرير المقترح.
  static String fileName(DateTime from, DateTime to) {
    final f = DateFormat('yyyy-MM-dd').format(from);
    final t = DateFormat('yyyy-MM-dd').format(to);
    return 'تقرير الفترة $f إلى $t.pdf';
  }

  /// بناء تقرير فترة مخصص PDF.
  ///
  /// [docs] كل المستندات (يُرشّح داخلياً للفترة). [from]/[to] حدود الفترة
  /// (من inclusive، إلى exclusive). [org] بيانات المؤسسة. [options] خيارات
  /// القالب (الهامش والشعار).
  static Future<Uint8List> buildReport(
    List<InvoiceDoc> docs, {
    required DateTime from,
    required DateTime to,
    OrgInfo org = const OrgInfo(),
    PdfTemplateOptions options = PdfTemplateOptions.defaults,
  }) async {
    final (regular, bold) = await PdfService.loadFonts();
    final stats = _computeStats(docs, from: from, to: to);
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
          _titleBlock(from, to, regular, bold),
          pw.SizedBox(height: 12),
          if (stats.isEmpty)
            _noDataBlock(regular, bold)
          else ...[
            for (final entry in stats.entries) ...[
              _currencySection(entry.key, entry.value, regular, bold),
              pw.SizedBox(height: 14),
            ],
            _summaryAcrossCurrencies(stats, regular, bold),
          ],
        ],
      ),
    );
    return pdf.save();
  }

  /// يحسب إحصائيات الفترة المخصصة مقسّمة حسب العملة.
  static Map<String, _CustomPeriodStats> _computeStats(
    List<InvoiceDoc> docs, {
    required DateTime from,
    required DateTime to,
  }) {
    final builders = <String, _CustomPeriodStatsBuilder>{};

    for (final d in docs) {
      // الفلترة الزمنية: من inclusive، إلى exclusive.
      final inRange = !d.date.isBefore(from) && d.date.isBefore(to);
      if (!inRange) continue;
      // فقط الفواتير الفعلية (لا مسودات/ملغاة/عروض/جرد).
      if (d.docType != DocType.invoice) {
        // عروض الأسعار تُحسب منفصلة.
        if (d.docType == DocType.quotation && !d.isDraft) {
          final key = d.currency.trim();
          builders[key] ??= _CustomPeriodStatsBuilder(key);
          builders[key]!.quotationsValue += d.grandTotal;
          builders[key]!.quotationsCount += 1;
        }
        continue;
      }
      if (d.isDraft || d.docStatus == DocStatus.cancelled) continue;

      final key = d.currency.trim();
      builders[key] ??= _CustomPeriodStatsBuilder(key);
      final b = builders[key]!;
      b.invoicesCount += 1;
      b.revenue += d.grandTotal;
      b.collected += d.paidAmount;
      b.vatCollected += d.vatAmount;
      b.discounts += d.discountAmount;

      // الدفعات.
      for (final p in d.payments) {
        // الدفعة ضمن الفترة؟
        final pDate = DateTime.tryParse(p.dateIso);
        if (pDate == null) continue;
        if (pDate.isBefore(from) || !pDate.isBefore(to)) continue;
        b.paymentsByMethod[p.method] =
            (b.paymentsByMethod[p.method] ?? 0) + p.amount;
      }
    }

    final result = <String, _CustomPeriodStats>{};
    builders.forEach((k, b) {
      result[k] = b.build();
    });
    return result;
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
        'تقرير الفترة — تطبيق فاتورة',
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
    DateTime from,
    DateTime to,
    pw.Font regular,
    pw.Font bold,
  ) {
    final fromStr = DateFormat('yyyy/MM/dd').format(from);
    final toStr = DateFormat('yyyy/MM/dd').format(to);
    return _rtl(
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            'تقرير فترة مخصص',
            style: pw.TextStyle(
              font: bold,
              fontSize: 18,
              color: _dark,
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            'الفترة: $fromStr — $toStr',
            style: pw.TextStyle(
              font: regular,
              fontSize: 11,
              color: _teal,
              fontWeight: pw.FontWeight.bold,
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
              'لا توجد بيانات في هذه الفترة',
              style: pw.TextStyle(
                font: bold,
                fontSize: 12,
                color: _dark,
              ),
            ),
            pw.SizedBox(height: 6),
            pw.Text(
              'جرّب فترة زمنية أخرى أو تأكد من وجود فواتير مؤرخة ضمن النطاق.',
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

  static pw.Widget _currencySection(
    String currency,
    _CustomPeriodStats s,
    pw.Font regular,
    pw.Font bold,
  ) {
    final suffix = currency.isEmpty ? '' : ' $currency';
    final currencyLabel = currency.isEmpty ? 'بدون عملة محددة' : 'العملة: $currency';
    return _rtl(
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            currencyLabel,
            style: pw.TextStyle(
              font: bold,
              fontSize: 13,
              color: _teal,
            ),
          ),
          pw.SizedBox(height: 8),
          // صف ملخصات.
          pw.Row(
            children: [
              _summaryBox('الفواتير', '${s.invoicesCount}', regular, bold),
              pw.SizedBox(width: 6),
              _summaryBox(
                'متوسط الفاتورة',
                '${fmtMoney(s.avgInvoice)}$suffix',
                regular,
                bold,
              ),
              pw.SizedBox(width: 6),
              _summaryBox(
                'نسبة التحصيل',
                '${(s.collectionRate * 100).round()}%',
                regular,
                bold,
                emphasized: true,
              ),
            ],
          ),
          pw.SizedBox(height: 10),
          // جدول التفاصيل.
          _detailsTable(s, suffix, regular, bold),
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
                color: _dark,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static pw.Widget _detailsTable(
    _CustomPeriodStats s,
    String suffix,
    pw.Font regular,
    pw.Font bold,
  ) {
    final rows = <pw.TableRow>[
      _tableRow(['البند', 'القيمة'], regular, _greyText, isHeader: true),
    ];
    rows.add(_tableRow(
      ['الإيراد', '${fmtMoney(s.revenue)}$suffix'],
      regular,
      _dark,
    ));
    rows.add(_tableRow(
      ['المحصّل', '${fmtMoney(s.collected)}$suffix'],
      regular,
      _dark,
    ));
    rows.add(_tableRow(
      ['المتبقي', '${fmtMoney(s.outstanding)}$suffix'],
      regular,
      _dark,
    ));
    rows.add(_tableRow(
      ['ضريبة القيمة المضافة', '${fmtMoney(s.vatCollected)}$suffix'],
      regular,
      _dark,
    ));
    rows.add(_tableRow(
      ['الخصومات الممنوحة', '${fmtMoney(s.discounts)}$suffix'],
      regular,
      _dark,
    ));
    if (s.quotationsCount > 0) {
      rows.add(_tableRow(
        ['عروض الأسعار (${s.quotationsCount})', '${fmtMoney(s.quotationsValue)}$suffix'],
        regular,
        _dark,
      ));
    }
    s.paymentsByMethod.forEach((method, amount) {
      rows.add(_tableRow(
        ['تحصيل ${method.label}', '${fmtMoney(amount)}$suffix'],
        regular,
        _dark,
      ));
    });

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
            padding: const pw.EdgeInsets.all(5),
            child: pw.Text(
              c,
              style: pw.TextStyle(
                font: font,
                fontSize: isHeader ? 8 : 8.5,
                color: color,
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

  /// ملخص عبر كل العملات (عدد العملات، إجمالي الإيرادات).
  static pw.Widget _summaryAcrossCurrencies(
    Map<String, _CustomPeriodStats> stats,
    pw.Font regular,
    pw.Font bold,
  ) {
    if (stats.length <= 1) return pw.SizedBox.shrink();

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
            pw.Text(
              'ملخص عبر العملات',
              style: pw.TextStyle(
                font: bold,
                fontSize: 11,
                color: _teal,
              ),
            ),
            pw.SizedBox(height: 6),
            pw.Text(
              'توجد ${stats.length} عملات في هذه الفترة. الأرقام أعلاه '
              'مفصولة لكل عملة ولا تُجمع عبر العملات.',
              style: pw.TextStyle(
                font: regular,
                fontSize: 9,
                color: _greyText,
              ),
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
}

/// إحصائيات فترة مخصصة لعملة واحدة.
class _CustomPeriodStats {
  final String currency;
  final int invoicesCount;
  final double revenue;
  final double collected;
  final double vatCollected;
  final double discounts;
  final double quotationsValue;
  final int quotationsCount;
  final Map<PaymentMethod, double> paymentsByMethod;

  const _CustomPeriodStats({
    required this.currency,
    required this.invoicesCount,
    required this.revenue,
    required this.collected,
    required this.vatCollected,
    required this.discounts,
    required this.quotationsValue,
    required this.quotationsCount,
    required this.paymentsByMethod,
  });

  double get outstanding => revenue > collected ? revenue - collected : 0;
  double get avgInvoice => invoicesCount > 0 ? revenue / invoicesCount : 0;
  double get collectionRate =>
      revenue <= 0 ? 0 : (collected / revenue).clamp(0, 1);
}

/// باني إحصائيات فترة مخصصة (قابل للتعديل أثناء التجميع).
class _CustomPeriodStatsBuilder {
  final String currency;
  int invoicesCount = 0;
  double revenue = 0;
  double collected = 0;
  double vatCollected = 0;
  double discounts = 0;
  double quotationsValue = 0;
  int quotationsCount = 0;
  final Map<PaymentMethod, double> paymentsByMethod = {};

  _CustomPeriodStatsBuilder(this.currency);

  _CustomPeriodStats build() => _CustomPeriodStats(
        currency: currency,
        invoicesCount: invoicesCount,
        revenue: revenue,
        collected: collected,
        vatCollected: vatCollected,
        discounts: discounts,
        quotationsValue: quotationsValue,
        quotationsCount: quotationsCount,
        paymentsByMethod: Map.unmodifiable(paymentsByMethod),
      );
}
