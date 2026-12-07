/// ملخص مستندات محدّدة (تحديد متعدد): جدول بالأرقام والعملاء والإجماليات
/// لكل عملة. بتوقيع العلامة الثابت والتوقيع/الختم الاختياريين.
library;

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/invoice.dart';
import '../utils/formatters.dart';
import 'pdf_service.dart' show PdfService;
import 'pdf_signature.dart';
import 'settings_provider.dart';

class DocsSummaryPdfService {
  DocsSummaryPdfService._();

  static String typeLabel(DocType t) => switch (t) {
    DocType.invoice => 'فاتورة',
    DocType.quotation => 'عرض سعر',
    DocType.inventory => 'جرد',
    DocType.creditNote => 'إشعار دائن',
    DocType.debitNote => 'إشعار مدين',
  };

  /// إجماليات (إجمالي، مدفوع، متبقٍ) لكل عملة للفواتير والإشعارات المالية فقط.
  static Map<String, List<double>> totals(List<InvoiceDoc> docs) {
    final m = <String, List<double>>{};
    for (final d in docs) {
      if (d.docType == DocType.quotation || d.docType == DocType.inventory) {
        continue;
      }
      final t = m.putIfAbsent(d.currency, () => [0, 0, 0]);
      t[0] += d.grandTotal;
      t[1] += d.paidAmount;
      t[2] += d.remaining;
    }
    return m;
  }

  static bool _financial(InvoiceDoc d) =>
      d.docType != DocType.quotation && d.docType != DocType.inventory;

  static Future<List<int>> build(
    List<InvoiceDoc> docs, {
    OrgInfo? org,
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    final (regular, bold) = await PdfService.loadFonts();
    const teal = PdfColor.fromInt(0xFF0F766E);
    final pdf = pw.Document();
    pw.Widget c(String t, {bool head = false}) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: pw.Text(
        t,
        style: pw.TextStyle(
          font: head ? bold : regular,
          fontSize: 9,
          color: head ? PdfColors.white : null,
        ),
      ),
    );
    final tot = totals(docs);
    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        theme: pw.ThemeData.withFont(base: regular, bold: bold),
        textDirection: pw.TextDirection.rtl,
        footer: (ctx) => pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pdfFooterSignature(
              font: regular,
              fontSize: 7.5,
              color: PdfColors.grey700,
              withMarks: ctx.pageNumber == ctx.pagesCount,
            ),
            pw.Text(
              '${ctx.pageNumber}/${ctx.pagesCount}',
              style: pw.TextStyle(font: regular, fontSize: 8),
            ),
          ],
        ),
        build: (ctx) => [
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              color: teal,
              borderRadius: pw.BorderRadius.circular(8),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'ملخص المستندات المحددة (${docs.length})',
                  style: pw.TextStyle(
                    font: bold,
                    fontSize: 15,
                    color: PdfColors.white,
                  ),
                ),
                pw.Text(
                  '${(org?.name ?? '').trim()}  ${at.year}/${at.month.toString().padLeft(2, '0')}/${at.day.toString().padLeft(2, '0')}',
                  style: pw.TextStyle(
                    font: regular,
                    fontSize: 10,
                    color: PdfColors.white,
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 8),
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
            columnWidths: {
              0: const pw.FlexColumnWidth(1.6),
              1: const pw.FlexColumnWidth(1.2),
              2: const pw.FlexColumnWidth(2.6),
              3: const pw.FlexColumnWidth(1.4),
              4: const pw.FlexColumnWidth(1.5),
              5: const pw.FlexColumnWidth(1.5),
              6: const pw.FlexColumnWidth(1.5),
            },
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: teal),
                children: [
                  c('الرقم', head: true),
                  c('النوع', head: true),
                  c('العميل', head: true),
                  c('التاريخ', head: true),
                  c('الإجمالي', head: true),
                  c('المدفوع', head: true),
                  c('المتبقي', head: true),
                ],
              ),
              for (final d in docs)
                pw.TableRow(
                  children: [
                    c(d.docNumber),
                    c(typeLabel(d.docType)),
                    c(d.clientName.isEmpty ? '-' : d.clientName),
                    c(fmtDate(d.dateIso)),
                    c(fmtMoney(d.grandTotal)),
                    c(_financial(d) ? fmtMoney(d.paidAmount) : '-'),
                    c(_financial(d) ? fmtMoney(d.remaining) : '-'),
                  ],
                ),
            ],
          ),
          pw.SizedBox(height: 10),
          for (final e in tot.entries)
            pw.Text(
              '${e.key.isEmpty ? 'بلا عملة' : e.key}: الإجمالي ${fmtMoney(e.value[0])} • المدفوع ${fmtMoney(e.value[1])} • المتبقي ${fmtMoney(e.value[2])}',
              style: pw.TextStyle(font: bold, fontSize: 10),
            ),
        ],
      ),
    );
    return pdf.save();
  }
}
