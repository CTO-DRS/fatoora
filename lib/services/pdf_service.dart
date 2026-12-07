import '../branding.dart';
import 'pdf_signature.dart';
import 'dart:typed_data';

import 'package:barcode/barcode.dart' as bc;
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../accounting/zatca_tlv.dart';
import '../models/invoice.dart';
import '../models/invoice_item.dart';
import '../models/payment.dart';
import '../services/settings_provider.dart';
import '../services/signature_service.dart';
import '../utils/app_fonts.dart';
import '../utils/formatters.dart';

/// خيارات توليد PDF: القالب والألوان وإظهار الأعمدة.
class PdfTemplateOptions {
  const PdfTemplateOptions({
    this.template = PdfTemplate.classic,
    this.paperSize = PdfPaperSize.a4,
    this.headerColorInt = 0xFF059669,
    this.secondaryColorInt = 0xFFB7791F,
    this.a4MarginMm = 10.6,
    this.thermalMarginMm = 3.5,
    this.fontScale = 1.0,
    this.logoBytes,
    this.showUnitColumn = true,
    this.showWholesaleColumns = true,
    this.showNotesColumn = true,
    this.showPaymentsTable = true,
    this.hideEmptyColumns = true,
    this.showSignatures = true,
    this.showQr = true,
  });

  /// القالب: كلاسيكي / عصري / مختصر.
  final PdfTemplate template;

  /// A4 أو عرض إيصال حراري؛ لا يحدد نوع اتصال الطابعة.
  final PdfPaperSize paperSize;

  /// لون الترويسة (مطابق لألوان الشعار إن رغب المستخدم).
  final int headerColorInt;
  final int secondaryColorInt;
  final double a4MarginMm;
  final double thermalMarginMm;
  final double fontScale;
  final Uint8List? logoBytes;

  /// فصل عمود الوحدة عن الكمية.
  final bool showUnitColumn;

  /// إظهار أعمدة الجملة عند توفر بياناتها.
  final bool showWholesaleColumns;

  final bool showNotesColumn;
  final bool showPaymentsTable;

  /// إخفاء الأعمدة الفارغة تلقائياً (المرجع/الكود/الجملة إن لم تُدخل).
  final bool hideEmptyColumns;

  final bool showSignatures;
  final bool showQr;

  PdfColor get headerColor => PdfColor.fromInt(headerColorInt | 0xFF000000);
  PdfColor get secondaryColor =>
      PdfColor.fromInt(secondaryColorInt | 0xFF000000);

  /// الخيارات الافتراضية (متوافقة مع الاستدعاءات القديمة).
  static const PdfTemplateOptions defaults = PdfTemplateOptions();
}

/// توليد ملف PDF احترافي منسق يدعم اللغة العربية بشكل سليم:
/// اتجاه RTL كامل، خط Amiri مضمّن (تشكيل حروف عربي صحيح)،
/// ترويسة ببيانات المؤسسة، جدول أصناف منسق، وصفوف السداد والإجماليات.
class PdfService {
  PdfService._();

  static const PdfColor _primary = PdfColor.fromInt(0xFF059669);
  static const PdfColor _dark = PdfColor.fromInt(0xFF064E3B);
  static const PdfColor _gold = PdfColor.fromInt(0xFFB7791F);
  static const PdfColor _greyText = PdfColor.fromInt(0xFF64748B);
  static const PdfColor _zebra = PdfColor.fromInt(0xFFF3F7F5);
  static const PdfColor _border = PdfColor.fromInt(0xFFCBD5D1);
  static const PdfColor _totalBg = PdfColor.fromInt(0xFFD1FAE5);
  static const PdfColor _boxBg = PdfColor.fromInt(0xFFF8FAF9);

  // تخزين مؤقت لخطوط PDF حتى لا يُقرأ الأصل (asset) عند كل توليد،
  // فيصبح توليد المعاينات المتكررة أسرع بكثير.
  static pw.Font? _cachedRegular;
  static pw.Font? _cachedBold;

  /// تحميل خطوط PDF المضمنة مع تخزين مؤقت مشترك بين الخدمات
  /// (خدمة المستندات وخدمة تقرير الذكاء الأسبوعي).
  static Future<(pw.Font, pw.Font)> loadFonts() async {
    if (_cachedRegular != null && _cachedBold != null) {
      await PdfSeal.ensureLoaded();
      await PdfOwnerMarks.ensureLoaded();
      return (_cachedRegular!, _cachedBold!);
    }
    _cachedRegular = pw.Font.ttf(
      await rootBundle.load('assets/fonts/${AppFonts.pdfRegularFile}'),
    );
    _cachedBold = pw.Font.ttf(
      await rootBundle.load('assets/fonts/${AppFonts.pdfBoldFile}'),
    );
    await PdfSeal.ensureLoaded();
    await PdfOwnerMarks.ensureLoaded();
    return (_cachedRegular!, _cachedBold!);
  }

  static Future<(pw.Font, pw.Font)> _loadFonts() => loadFonts();

  /// مقاس الصفحة المستخدمة في المعاينة والطباعة.
  /// تُحسب للفاتورة الحرارية مساحة طولية متناسبة مع محتواها، مع حد أعلى
  /// حتى تبقى المستندات الطويلة قابلة للتقسيم إلى صفحات بواسطة MultiPage.
  static PdfPageFormat pageFormatFor(
    PdfPaperSize size, {
    InvoiceDoc? doc,
    OrgInfo org = const OrgInfo(),
    PdfTemplateOptions options = PdfTemplateOptions.defaults,
  }) {
    if (!size.isThermal) return PdfPageFormat.a4;

    final charsPerLine = size == PdfPaperSize.thermal58mm ? 23 : 34;
    int lines(String text) =>
        text.trim().isEmpty ? 0 : (text.trim().length / charsPerLine).ceil();
    final marginMm = options.thermalMarginMm.clamp(1.0, 8.0).toDouble();
    var heightMm = 110.0 + marginMm * 2;
    heightMm += lines(org.name) * 4.5;
    heightMm += lines(org.phone) * 4;
    heightMm += lines(org.address) * 4;
    heightMm += lines(org.vatNumber) * 4;
    if (options.logoBytes != null) heightMm += 22;
    if (doc != null) {
      heightMm += lines(doc.clientName) * 4.5;
      heightMm += lines(doc.notes) * 4.5;
      for (final item in doc.items.where((item) => !item.isEmpty)) {
        heightMm += 12 + lines(item.type) * 4.5 + lines(item.notes) * 4;
        if (item.code.trim().isNotEmpty || item.reference.trim().isNotEmpty) {
          heightMm += 4;
        }
      }
      if (options.showPaymentsTable) {
        for (final payment in doc.payments) {
          heightMm += 9 + lines(payment.note) * 4;
        }
      }
      if (options.showQr)
        heightMm += size == PdfPaperSize.thermal58mm ? 31 : 37;
      if (options.showSignatures && doc.docType == DocType.invoice) {
        heightMm += 20;
      }
      if (doc.hasChargesBreakdown) heightMm += 16;
      if (doc.paymentTracked) heightMm += 14;
    }
    final boundedHeightMm = heightMm.clamp(120.0, 4800.0).toDouble();
    return PdfPageFormat(
      size.widthMm * PdfPageFormat.mm,
      boundedHeightMm * PdfPageFormat.mm,
    );
  }

