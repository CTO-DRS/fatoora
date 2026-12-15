import 'pdf_signature.dart';
import 'dart:typed_data';

import '../commerce/store_time_zone.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../intelligence/aging_engine.dart';
import '../models/payment.dart';
import '../intelligence/period_engine.dart';
import '../reports/daily_report.dart';
import '../services/pdf_service.dart' show PdfService, PdfTemplateOptions;
import '../services/settings_provider.dart';
import '../utils/formatters.dart';

/// خدمة التقارير المحاسبية PDF (جديد 2.0):
/// أعمار الديون، كشف حساب عميل، وملخص فترة — بنفس خط Amiri
/// وهوية «الأخضر المالي» المستخدمة في المستندات.
class ReportsPdfService {
  ReportsPdfService._();

  static const PdfColor _dark = PdfColor.fromInt(0xFF064E3B);
  static const PdfColor _greyText = PdfColor.fromInt(0xFF64748B);
  static const PdfColor _zebra = PdfColor.fromInt(0xFFF3F7F5);
  static const PdfColor _border = PdfColor.fromInt(0xFFCBD5D1);
  static const PdfColor _boxBg = PdfColor.fromInt(0xFFF8FAF9);
  static const PdfColor _accentBg = PdfColor.fromInt(0xFFD1FAE5);

  /// طابع زمني لأسماء الملفات.
  static String stamp() => DateFormat('yyyy-MM-dd').format(DateTime.now());

