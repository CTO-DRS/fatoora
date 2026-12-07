/// كشف حساب طرف دين (عميل أو مورد أو دين يدوي): البنود المفتوحة والدفعات على
/// الحساب والرصيد. بتوقيع العلامة الثابت والتوقيع/الختم الاختياريين.
library;

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../debts/debt_engine.dart';
import '../utils/formatters.dart';
import 'pdf_service.dart' show PdfService;
import 'pdf_signature.dart';
import 'settings_provider.dart';

class DebtStatementPdfService {
  DebtStatementPdfService._();

  static Future<List<int>> build(
    PartyDebt p, {
    OrgInfo? org,
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    final (regular, bold) = await PdfService.loadFonts();
    const teal = PdfColor.fromInt(0xFF0F766E);
    const red = PdfColor.fromInt(0xFFB42318);
    final pdf = pw.Document();
    String d(DateTime x) =>
        '${x.year}/${x.month.toString().padLeft(2, '0')}/${x.day.toString().padLeft(2, '0')}';
    final mine = p.side == DebtSide.receivable;
    final items = [...p.items]..sort((a, b) => a.dateIso.compareTo(b.dateIso));

    pw.Widget cell(String t, {bool head = false, PdfColor? color}) =>
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: pw.Text(
            t,
            style: pw.TextStyle(
              font: head ? bold : regular,
              fontSize: 9.5,
              color: head ? PdfColors.white : color,
            ),
          ),
        );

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
                  'كشف حساب',
                  style: pw.TextStyle(
                    font: bold,
                    fontSize: 16,
                    color: PdfColors.white,
                  ),
                ),
                pw.Text(
                  (org?.name ?? '').trim(),
                  style: pw.TextStyle(
                    font: bold,
                    fontSize: 11,
                    color: PdfColors.white,
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 10),
          pw.Text(
            '${mine ? 'العميل' : 'المورد / الدائن'}: ${p.party}',
            style: pw.TextStyle(font: bold, fontSize: 12),
          ),
          pw.Text(
            'التاريخ: ${d(at)}    العملة: ${p.currency.isEmpty ? '-' : p.currency}',
            style: pw.TextStyle(font: regular, fontSize: 9.5),
          ),
          pw.SizedBox(height: 8),
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
            columnWidths: {
              0: const pw.FlexColumnWidth(2.2),
              1: const pw.FlexColumnWidth(1.6),
              2: const pw.FlexColumnWidth(1.6),
              3: const pw.FlexColumnWidth(1.4),
              4: const pw.FlexColumnWidth(1.4),
              5: const pw.FlexColumnWidth(1.5),
            },
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: teal),
                children: [
                  cell('المرجع', head: true),
                  cell('التاريخ', head: true),
                  cell('الاستحقاق', head: true),
                  cell('الإجمالي', head: true),
                  cell('المسدد', head: true),
                  cell('المتبقي', head: true),
                ],
              ),
              for (final i in items)
                pw.TableRow(
                  children: [
                    cell(i.ref.isEmpty ? i.source.label : i.ref),
                    cell(
                      i.dateIso.length >= 10
                          ? i.dateIso.substring(0, 10)
                          : i.dateIso,
                    ),
                    cell(
                      i.due == null ? '-' : d(i.due!),
                      color: i.isOverdue(at) ? red : null,
                    ),
                    cell(fmtMoney(i.total)),
                    cell(fmtMoney(i.paid)),
                    cell(
                      fmtMoney(i.remaining),
                      color: i.isOverdue(at) ? red : null,
                    ),
                  ],
                ),
            ],
          ),
          if (p.credits.isNotEmpty) ...[
            pw.SizedBox(height: 8),
            pw.Text(
              'دفعات على الحساب',
              style: pw.TextStyle(font: bold, fontSize: 10.5),
            ),
            for (final c in p.credits)
              pw.Text(
                '${c.ref}   ${c.dateIso.length >= 10 ? c.dateIso.substring(0, 10) : c.dateIso}   -${fmtMoney(c.amount)}',
                style: pw.TextStyle(font: regular, fontSize: 9.5),
              ),
          ],
          pw.SizedBox(height: 10),
          pw.Container(
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: teal, width: 1),
              borderRadius: pw.BorderRadius.circular(6),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  mine ? 'الرصيد المستحق لنا' : 'الرصيد المستحق علينا',
                  style: pw.TextStyle(font: bold, fontSize: 12),
                ),
                pw.Text(
                  '${fmtMoney(p.balance)} ${p.currency}'.trim(),
                  style: pw.TextStyle(font: bold, fontSize: 13, color: teal),
                ),
              ],
            ),
          ),
          if (p.overdueAmount(at) > 0)
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 4),
              child: pw.Text(
                'منه متأخر السداد: ${fmtMoney(p.overdueAmount(at))} ${p.currency} (أقصى تأخر ${p.maxOverdueDays(at)} يوماً)',
                style: pw.TextStyle(font: regular, fontSize: 9.5, color: red),
              ),
            ),
        ],
      ),
    );
    return pdf.save();
  }

  static String fileName(PartyDebt p) => 'كشف حساب ${p.party}.pdf';
}