  /// استخراج عدد صفحات ملف PDF المولّد (يقرأ بنية /Type /Pages /Count).
  /// يُستخدم في شاشة المعاينة لتخطي مشكلة معرفة عدد الصفحات دون رسمها.
  static int extractPageCount(Uint8List bytes) {
    try {
      // نقرأ البنية كنص ثنائي آمن (latin1 يمرر البايتات كما هي).
      final s = String.fromCharCodes(bytes);
      // كائن الصفحات الجذر: /Type /Pages ثم /Count N قبل /Kids.
      final re = RegExp(r'/Type\s*/Pages[^>]{0,400}?/Count\s+(\d+)');
      final m = re.firstMatch(s);
      if (m != null) {
        final v = int.tryParse(m.group(1)!);
        if (v != null && v > 0) return v;
      }
      // محاولة ثانية: أول /Count في الملف (الصفحات الجذر عادة أولها).
      final m2 = RegExp(r'/Count\s+(\d+)').firstMatch(s);
      if (m2 != null) {
        final v = int.tryParse(m2.group(1)!);
        if (v != null && v > 0) return v;
      }
    } catch (_) {
      // تجاهل — القيمة الافتراضية أدناه.
    }
    return 1;
  }

  /// اسم ملف PDF المقترح للمستند.
  static String fileName(InvoiceDoc doc) {
    final date = DateFormat('yyyy-MM-dd').format(doc.date);
    final name = sanitizeFileName(
      '${doc.docType.label} ${doc.docNumber} $date',
    );
    return '$name.pdf';
  }

  /// توليد بايتات ملف PDF للمستند.
  ///
  /// [org] بيانات المؤسسة التي تظهر في ترويسة كل صفحة
  /// (تُترك فارغة لاستخدام الترويسة العامة للتطبيق).
  static Future<Uint8List> buildPdf(
    InvoiceDoc rawDoc, {
    OrgInfo org = const OrgInfo(),
    PdfTemplateOptions options = PdfTemplateOptions.defaults,
  }) async {
    final doc = _cleanCopy(rawDoc);
    final (regular, bold) = await _loadFonts();
    // صورة توقيع العميل إن وُجدت في المسار النسبي — أي فشل تحميل أو
    // فشل فك ترميز الصورة يعود بلا صورة ويُرسم السطر المخطوط كالعادة،
    // ولا يكسر توليد الملف أبداً (الملف التالف لا يوقف الفاتورة).
    final pw.MemoryImage? customerSignatureImage =
        doc.customerSignature.trim().isEmpty
        ? null
        : await SignatureService.loadBytes(
            doc.customerSignature,
          ).then((bytes) => bytes == null ? null : _tryDecodeSignature(bytes));
    final items = doc.items;
    // إخفاء الأعمدة الفارغة تلقائياً حسب البيانات الفعلية.
    final anyRef = items.any((e) => e.reference.trim().isNotEmpty);
    final anyCode = items.any((e) => e.code.trim().isNotEmpty);
    final anyUnit = items.any((e) => e.unit.trim().isNotEmpty);
    final anyWholesale = items.any((e) => e.hasWholesaleData);
    final anyNotes = items.any((e) => e.notes.trim().isNotEmpty);
    final anyRetail = items.any(
      (e) => e.retailPrice != null && e.retailPrice! > 0,
    );
    final compact = options.template == PdfTemplate.compact;

    final colCfg = _ColumnConfig(
      accent: options.headerColor,
      notes: options.showNotesColumn && anyNotes && !compact,
      total: true,
      wholesale: options.showWholesaleColumns && anyWholesale,
      retail: options.showWholesaleColumns && anyRetail,
      price: true,
      unit: options.showUnitColumn && anyUnit,
      qty: true,
      description: true,
      reference: anyRef && !compact,
      code: anyCode,
      index: true,
    );

    final thermal = options.paperSize.isThermal;
    final pdf = pw.Document();
    pdf.addPage(
      pw.MultiPage(
        pageFormat: pageFormatFor(
          options.paperSize,
          doc: doc,
          org: org,
          options: options,
        ),
        margin: pw.EdgeInsets.all(
          (thermal
                  ? options.thermalMarginMm.clamp(1.0, 8.0).toDouble()
                  : options.a4MarginMm.clamp(3.0, 24.0).toDouble()) *
              PdfPageFormat.mm,
        ),
        textDirection: pw.TextDirection.rtl,
        header: thermal
            ? null
            : (ctx) => _pageHeader(ctx, regular, bold, org, options, compact),
        footer: thermal ? null : (ctx) => _pageFooter(ctx, regular, options),
        build: (ctx) => thermal
            ? _thermalReceipt(doc, org, regular, bold, options)
            : [
                _titleBlock(doc, regular, bold, org, options, compact),
                pw.SizedBox(height: compact ? 6 : 10),
                _metaBlock(doc, regular, bold, options),
                pw.SizedBox(height: compact ? 8 : 14),
                // رأس القسم والجدول عنصران منفصلان حتى يتمكن الجدول
                // من الانقسام عبر الصفحات مع تكرار صف الرأس.
                if (!compact) _itemsHeading(bold, options),
                if (items.isEmpty)
                  _emptyItemsBox(regular, options)
                else
                  _itemsTable(doc, items, regular, bold, colCfg, options),
                pw.SizedBox(height: compact ? 8 : 14),
                _totalsBlock(doc, regular, bold, colCfg.accent, options),
                if (options.showPaymentsTable && doc.payments.isNotEmpty) ...[
                  pw.SizedBox(height: compact ? 8 : 14),
                  _paymentsSection(
                    doc,
                    regular,
                    bold,
                    options.secondaryColor,
                    options,
                  ),
                ],
                if (options.showSignatures &&
                    doc.docType == DocType.invoice) ...[
                  pw.SizedBox(height: 26),
                  _signatureBlock(regular, options, customerSignatureImage),
                ],
              ],
      ),
    );
    return pdf.save();
  }