  static Future<Uint8List> _wrap(
    String title,
    String subtitle,
    List<pw.Widget> body, {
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
        header: (ctx) =>
            _header(ctx, regular, bold, title, subtitle, org, options),
        footer: (ctx) => _footer(ctx, regular, options),
        build: (ctx) => body,
      ),
    );
    return pdf.save();
  }

  static pw.Widget _header(
    pw.Context ctx,
    pw.Font regular,
    pw.Font bold,
    String title,
    String subtitle,
    OrgInfo org,
    PdfTemplateOptions options,
  ) {
    final logoBytes = options.logoBytes;
    pw.MemoryImage? logo;
    if (logoBytes != null && logoBytes.isNotEmpty) {
      try {
        logo = pw.MemoryImage(logoBytes);
      } catch (_) {
        logo = null;
      }
    }
    final contact = [
      if (org.phone.trim().isNotEmpty) 'هاتف: ${org.phone.trim()}',
      if (org.email.trim().isNotEmpty) 'البريد: ${org.email.trim()}',
      if (org.website.trim().isNotEmpty) org.website.trim(),
    ].join('  •  ');
    return pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 8),
      padding: const pw.EdgeInsets.only(bottom: 6),
      decoration: pw.BoxDecoration(
        border: pw.Border(
          bottom: pw.BorderSide(color: options.headerColor, width: 1),
        ),
      ),
      child: pw.Directionality(
        textDirection: pw.TextDirection.rtl,
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            if (logo != null)
              pw.Container(
                width: 30,
                height: 30,
                margin: const pw.EdgeInsetsDirectional.only(end: 8),
                child: pw.Image(logo, fit: pw.BoxFit.contain),
              ),
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    org.name.trim().isEmpty ? title : org.name.trim(),
                    style: pw.TextStyle(
                      font: bold,
                      fontSize: 11 * options.fontScale,
                      color: _dark,
                    ),
                  ),
                  pw.Text(
                    subtitle,
                    style: pw.TextStyle(
                      font: regular,
                      fontSize: 8 * options.fontScale,
                      color: _greyText,
                    ),
                  ),
                  if (contact.isNotEmpty)
                    pw.Text(
                      contact,
                      maxLines: 1,
                      style: pw.TextStyle(
                        font: regular,
                        fontSize: 7 * options.fontScale,
                        color: _greyText,
                      ),
                    ),
                ],
              ),
            ),
            pw.SizedBox(width: 8),
            pw.Text(
              'صفحة ${ctx.pageNumber} من ${ctx.pagesCount}',
              style: pw.TextStyle(
                font: regular,
                fontSize: 8.5 * options.fontScale,
                color: _greyText,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static pw.Widget _footer(
    pw.Context ctx,
    pw.Font regular,
    PdfTemplateOptions options,
  ) {
    return pw.Container(
      padding: const pw.EdgeInsets.only(top: 6),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: _border, width: 0.6)),
      ),
      child: pw.Directionality(
        textDirection: pw.TextDirection.rtl,
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pdfFooterSignature(
              font: regular,
              fontSize: 8 * options.fontScale,
              color: _greyText,
            ),
            pw.Text(
              DateFormat('yyyy/MM/dd - HH:mm').format(DateTime.now()),
              style: pw.TextStyle(
                font: regular,
                fontSize: 8 * options.fontScale,
                color: _greyText,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// عنوان قسم داخلي.
  static pw.Widget _sectionTitle(String text, pw.Font bold) {
    return pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 5),
      margin: const pw.EdgeInsets.only(bottom: 6, top: 4),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _border, width: 0.8)),
      ),
      child: pw.Text(
        text,
        style: pw.TextStyle(font: bold, fontSize: 12, color: _dark),
      ),
    );
  }

  /// جدول مبسط: أول صف رأس ملون.
  static pw.Widget _table(
    List<List<String>> rows, {
    required pw.Font regular,
    required pw.Font bold,
    Map<int, pw.FlexColumnWidth>? widths,
    PdfTemplateOptions options = PdfTemplateOptions.defaults,
  }) {
    final cols = rows.isEmpty ? 0 : rows.first.length;
    final effective =
        widths ??
        {for (var i = 0; i < cols; i++) i: const pw.FlexColumnWidth(1)};
    return pw.Table(
      border: pw.TableBorder.all(color: _border, width: 0.6),
      columnWidths: effective,
      children: [
        for (var i = 0; i < rows.length; i++)
          pw.TableRow(
            decoration: pw.BoxDecoration(
              color: i == 0
                  ? options.headerColor
                  : (i.isOdd ? _zebra : PdfColors.white),
            ),
            children: [
              for (var j = 0; j < rows[i].length; j++)
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 5,
                  ),
                  child: pw.Text(
                    rows[i][j],
                    style: pw.TextStyle(
                      font: i == 0 ? bold : regular,
                      fontSize: 9.5 * options.fontScale,
                      color: i == 0 ? PdfColors.white : PdfColors.black,
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  // ---------- 1) تقرير أعمار الديون ----------

  /// توليد تقرير أعمار الديون PDF.
  static Future<Uint8List> buildAgingReport(
    AgingReport aging, {
    OrgInfo org = const OrgInfo(),
    PdfTemplateOptions options = PdfTemplateOptions.defaults,
  }) async {
    final subtitle = org.name.trim().isEmpty
        ? 'حتى ${DateFormat('yyyy/MM/dd').format(aging.generatedAt)}'
        : '${org.name.trim()} — حتى ${DateFormat('yyyy/MM/dd').format(aging.generatedAt)}';

    final buckets = <List<String>>[
      const ['الشريحة الزمنية', 'الفواتير', 'المبلغ'],
    ];
    for (final cur in aging.currencies) {
      for (final b in AgingBucket.values) {
        final amounts = aging.amountsForBucket(b);
        final v = amounts[cur];
        if (v == null || v <= 0) continue;
        final suffix = cur.isEmpty ? '' : ' $cur';
        buckets.add([
          b.label,
          '${aging.entries.where((e) => e.bucket == b && e.currency == cur).fold(0, (s, e) => s + e.docsCount)}',
          '${fmtMoney(v)}$suffix',
        ]);
      }
    }

    final details = <List<String>>[
      const ['الفاتورة', 'العميل', 'التاريخ', 'العمر', 'المتبقي'],
    ];
    for (final d in aging.docs.take(25)) {
      details.add([
        d.doc.docNumber,
        d.doc.clientName.trim().isEmpty ? '—' : d.doc.clientName.trim(),
        fmtDate(d.doc.dateIso),
        '${d.ageDays} يوم',
        '${fmtMoney(d.remaining)}${d.doc.currencySuffix}',
      ]);
    }

    return _wrap(
      'تقرير أعمار الديون',
      subtitle,
      [
        _sectionTitle('توزيع المستحقات حسب التأخير', await _bold()),
        _table(
          buckets,
          regular: await _regular(),
          bold: await _bold(),
          options: options,
        ),
        pw.SizedBox(height: 14),
        if (aging.docs.isNotEmpty) ...[
          _sectionTitle('أقدم الفواتير غير المسددة (حتى 25)', await _bold()),
          _table(
            details,
            regular: await _regular(),
            bold: await _bold(),
            widths: const {
              0: pw.FlexColumnWidth(1.1),
              1: pw.FlexColumnWidth(2),
              2: pw.FlexColumnWidth(1.1),
              3: pw.FlexColumnWidth(0.9),
              4: pw.FlexColumnWidth(1.3),
            },
            options: options,
          ),
        ] else
          _emptyBox('لا توجد فواتير غير مسددة — كل الفواتير مسددة بالكامل.'),
      ],
      org: org,
      options: options,
    );
  }

  // ---------- 2) كشف حساب عميل ----------

  /// توليد كشف حساب عميل PDF.
  static Future<Uint8List> buildStatement(
    CustomerStatement st, {
    OrgInfo org = const OrgInfo(),
    PdfTemplateOptions options = PdfTemplateOptions.defaults,
  }) async {
    final regular = await _regular();
    final bold = await _bold();
    final subtitle = st.customerName.isEmpty
        ? 'حتى ${DateFormat('yyyy/MM/dd').format(st.generatedAt)}'
        : 'العميل: ${st.customerName} — حتى ${DateFormat('yyyy/MM/dd').format(st.generatedAt)}';

    final rows = <List<String>>[
      const ['التاريخ', 'البيان', 'مدين', 'دائن', 'الرصيد'],
    ];
    for (final line in st.lines) {
      final suffix = st.currency.isEmpty ? '' : ' ${st.currency}';
      final isDebit = line.direction == 'debit';
      final desc = isDebit
          ? 'فاتورة ${line.doc.docNumber}'
          : 'دفعة على ${line.doc.docNumber}'
                '${line.payment?.method.label ?? ''}';
      rows.add([
        fmtDate(
          isDebit
              ? line.doc.dateIso
              : (line.payment?.dateIso ?? line.doc.dateIso),
        ),
        desc,
        isDebit ? fmtMoney(line.amount) : '',
        isDebit ? '' : fmtMoney(line.amount),
        '${fmtMoney(line.balanceAfter)}$suffix',
      ]);
    }

    return _wrap(
      'كشف حساب عميل',
      subtitle,
      [
        _sectionTitle('الملخص', bold),
        pw.Row(
          children: [
            _summaryBox(
              'إجمالي الفواتير',
              fmtMoney(st.totalBilled),
              regular,
              bold,
            ),
            pw.SizedBox(width: 8),
            _summaryBox(
              'إجمالي الدفعات',
              fmtMoney(st.totalPaid),
              regular,
              bold,
            ),
            pw.SizedBox(width: 8),
            _summaryBox(
              'الرصيد الختامي',
              fmtMoney(st.closingBalance),
              regular,
              bold,
              emphasized: true,
              options: options,
            ),
          ],
        ),
        pw.SizedBox(height: 14),
        if (st.lines.isEmpty)
          _emptyBox('لا توجد حركات على هذا الحساب بعد.')
        else ...[
          _sectionTitle('الحركات الزمنية مع الرصيد المتراكم', bold),
          _table(
            rows,
            regular: regular,
            bold: bold,
            widths: const {
              0: pw.FlexColumnWidth(1.1),
              1: pw.FlexColumnWidth(2.2),
              2: pw.FlexColumnWidth(1.2),
              3: pw.FlexColumnWidth(1.2),
              4: pw.FlexColumnWidth(1.4),
            },
            options: options,
          ),
          pw.SizedBox(height: 14),
          pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Row(
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.center,
                    children: [
                      pw.Container(
                        width: double.infinity,
                        height: 28,
                        decoration: const pw.BoxDecoration(
                          border: pw.Border(
                            bottom: pw.BorderSide(color: _border, width: 0.8),
                          ),
                        ),
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text(
                        'توقيع العميل',
                        style: pw.TextStyle(
                          font: regular,
                          fontSize: 9.5,
                          color: _greyText,
                        ),
                      ),
                    ],
                  ),
                ),
                pw.SizedBox(width: 40),
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.center,
                    children: [
                      pw.Container(
                        width: double.infinity,
                        height: 28,
                        decoration: const pw.BoxDecoration(
                          border: pw.Border(
                            bottom: pw.BorderSide(color: _border, width: 0.8),
                          ),
                        ),
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text(
                        'توقيع المؤسسة',
                        style: pw.TextStyle(
                          font: regular,
                          fontSize: 9.5,
                          color: _greyText,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
      org: org,
      options: options,
    );
  }

  // ---------- 3) ملخص فترة ----------

  /// توليد ملخص فترة محاسبية PDF.
  static Future<Uint8List> buildPeriodReport(
    PeriodReport report, {
    OrgInfo org = const OrgInfo(),
    PdfTemplateOptions options = PdfTemplateOptions.defaults,
  }) async {
    final regular = await _regular();
    final bold = await _bold();
    final subtitle =
        '${report.range.label}: ${DateFormat('yyyy/MM/dd').format(report.from)} — ${DateFormat('yyyy/MM/dd').format(report.to)}';

    final body = <pw.Widget>[];
    for (final cur in report.currencies) {
      final s = report.statsByCurrency[cur]!;
      final suffix = cur.isEmpty ? '' : ' $cur';
      body.add(
        _sectionTitle(cur.isEmpty ? 'بدون عملة محددة' : 'العملة: $cur', bold),
      );
      body.add(
        pw.Row(
          children: [
            _summaryBox('الفواتير', '${s.invoicesCount}', regular, bold),
            pw.SizedBox(width: 8),
            _summaryBox(
              'متوسط الفاتورة',
              '${fmtMoney(s.avgInvoice)}$suffix',
              regular,
              bold,
            ),
            pw.SizedBox(width: 8),
            _summaryBox(
              'نسبة التحصيل',
              '${(s.collectionRate * 100).round()}%',
              regular,
              bold,
              emphasized: true,
              options: options,
            ),
          ],
        ),
      );
      body.add(pw.SizedBox(height: 10));
      final rows = <List<String>>[
        const ['البند', 'القيمة'],
      ];
      rows.add(['الإيراد', '${fmtMoney(s.revenue)}$suffix']);
      rows.add(['المحصّل', '${fmtMoney(s.collected)}$suffix']);
      rows.add(['المتبقي', '${fmtMoney(s.outstanding)}$suffix']);
      rows.add(['ضريبة القيمة المضافة', '${fmtMoney(s.vatCollected)}$suffix']);
      rows.add(['الخصومات الممنوحة', '${fmtMoney(s.discounts)}$suffix']);
      if (s.quotationsCount > 0) {
        rows.add([
          'عروض الأسعار (${s.quotationsCount})',
          '${fmtMoney(s.quotationsValue)}$suffix',
        ]);
      }
      s.paymentsByMethod.forEach((method, amount) {
        rows.add(['تحصيل ${method.label}', '${fmtMoney(amount)}$suffix']);
      });
      body.add(_table(rows, regular: regular, bold: bold, options: options));
      body.add(pw.SizedBox(height: 14));
    }
    if (body.isEmpty) {
      body.add(_emptyBox('لا توجد بيانات في هذه الفترة.'));
    }

    return _wrap(
      'ملخص الفترة المحاسبية',
      subtitle,
      body,
      org: org,
      options: options,
    );
  }

  /// إنشاء سند يومي من لقطة محفوظة أو مسودة؛ لا يقرأ سجلات مالية عند التصدير.
  static Future<Uint8List> buildDailyReport(
    DailyReport report, {
    OrgInfo org = const OrgInfo(),
    PdfTemplateOptions options = PdfTemplateOptions.defaults,
  }) async {
    final dateParts = report.reportDateIso
        .split('-')
        .map(int.tryParse)
        .toList();
    final reportDate =
        dateParts.length == 3 && dateParts.every((e) => e != null)
        ? DateTime(dateParts[0]!, dateParts[1]!, dateParts[2]!)
        : DateTime.now();
    final yesterday = reportDate.subtract(const Duration(days: 1));
    String dayText(DateTime date) => DateFormat('yyyy/MM/dd').format(date);
    final suffix = report.currency.trim().isEmpty
        ? ''
        : ' ${report.currency.trim()}';
    String money(int minor) =>
        '${formatMinorAmount(minor, report.currencyDecimals)}$suffix';

    // لون فاتورة البترولي ثابت لهذا السند فقط؛ لا يغيّر إعدادات القوالب.
    final dailyOptions = PdfTemplateOptions(
      template: options.template,
      paperSize: options.paperSize,
      headerColorInt: 0xFF0F766E,
      secondaryColorInt: options.secondaryColorInt,
      a4MarginMm: options.a4MarginMm,
      thermalMarginMm: options.thermalMarginMm,
      fontScale: options.fontScale,
      logoBytes: options.logoBytes,
      showUnitColumn: options.showUnitColumn,
      showWholesaleColumns: options.showWholesaleColumns,
      showNotesColumn: options.showNotesColumn,
      showPaymentsTable: options.showPaymentsTable,
      hideEmptyColumns: options.hideEmptyColumns,
      showSignatures: options.showSignatures,
      showQr: options.showQr,
    );
    final normalizedTimeZone = StoreTimeZone.normalize(report.timeZoneId);
    final timezone = normalizedTimeZone == StoreTimeZone.systemId
        ? (report.timezoneLabel.trim().isEmpty
              ? 'توقيت الجهاز'
              : report.timezoneLabel.trim())
        : StoreTimeZone.reportLabel(
            normalizedTimeZone,
            reportDate,
          ).replaceAll(' (', ' · ').replaceAll(')', '');
    final subtitle = [
      if (report.storeName.trim().isNotEmpty) report.storeName.trim(),
      'التاريخ ${dayText(reportDate)}',
      'العملة ${report.currency.trim()}',
      timezone,
    ].join(' • ');
    final (regular, bold) = await PdfService.loadFonts();

    final salesRows = <List<String>>[
      const ['البند', 'التاريخ', 'مصدر المبلغ', 'المبلغ'],
      [
        'مبيعات الأمس',
        dayText(yesterday),
        report.yesterdaySales.sourceSummary,
        money(report.yesterdaySales.amountMinor),
      ],
      [
        'مبيعات اليوم',
        dayText(reportDate),
        report.todaySales.sourceSummary,
        money(report.todaySales.amountMinor),
      ],
    ];
    final expenseRows = <List<String>>[
      const ['وصف المصروف', 'مصدر المبلغ', 'المبلغ'],
      if (report.expenses.isEmpty)
        ['لا توجد مصروفات', '—', money(0)]
      else
        for (final item in report.expenses)
          [item.description, item.sourceLabel, money(item.amountMinor)],
      ['إجمالي المصروفات', '—', money(report.expensesTotalMinor)],
    ];
    final body = <pw.Widget>[
      pw.SizedBox(height: 8),
      _sectionTitle('المبيعات', bold),
      _table(
        salesRows,
        regular: regular,
        bold: bold,
        widths: {
          0: const pw.FlexColumnWidth(1.05),
          1: const pw.FlexColumnWidth(0.9),
          2: const pw.FlexColumnWidth(1.7),
          3: const pw.FlexColumnWidth(0.9),
        },
        options: dailyOptions,
      ),
      pw.SizedBox(height: 8),
      pw.Container(
        width: double.infinity,
        padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: pw.BoxDecoration(
          color: _boxBg,
          border: pw.Border.all(color: dailyOptions.headerColor, width: 0.8),
          borderRadius: pw.BorderRadius.circular(8),
        ),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'إجمالي المبيعات',
              style: pw.TextStyle(
                font: bold,
                fontSize: 11 * dailyOptions.fontScale,
                color: _dark,
              ),
            ),
            pw.Text(
              money(report.salesTotalMinor),
              textDirection: pw.TextDirection.ltr,
              style: pw.TextStyle(
                font: bold,
                fontSize: 12 * dailyOptions.fontScale,
                color: _dark,
              ),
            ),
          ],
        ),
      ),
      pw.SizedBox(height: 14),
      _sectionTitle('المصروفات', bold),
      _table(
        expenseRows,
        regular: regular,
        bold: bold,
        widths: {
          0: const pw.FlexColumnWidth(1.5),
          1: const pw.FlexColumnWidth(1.5),
          2: const pw.FlexColumnWidth(0.9),
        },
        options: dailyOptions,
      ),
      pw.SizedBox(height: 14),
      pw.Container(
        width: double.infinity,
        padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: pw.BoxDecoration(
          color: const PdfColor.fromInt(0xFFE4FFF3),
          border: pw.Border.all(color: dailyOptions.headerColor, width: 1),
          borderRadius: pw.BorderRadius.circular(8),
        ),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              report.isDeficit ? 'العجز' : 'المتبقي',
              style: pw.TextStyle(
                font: bold,
                fontSize: 12 * dailyOptions.fontScale,
                color: _dark,
              ),
            ),
            pw.Text(
              money(report.remainingMinor),
              textDirection: pw.TextDirection.ltr,
              style: pw.TextStyle(
                font: bold,
                fontSize: 15 * dailyOptions.fontScale,
                color: report.isDeficit
                    ? const PdfColor.fromInt(0xFFB91C1C)
                    : _dark,
              ),
            ),
          ],
        ),
      ),
    ];

    return _wrap(
      'سند تقرير يومي',
      subtitle,
      body,
      org: org,
      options: dailyOptions,
    );
  }

  static Future<pw.Font> _regular() async => (await PdfService.loadFonts()).$1;
  static Future<pw.Font> _bold() async => (await PdfService.loadFonts()).$2;

  /// صندوق ملخص صغير.
  static pw.Widget _summaryBox(
    String label,
    String value,
    pw.Font regular,
    pw.Font bold, {
    bool emphasized = false,
    PdfTemplateOptions options = PdfTemplateOptions.defaults,
  }) {
    return pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: pw.BoxDecoration(
          color: emphasized ? _accentBg : _boxBg,
          border: pw.Border.all(
            color: emphasized ? options.headerColor : _border,
            width: emphasized ? 1.2 : 0.6,
          ),
          borderRadius: pw.BorderRadius.circular(8),
        ),
        child: pw.Column(
          children: [
            pw.Text(
              label,
              style: pw.TextStyle(
                font: regular,
                fontSize: 8.5 * options.fontScale,
                color: _greyText,
              ),
            ),
            pw.SizedBox(height: 3),
            pw.Text(
              value,
              style: pw.TextStyle(
                font: bold,
                fontSize: (emphasized ? 13 : 12) * options.fontScale,
                color: emphasized ? _dark : PdfColors.black,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// صندوق فارغ بديل.
  static pw.Widget _emptyBox(String text) {
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.all(14),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: _border, width: 0.6),
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: pw.Text(
        text,
        textAlign: pw.TextAlign.center,
        style: const pw.TextStyle(fontSize: 10),
      ),
    );
  }
}