  /// محاولة فك ترميز صورة التوقيع — صورة تالفة تعود null بلا استثناء.
  static pw.MemoryImage? _tryDecodeSignature(Uint8List bytes) {
    try {
      return pw.MemoryImage(bytes);
    } catch (_) {
      return null;
    }
  }

  /// نسخة نظيفة من المستند بدون السطور الفارغة
  /// (مع نقل كل بيانات الرأس الجديدة والقديمة).
  static InvoiceDoc _cleanCopy(InvoiceDoc doc) => InvoiceDoc(
    id: doc.id,
    docNumber: doc.docNumber,
    docType: doc.docType,
    dateIso: doc.dateIso,
    clientName: doc.clientName,
    currency: doc.currency,
    notes: doc.notes,
    paidAmount: doc.paidAmount,
    vatRate: doc.vatRate,
    discount: doc.discount,
    refNumber: doc.refNumber,
    isDraft: doc.isDraft,
    docStatus: doc.docStatus,
    sourceDocId: doc.sourceDocId,
    dueDateIso: doc.dueDateIso,
    customerSignature: doc.customerSignature,
    createdAtIso: doc.createdAtIso,
    updatedAtIso: doc.updatedAtIso,
    items: doc.items.where((e) => !e.isEmpty).toList(),
    payments: [for (final p in doc.payments) p.clone()],
  );

  /// إعداد أعمدة الجدول المفعّلة (ترتيب من اليسار إلى اليمين للعرض RTL).
  static List<_ColSpec> columnSpecs(_ColumnConfig cfg) => cfg.specs;

  static pw.Widget _rtl(pw.Widget child) =>
      pw.Directionality(textDirection: pw.TextDirection.rtl, child: child);

  static double _scaledFontSize(double size, PdfTemplateOptions options) =>
      size * options.fontScale.clamp(0.8, 1.4).toDouble();

  static pw.MemoryImage? _logoImage(PdfTemplateOptions options) {
    final bytes = options.logoBytes;
    if (bytes == null || bytes.isEmpty) return null;
    try {
      return pw.MemoryImage(bytes);
    } catch (_) {
      return null;
    }
  }

  /// تخطيط عمودي ضيق للإيصالات؛ لا يستخدم جدول A4 العريض.
  static List<pw.Widget> _thermalReceipt(
    InvoiceDoc doc,
    OrgInfo org,
    pw.Font regular,
    pw.Font bold,
    PdfTemplateOptions options,
  ) {
    final accent = options.headerColor;
    final currency = doc.currencySuffix;
    final items = doc.items.where((item) => !item.isEmpty).toList();

    pw.Widget rule() => pw.Container(
      height: 0.7,
      margin: const pw.EdgeInsets.symmetric(vertical: 3),
      color: accent,
    );

    pw.Widget centered(String text, {bool strong = false, double size = 8.5}) =>
        pw.Text(
          text,
          textAlign: pw.TextAlign.center,
          style: pw.TextStyle(
            font: strong ? bold : regular,
            fontSize: _scaledFontSize(size, options),
            color: strong ? _dark : PdfColors.black,
          ),
        );

    pw.Widget amountRow(String label, String value, {bool strong = false}) =>
        _rtl(
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Text(
                  label,
                  style: pw.TextStyle(
                    font: strong ? bold : regular,
                    fontSize: _scaledFontSize(strong ? 9.5 : 8.5, options),
                  ),
                ),
              ),
              pw.SizedBox(width: 5),
              pw.Text(
                value,
                textAlign: pw.TextAlign.left,
                style: pw.TextStyle(
                  font: strong ? bold : regular,
                  fontSize: _scaledFontSize(strong ? 9.5 : 8.5, options),
                  color: strong ? _dark : PdfColors.black,
                ),
              ),
            ],
          ),
        );

    final widgets = <pw.Widget>[
      if (_logoImage(options) case final logo?)
        pw.Center(
          child: pw.Container(
            width:
                (options.paperSize == PdfPaperSize.thermal58mm ? 18 : 22) *
                PdfPageFormat.mm,
            height:
                (options.paperSize == PdfPaperSize.thermal58mm ? 18 : 22) *
                PdfPageFormat.mm,
            margin: const pw.EdgeInsets.only(bottom: 3),
            child: pw.Image(logo, fit: pw.BoxFit.contain),
          ),
        ),
      centered(
        org.name.trim().isEmpty ? 'فاتورة' : org.name.trim(),
        strong: true,
        size: 11,
      ),
      if (org.phone.trim().isNotEmpty) centered('هاتف: ${org.phone.trim()}'),
      if (org.address.trim().isNotEmpty) centered(org.address.trim()),
      if (org.email.trim().isNotEmpty) centered('البريد: ${org.email.trim()}'),
      if (org.website.trim().isNotEmpty) centered(org.website.trim()),
      if (org.vatNumber.trim().isNotEmpty)
        centered('الرقم الضريبي: ${org.vatNumber.trim()}'),
      pw.SizedBox(height: 4),
      rule(),
      centered(doc.docType.label, strong: true, size: 10),
      centered('رقم المستند: ${doc.docNumber}', strong: true, size: 9),
      centered('التاريخ: ${fmtDate(doc.dateIso)}'),
      if (doc.dueDateIso != null && doc.dueDateIso!.isNotEmpty)
        centered('الاستحقاق: ${fmtDate(doc.dueDateIso!)}'),
      if (doc.clientName.trim().isNotEmpty) ...[
        pw.SizedBox(height: 3),
        _rtl(
          pw.Text(
            'العميل / المورد: ${doc.clientName.trim()}',
            textAlign: pw.TextAlign.right,
            style: pw.TextStyle(
              font: regular,
              fontSize: _scaledFontSize(8.5, options),
            ),
          ),
        ),
      ],
      if (doc.notes.trim().isNotEmpty) ...[
        pw.SizedBox(height: 2),
        _rtl(
          pw.Text(
            'ملاحظة: ${doc.notes.trim()}',
            textAlign: pw.TextAlign.right,
            style: pw.TextStyle(
              font: regular,
              fontSize: _scaledFontSize(8, options),
            ),
          ),
        ),
      ],
      rule(),
      centered('الأصناف', strong: true, size: 9),
      pw.SizedBox(height: 2),
    ];

    if (items.isEmpty) {
      widgets.add(centered('لا توجد أصناف مسجلة.'));
    } else {
      for (var index = 0; index < items.length; index++) {
        final item = items[index];
        final qty = item.quantity == null ? '—' : fmtQty(item.quantity);
        final unit = item.unit.trim().isEmpty ? '' : ' ${item.unit.trim()}';
        final price = item.unitPrice == null ? '—' : fmtMoney(item.unitPrice!);
        final total = item.hasWholesaleData
            ? item.wholesaleTotal
            : item.lineTotal;
        widgets.add(
          pw.Container(
            width: double.infinity,
            margin: const pw.EdgeInsets.only(bottom: 3),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                _rtl(
                  pw.Text(
                    '${index + 1}. ${item.type.trim().isEmpty ? 'صنف' : item.type.trim()}',
                    textAlign: pw.TextAlign.right,
                    style: pw.TextStyle(
                      font: bold,
                      fontSize: _scaledFontSize(8.5, options),
                    ),
                  ),
                ),
                _rtl(
                  pw.Row(
                    children: [
                      pw.Expanded(
                        child: pw.Text(
                          '$qty$unit × $price',
                          style: pw.TextStyle(
                            font: regular,
                            fontSize: _scaledFontSize(7.8, options),
                          ),
                        ),
                      ),
                      pw.Text(
                        '${fmtMoney(total)}$currency',
                        style: pw.TextStyle(
                          font: bold,
                          fontSize: _scaledFontSize(8.2, options),
                        ),
                      ),
                    ],
                  ),
                ),
                if (item.code.trim().isNotEmpty)
                  _rtl(
                    pw.Text(
                      'الكود: ${item.code.trim()}',
                      style: pw.TextStyle(
                        font: regular,
                        fontSize: _scaledFontSize(7.5, options),
                      ),
                    ),
                  ),
                if (item.reference.trim().isNotEmpty)
                  _rtl(
                    pw.Text(
                      'المرجع: ${item.reference.trim()}',
                      style: pw.TextStyle(
                        font: regular,
                        fontSize: _scaledFontSize(7.5, options),
                      ),
                    ),
                  ),
                if (options.showNotesColumn && item.notes.trim().isNotEmpty)
                  _rtl(
                    pw.Text(
                      'ملاحظة: ${item.notes.trim()}',
                      style: pw.TextStyle(
                        font: regular,
                        fontSize: _scaledFontSize(7.5, options),
                      ),
                    ),
                  ),
                if (index < items.length - 1) rule(),
              ],
            ),
          ),
        );
      }
    }

    widgets.addAll([
      rule(),
      amountRow('عدد الأصناف', fmtInt(doc.itemsCount)),
      amountRow('إجمالي الكمية', fmtQty(doc.totalQuantity)),
      if (doc.hasChargesBreakdown) ...[
        amountRow(
          'الإجمالي قبل الخصم',
          '${fmtMoney(doc.totalAmount)}$currency',
        ),
        amountRow('الخصم', '-${fmtMoney(doc.discountAmount)}$currency'),
        amountRow(
          'الضريبة (${plainNum(doc.vatRate)}%)',
          '${fmtMoney(doc.vatAmount)}$currency',
        ),
      ],
      pw.SizedBox(height: 2),
      amountRow(
        'الإجمالي النهائي',
        '${fmtMoney(doc.grandTotal)}$currency',
        strong: true,
      ),
      if (doc.paymentTracked) ...[
        amountRow('المدفوع', '${fmtMoney(doc.paidAmount)}$currency'),
        amountRow(
          'المتبقي',
          '${fmtMoney(doc.remaining)}$currency',
          strong: true,
        ),
        amountRow('حالة السداد', doc.paymentStatus.label),
      ],
      if (options.showPaymentsTable && doc.payments.isNotEmpty) ...[
        rule(),
        centered('الدفعات', strong: true),
        for (final payment in doc.payments) ...[
          amountRow(
            '${fmtDate(payment.dateIso)} — ${payment.method.label}',
            '${fmtMoney(payment.amount)}$currency',
          ),
          if (payment.note.trim().isNotEmpty)
            _rtl(
              pw.Text(
                payment.note.trim(),
                textAlign: pw.TextAlign.right,
                style: pw.TextStyle(
                  font: regular,
                  fontSize: _scaledFontSize(7.5, options),
                ),
              ),
            ),
        ],
      ],
      if (options.showQr) ...[
        rule(),
        pw.Center(
          child: pw.BarcodeWidget(
            barcode: bc.Barcode.qrCode(),
            data: qrData(doc, org),
            width:
                (options.paperSize == PdfPaperSize.thermal58mm ? 28 : 34) *
                PdfPageFormat.mm,
            height:
                (options.paperSize == PdfPaperSize.thermal58mm ? 28 : 34) *
                PdfPageFormat.mm,
            color: _dark,
          ),
        ),
        if (doc.isZatcaStamped)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 4),
            child: pw.Text(
              'رمز فاتورة إلكترونية موقّع — هيئة الزكاة والضريبة والجمارك',
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(
                font: regular,
                fontSize: _scaledFontSize(7, options),
                color: _greyText,
              ),
            ),
          ),
      ],
      if (options.showSignatures && doc.docType == DocType.invoice) ...[
        rule(),
        centered('توقيع البائع: __________________'),
        centered('توقيع المشتري: ________________'),
      ],
      rule(),
      if (PdfSeal.image != null)
        pw.Center(child: pw.Image(PdfSeal.image!, width: 40, height: 40)),
      centered(kInvoiceSignatureLine1),
      centered(kInvoiceSignatureLine2),
    ]);
    return widgets;
  }

  // ---------- الترويسة والتذييل (كل الصفحات) ----------

  static pw.Widget _pageHeader(
    pw.Context ctx,
    pw.Font regular,
    pw.Font bold,
    OrgInfo org, [
    PdfTemplateOptions options = PdfTemplateOptions.defaults,
    bool compact = false,
  ]) {
    final pw.Widget rightSide;
    if (org.isEmpty) {
      rightSide = pw.Text(
        'تطبيق فاتورة - إدارة الفواتير وجداول الجرد',
        style: pw.TextStyle(
          font: bold,
          fontSize: _scaledFontSize(9, options),
          color: _dark,
        ),
      );
    } else {
      rightSide = pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            org.name.trim(),
            style: pw.TextStyle(
              font: bold,
              fontSize: _scaledFontSize(10, options),
              color: _dark,
            ),
          ),
          if (org.phone.trim().isNotEmpty) ...[
            pw.SizedBox(height: 1),
            pw.Text(
              'هاتف: ${org.phone.trim()}',
              style: pw.TextStyle(
                font: regular,
                fontSize: _scaledFontSize(7.5, options),
                color: _greyText,
              ),
            ),
          ],
          if (org.address.trim().isNotEmpty) ...[
            pw.SizedBox(height: 1),
            pw.Text(
              org.address.trim(),
              style: pw.TextStyle(
                font: regular,
                fontSize: _scaledFontSize(7.5, options),
                color: _greyText,
              ),
            ),
          ],
          if (org.email.trim().isNotEmpty)
            pw.Text(
              'البريد: ${org.email.trim()}',
              style: pw.TextStyle(
                font: regular,
                fontSize: _scaledFontSize(7.5, options),
                color: _greyText,
              ),
            ),
          if (org.website.trim().isNotEmpty)
            pw.Text(
              org.website.trim(),
              style: pw.TextStyle(
                font: regular,
                fontSize: _scaledFontSize(7.5, options),
                color: _greyText,
              ),
            ),
        ],
      );
    }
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
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  if (_logoImage(options) case final logo?) ...[
                    pw.Container(
                      width: 34,
                      height: 34,
                      margin: const pw.EdgeInsetsDirectional.only(end: 8),
                      child: pw.Image(logo, fit: pw.BoxFit.contain),
                    ),
                  ],
                  pw.Expanded(child: rightSide),
                ],
              ),
            ),
            if (!compact) ...[
              pw.SizedBox(width: 8),
              pw.Text(
                'صفحة ${ctx.pageNumber} من ${ctx.pagesCount}',
                style: pw.TextStyle(
                  font: regular,
                  fontSize: _scaledFontSize(8.5, options),
                  color: _greyText,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static pw.Widget _pageFooter(
    pw.Context ctx,
    pw.Font regular,
    PdfTemplateOptions options,
  ) {
    return pw.Container(
      padding: const pw.EdgeInsets.only(top: 6),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: _border, width: 0.6)),
      ),
      child: _rtl(
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pdfFooterSignature(
              withMarks: ctx.pageNumber == ctx.pagesCount,
              font: regular,
              fontSize: _scaledFontSize(8, options),
              color: _greyText,
            ),
            pw.Text(
              'تاريخ الإنشاء: ${DateFormat('yyyy/MM/dd - HH:mm').format(DateTime.now())}',
              style: pw.TextStyle(
                font: regular,
                fontSize: _scaledFontSize(8, options),
                color: _greyText,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- العنوان ----------

  /// محتوى رمز QR: أولوية أولى للرمز الموقّع للمرحلة الثانية (وسوم TLV
  /// 1-9 بختم توقيع جهازي) إن كان المستند مختوماً بالفعل، ثم رمز المرحلة
  /// الأولى، ثم الملخص النصي القديم.
  static String qrData(InvoiceDoc doc, OrgInfo org) {
    if (doc.isZatcaStamped) {
      final signed = doc.zatcaQr.trim();
      if (signed.isNotEmpty) return signed;
    }
    // فاتورة بعملة الريال ورقم ضريبي صالح واسم بائع: رمز المرحلة الأولى (TLV).
    // غير ذلك يبقى الملخص النصي القديم دون تغيير.
    final vat = ZatcaTlv.normalizeDigits(org.vatNumber).trim();
    final cur = doc.currency.trim();
    final isSar = cur.isEmpty || cur == 'ر.س';
    if (doc.docType == DocType.invoice &&
        isSar &&
        ZatcaTlv.isValidVatNumber(vat) &&
        org.name.trim().isNotEmpty) {
      try {
        final raw = doc.createdAtIso;
        final created = raw == null ? null : DateTime.tryParse(raw);
        return ZatcaTlv.encodeBase64(
          sellerName: org.name,
          vatNumber: vat,
          issuedAt: created ?? doc.date,
          totalWithVat: doc.grandTotal,
          vatAmount: doc.vatAmount,
        );
      } catch (_) {
        // اسم أطول من 255 بايتاً أو خلل آخر: نعود للملخص النصي بدل الفشل.
      }
    }
    return _summaryQr(doc);
  }

  static String _summaryQr(InvoiceDoc doc) => [
    doc.docType.label,
    doc.docNumber,
    fmtDate(doc.dateIso),
    if (doc.clientName.trim().isNotEmpty) 'العميل: ${doc.clientName.trim()}',
    'الإجمالي: ${fmtMoney(doc.grandTotal)}${doc.currencySuffix}',
  ].join('\n');

  static pw.Widget _titleBlock(
    InvoiceDoc doc,
    pw.Font regular,
    pw.Font bold,
    OrgInfo org, [
    PdfTemplateOptions options = PdfTemplateOptions.defaults,
    bool compact = false,
  ]) {
    if (options.template == PdfTemplate.modern) {
      return _modernTitleBlock(doc, regular, bold, org, options);
    }
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: pw.BoxDecoration(
                  color: options.headerColor,
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Text(
                  doc.docType.label,
                  style: pw.TextStyle(
                    font: bold,
                    fontSize: _scaledFontSize(12, options),
                    color: PdfColors.white,
                  ),
                ),
              ),
              pw.SizedBox(height: 8),
              pw.Text(
                'رقم المستند: ${doc.docNumber}',
                style: pw.TextStyle(
                  font: bold,
                  fontSize: _scaledFontSize(14, options),
                ),
              ),
              pw.SizedBox(height: 3),
              pw.Text(
                'التاريخ: ${fmtDate(doc.dateIso)}',
                style: pw.TextStyle(
                  font: regular,
                  fontSize: _scaledFontSize(10, options),
                  color: _greyText,
                ),
              ),
            ],
          ),
        ),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: pw.BoxDecoration(
            color: _boxBg,
            border: pw.Border.all(color: options.headerColor, width: 1.2),
            borderRadius: pw.BorderRadius.circular(10),
          ),
          child: pw.Column(
            children: [
              if (options.showQr)
                pw.BarcodeWidget(
                  barcode: bc.Barcode.qrCode(),
                  data: qrData(doc, org),
                  width: 44,
                  height: 44,
                  color: _dark,
                ),
              if (options.showQr) pw.SizedBox(height: 4),
              pw.Text(
                'الإجمالي النهائي',
                style: pw.TextStyle(
                  font: regular,
                  fontSize: _scaledFontSize(8.5, options),
                  color: _greyText,
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                '${fmtMoney(doc.grandTotal)}${doc.currencySuffix}',
                style: pw.TextStyle(
                  font: bold,
                  fontSize: _scaledFontSize(15, options),
                  color: _dark,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static pw.Widget _modernTitleBlock(
    InvoiceDoc doc,
    pw.Font regular,
    pw.Font bold,
    OrgInfo org,
    PdfTemplateOptions options,
  ) {
    final logo = _logoImage(options);
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.all(14),
      decoration: pw.BoxDecoration(
        color: options.headerColor,
        borderRadius: pw.BorderRadius.circular(12),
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
                    org.name.trim().isEmpty ? 'فاتورة' : org.name.trim(),
                    maxLines: 1,
                    style: pw.TextStyle(
                      font: bold,
                      fontSize: _scaledFontSize(13, options),
                      color: PdfColors.white,
                    ),
                  ),
                  pw.SizedBox(height: 6),
                  pw.Text(
                    '${doc.docType.label}  •  ${doc.docNumber}',
                    style: pw.TextStyle(
                      font: bold,
                      fontSize: _scaledFontSize(11, options),
                      color: PdfColors.white,
                    ),
                  ),
                  pw.SizedBox(height: 3),
                  pw.Text(
                    'التاريخ: ${fmtDate(doc.dateIso)}',
                    style: pw.TextStyle(
                      font: regular,
                      fontSize: _scaledFontSize(9, options),
                      color: PdfColors.white,
                    ),
                  ),
                ],
              ),
            ),
            if (logo != null) ...[
              pw.SizedBox(width: 8),
              pw.Container(
                width: 48,
                height: 48,
                padding: const pw.EdgeInsets.all(4),
                decoration: pw.BoxDecoration(
                  color: PdfColors.white,
                  borderRadius: pw.BorderRadius.circular(8),
                ),
                child: pw.Image(logo, fit: pw.BoxFit.contain),
              ),
            ],
            pw.SizedBox(width: 8),
            pw.Container(
              width: 112,
              padding: const pw.EdgeInsets.all(8),
              decoration: pw.BoxDecoration(
                color: PdfColors.white,
                border: pw.Border.all(
                  color: options.secondaryColor,
                  width: 1.2,
                ),
                borderRadius: pw.BorderRadius.circular(8),
              ),
              child: pw.Column(
                children: [
                  if (options.showQr)
                    pw.BarcodeWidget(
                      barcode: bc.Barcode.qrCode(),
                      data: qrData(doc, org),
                      width: 38,
                      height: 38,
                      color: _dark,
                    ),
                  if (options.showQr) pw.SizedBox(height: 3),
                  pw.Text(
                    'الإجمالي النهائي',
                    style: pw.TextStyle(
                      font: regular,
                      fontSize: _scaledFontSize(7.5, options),
                      color: _greyText,
                    ),
                  ),
                  pw.Text(
                    '${fmtMoney(doc.grandTotal)}${doc.currencySuffix}',
                    maxLines: 1,
                    style: pw.TextStyle(
                      font: bold,
                      fontSize: _scaledFontSize(12, options),
                      color: _dark,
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

  // ---------- بيانات الرأس ----------

  static pw.Widget _metaBlock(
    InvoiceDoc doc,
    pw.Font regular,
    pw.Font bold,
    PdfTemplateOptions options,
  ) {
    final rows = <pw.Widget>[
      _metaRow('اسم العميل / المورد', doc.clientName, regular, bold, options),
      _metaRow('التاريخ', fmtDate(doc.dateIso), regular, bold, options),
      if (doc.dueDateIso != null && doc.dueDateIso!.isNotEmpty)
        _metaRow(
          'تاريخ الاستحقاق',
          fmtDate(doc.dueDateIso!),
          regular,
          bold,
          options,
        ),
      _metaRow('نوع المستند', doc.docType.label, regular, bold, options),
      if (doc.docStatus != DocStatus.none)
        _metaRow('حالة المستند', doc.docStatus.label, regular, bold, options),
    ];
    if (doc.currency.trim().isNotEmpty) {
      rows.add(_metaRow('العملة', doc.currency, regular, bold, options));
    }
    if (doc.notes.trim().isNotEmpty) {
      rows.add(_metaRow('ملاحظات عامة', doc.notes, regular, bold, options));
    }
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
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) pw.SizedBox(height: 6),
            rows[i],
          ],
        ],
      ),
    );
  }

  static pw.Widget _metaRow(
    String label,
    String value,
    pw.Font regular,
    pw.Font bold,
    PdfTemplateOptions options,
  ) {
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.SizedBox(
          width: 110,
          child: pw.Text(
            label,
            style: pw.TextStyle(
              font: bold,
              fontSize: _scaledFontSize(9.5, options),
              color: _dark,
            ),
          ),
        ),
        pw.Expanded(
          child: pw.Text(
            value.trim().isEmpty ? '-' : value,
            style: pw.TextStyle(
              font: regular,
              fontSize: _scaledFontSize(10.5, options),
            ),
          ),
        ),
      ],
    );
  }

  // ---------- جدول الأصناف ----------

  /// عنوان قسم جدول الأصناف.
  static pw.Widget _itemsHeading(pw.Font bold, PdfTemplateOptions options) {
    return pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 5),
      margin: const pw.EdgeInsets.only(bottom: 6),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _border, width: 0.8)),
      ),
      child: pw.Text(
        'جدول الأصناف',
        style: pw.TextStyle(
          font: bold,
          fontSize: _scaledFontSize(12, options),
          color: _dark,
        ),
      ),
    );
  }

  /// صندوق بديل عند عدم وجود أصناف.
  static pw.Widget _emptyItemsBox(pw.Font regular, PdfTemplateOptions options) {
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.all(14),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: _border, width: 0.6),
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: pw.Text(
        'لا توجد أصناف مسجلة في هذا المستند.',
        style: pw.TextStyle(
          font: regular,
          fontSize: _scaledFontSize(10, options),
        ),
        textAlign: pw.TextAlign.center,
      ),
    );
  }

  /// جدول الأصناف نفسه بأعمدة مرنة (يُمرّر مباشرة إلى MultiPage ليتمكن من
  /// الانقسام عبر الصفحات مع تكرار صف الرأس).
  static pw.Widget _itemsTable(
    InvoiceDoc doc,
    List<InvoiceItem> items,
    pw.Font regular,
    pw.Font bold,
    _ColumnConfig cfg,
    PdfTemplateOptions options,
  ) {
    final specs = cfg.specs;
    final widths = <int, pw.TableColumnWidth>{
      for (var i = 0; i < specs.length; i++)
        i: pw.FlexColumnWidth(specs[i].width),
    };
    String cell(_ColKind kind, InvoiceItem e, int index) {
      switch (kind) {
        case _ColKind.notes:
          return e.notes;
        case _ColKind.total:
          return fmtMoney(e.hasWholesaleData ? e.wholesaleTotal : e.lineTotal);
        case _ColKind.wholesale:
          return e.hasWholesaleData ? fmtMoney(e.wholesalePrice ?? 0) : '';
        case _ColKind.retail:
          return (e.retailPrice != null && e.retailPrice! > 0)
              ? fmtMoney(e.retailPrice!)
              : '';
        case _ColKind.price:
          return e.unitPrice == null ? '' : fmtMoney(e.unitPrice!);
        case _ColKind.unit:
          return e.unit;
        case _ColKind.qty:
          return e.quantity == null ? '' : fmtQty(e.quantity);
        case _ColKind.description:
          return e.type;
        case _ColKind.reference:
          return e.reference;
        case _ColKind.code:
          return e.code;
        case _ColKind.rowIndex:
          return '${index + 1}';
      }
    }

    return pw.Table(
      border: pw.TableBorder.all(color: _border, width: 0.6),
      columnWidths: widths,
      children: [
        _row(
          cells: [for (final s in specs) s.header],
          font: bold,
          isHeader: true,
          repeat: true,
          specs: specs,
          accent: cfg.accent,
          options: options,
        ),
        for (var i = 0; i < items.length; i++)
          _row(
            cells: [for (final s in specs) cell(s.kind, items[i], i)],
            font: regular,
            zebra: i.isOdd,
            specs: specs,
            options: options,
          ),
        _row(
          cells: [
            for (final s in specs)
              switch (s.kind) {
                _ColKind.total => fmtMoney(doc.totalAmount),
                _ColKind.qty => fmtQty(doc.totalQuantity),
                _ColKind.description => 'الإجمالي',
                _ => '',
              },
          ],
          font: bold,
          isTotal: true,
          specs: specs,
          accent: cfg.accent,
          options: options,
        ),
      ],
    );
  }

  /// صف جدول؛ الأعمدة مرتبة فعلياً من اليسار إلى اليمين.
  static pw.TableRow _row({
    required List<String> cells,
    required pw.Font font,
    List<_ColSpec>? specs,
    bool isHeader = false,
    bool isTotal = false,
    bool zebra = false,
    bool repeat = false,
    PdfColor? accent,
    required PdfTemplateOptions options,
  }) {
    PdfColor bg;
    if (isHeader) {
      bg = accent ?? _primary;
    } else if (isTotal) {
      bg = _totalBg;
    } else if (zebra) {
      bg = _zebra;
    } else {
      bg = PdfColors.white;
    }
    final fg = isHeader ? PdfColors.white : (isTotal ? _dark : PdfColors.black);
    return pw.TableRow(
      repeat: repeat,
      decoration: pw.BoxDecoration(color: bg),
      children: [
        for (var j = 0; j < cells.length; j++)
          pw.Container(
            alignment: _cellAlignment(specs, j),
            padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
            child: pw.Text(
              cells[j],
              textAlign: _cellTextAlign(specs, j),
              style: pw.TextStyle(
                font: font,
                fontSize: _scaledFontSize(9.5, options),
                color: fg,
              ),
            ),
          ),
      ],
    );
  }

  static pw.Alignment _cellAlignment(List<_ColSpec>? specs, int col) {
    final isText = specs != null && col < specs.length && specs[col].isTextCol;
    return isText ? pw.Alignment.centerRight : pw.Alignment.center;
  }

  static pw.TextAlign _cellTextAlign(List<_ColSpec>? specs, int col) {
    final isText = specs != null && col < specs.length && specs[col].isTextCol;
    return isText ? pw.TextAlign.right : pw.TextAlign.center;
  }

  // ---------- الإجماليات والسداد ----------

  static pw.Widget _totalsBlock(
    InvoiceDoc doc,
    pw.Font regular,
    pw.Font bold, [
    PdfColor accent = _primary,
    PdfTemplateOptions options = PdfTemplateOptions.defaults,
  ]) {
    final currency = doc.currencySuffix;

    pw.Widget box(String label, String value, {bool emphasized = false}) {
      return pw.Expanded(
        child: pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: pw.BoxDecoration(
            color: emphasized ? _totalBg : _boxBg,
            border: pw.Border.all(
              color: emphasized ? accent : _border,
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
                  fontSize: _scaledFontSize(8.5, options),
                  color: _greyText,
                ),
              ),
              pw.SizedBox(height: 3),
              pw.Text(
                value,
                style: pw.TextStyle(
                  font: bold,
                  fontSize: _scaledFontSize(emphasized ? 14 : 12, options),
                  color: emphasized ? _dark : PdfColors.black,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final mainRow = pw.Row(
      children: [
        box('عدد الأصناف', fmtInt(doc.itemsCount)),
        pw.SizedBox(width: 8),
        box('إجمالي القطع', fmtQty(doc.totalQuantity)),
        pw.SizedBox(width: 8),
        box(
          'الإجمالي النهائي',
          '${fmtMoney(doc.grandTotal)}$currency',
          emphasized: true,
        ),
      ],
    );

    final blocks = <pw.Widget>[mainRow];

    // صف تفصيل الحساب: المجموع قبل الخصم والخصم والضريبة.
    if (doc.hasChargesBreakdown) {
      blocks.add(pw.SizedBox(height: 8));
      blocks.add(
        pw.Row(
          children: [
            box('المجموع قبل الخصم', '${fmtMoney(doc.totalAmount)}$currency'),
            pw.SizedBox(width: 8),
            box('الخصم', '-${fmtMoney(doc.discountAmount)}$currency'),
            pw.SizedBox(width: 8),
            box(
              'الضريبة (${plainNum(doc.vatRate)}%)',
              '${fmtMoney(doc.vatAmount)}$currency',
            ),
          ],
        ),
      );
    }

    // صف السداد: للفواتير دائماً، وللأنواع الأخرى إذا أُدخل مدفوع.
    if (!doc.paymentTracked) {
      return pw.Column(children: blocks);
    }
    blocks.add(pw.SizedBox(height: 8));
    blocks.add(
      pw.Row(
        children: [
          box('المبلغ المدفوع', '${fmtMoney(doc.paidAmount)}$currency'),
          pw.SizedBox(width: 8),
          box('المبلغ المتبقي', '${fmtMoney(doc.remaining)}$currency'),
          pw.SizedBox(width: 8),
          box('حالة السداد', doc.paymentStatus.label, emphasized: true),
        ],
      ),
    );
    return pw.Column(children: blocks);
  }

  // ---------- سجل الدفعات (جديد 2.0) ----------

  /// جدول الدفعات المسجلة على المستند (تاريخ، طريقة، ملاحظة، مبلغ).
  static pw.Widget _paymentsSection(
    InvoiceDoc doc,
    pw.Font regular,
    pw.Font bold, [
    PdfColor accent = _gold,
    PdfTemplateOptions options = PdfTemplateOptions.defaults,
  ]) {
    final currency = doc.currencySuffix;
    pw.TableRow payRow(
      List<String> cells, {
      bool isHeader = false,
      bool zebra = false,
    }) {
      final bg = isHeader ? accent : (zebra ? _zebra : PdfColors.white);
      final fg = isHeader ? PdfColors.white : PdfColors.black;
      return pw.TableRow(
        decoration: pw.BoxDecoration(color: bg),
        children: [
          for (var j = 0; j < cells.length; j++)
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 4,
                vertical: 4,
              ),
              child: pw.Text(
                cells[j],
                style: pw.TextStyle(
                  font: regular,
                  fontSize: _scaledFontSize(9, options),
                  color: fg,
                ),
              ),
            ),
        ],
      );
    }

    return pw.Column(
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
            'سجل الدفعات',
            style: pw.TextStyle(
              font: bold,
              fontSize: _scaledFontSize(12, options),
              color: _dark,
            ),
          ),
        ),
        pw.Table(
          border: pw.TableBorder.all(color: _border, width: 0.6),
          columnWidths: const {
            0: pw.FlexColumnWidth(1.2),
            1: pw.FlexColumnWidth(1.4),
            2: pw.FlexColumnWidth(2.2),
            3: pw.FlexColumnWidth(1.2),
          },
          children: [
            payRow(const [
              'التاريخ',
              'طريقة السداد',
              'ملاحظة',
              'المبلغ',
            ], isHeader: true),
            for (var i = 0; i < doc.payments.length; i++)
              payRow([
                fmtDate(doc.payments[i].dateIso),
                doc.payments[i].method.label,
                doc.payments[i].note,
                '${fmtMoney(doc.payments[i].amount)}$currency',
              ], zebra: i.isOdd),
          ],
        ),
      ],
    );
  }

  // ---------- التوقيعات ----------

  /// سطرا توقيع البائع والمشتري في نهاية الفواتير.
  ///
  /// عند توفّر صورة توقيع العميل (بعد ترحيل v19 والتوقيع من شاشة
  /// المعاينة) تُرسم فوق سطر «توقيع المشتري» داخل مساحة السطر نفسها.
  static pw.Widget _signatureBlock(
    pw.Font regular,
    PdfTemplateOptions options,
    pw.MemoryImage? customerSignature,
  ) {
    pw.Widget line(String label, [pw.MemoryImage? signature]) {
      return pw.Expanded(
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.Container(
              width: double.infinity,
              height: 30,
              alignment: pw.Alignment.bottomCenter,
              decoration: const pw.BoxDecoration(
                border: pw.Border(
                  bottom: pw.BorderSide(color: _border, width: 0.8),
                ),
              ),
              child: signature == null
                  ? null
                  : pw.Padding(
                      padding: const pw.EdgeInsets.only(bottom: 1),
                      child: pw.Image(
                        signature,
                        fit: pw.BoxFit.contain,
                        height: 26,
                      ),
                    ),
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              label,
              style: pw.TextStyle(
                font: regular,
                fontSize: _scaledFontSize(9.5, options),
                color: _greyText,
              ),
            ),
          ],
        ),
      );
    }

    return pw.Row(
      children: [
        line('توقيع البائع'),
        pw.SizedBox(width: 40),
        line('توقيع المشتري', customerSignature),
      ],
    );
  }
}

/// إعدادات أعمدة الجدول (نقية عن التخطيط).
class _ColumnConfig {
  const _ColumnConfig({
    required this.accent,
    required this.notes,
    required this.total,
    required this.wholesale,
    required this.retail,
    required this.price,
    required this.unit,
    required this.qty,
    required this.description,
    required this.reference,
    required this.code,
    required this.index,
  });

  final PdfColor accent;
  final bool notes;
  final bool total;
  final bool wholesale;
  final bool retail;
  final bool price;
  final bool unit;
  final bool qty;
  final bool description;
  final bool reference;
  final bool code;
  final bool index;

  /// قائمة الأعمدة بالترتيب الفعلي (يسار → يمين).
  List<_ColSpec> get specs => [
    if (notes) const _ColSpec(_ColKind.notes, 'ملاحظات', 1.7),
    if (total) const _ColSpec(_ColKind.total, 'الإجمالي', 1.15),
    if (wholesale) const _ColSpec(_ColKind.wholesale, 'سعر الجملة', 1.1),
    if (retail) const _ColSpec(_ColKind.retail, 'التجزئة', 0.9),
    if (price) const _ColSpec(_ColKind.price, 'سعر الفردي', 1.05),
    if (unit) const _ColSpec(_ColKind.unit, 'الوحدة', 0.75),
    if (qty) const _ColSpec(_ColKind.qty, 'العدد', 0.8),
    if (description) const _ColSpec(_ColKind.description, 'النوع / الوصف', 2.3),
    if (reference) const _ColSpec(_ColKind.reference, 'الرقم المرجعي', 1.15),
    if (code) const _ColSpec(_ColKind.code, 'كود الصنف', 1.15),
    if (index) const _ColSpec(_ColKind.rowIndex, 'م', 0.5),
  ];
}

enum _ColKind {
  notes,
  total,
  wholesale,
  retail,
  price,
  unit,
  qty,
  description,
  reference,
  code,
  rowIndex,
}

class _ColSpec {
  const _ColSpec(this.kind, this.header, this.width);
  final _ColKind kind;
  final String header;
  final double width;

  bool get isTextCol => kind == _ColKind.notes || kind == _ColKind.description;
}
