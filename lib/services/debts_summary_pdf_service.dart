/// تقرير الديون الشامل: كل الأطراف (لي ثم عليّ) برصيد ومتأخر وأقصى تأخر،
/// وإجماليات لكل عملة. بتوقيع العلامة الثابت والتوقيع/الختم الاختياريين.
library;

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../debts/debt_engine.dart';
import '../utils/formatters.dart';
import 'pdf_service.dart' show PdfService;
import 'pdf_signature.dart';
import 'settings_provider.dart';

class DebtsSummaryPdfService {
  DebtsSummaryPdfService._();

  static Future<List<int>> build(
    List<PartyDebt> parties,
    DebtSummary summary, {
    OrgInfo? org,
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    final (regular, bold) = await PdfService.loadFonts();
    const teal = PdfColor.fromInt(0xFF0F766E);
    const red = PdfColor.fromInt(0xFFB42318);
    final pdf = pw.Document();
    pw.Widget c(String t, {bool head = false, PdfColor? color}) => pw.Padding(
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

    pw.Widget table(DebtSide side) {
      final list = parties.where((p) => p.side == side).toList();
      return pw.Table(
        border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
        columnWidths: {
          0: const pw.FlexColumnWidth(3),
          1: const pw.FlexColumnWidth(1.2),
          2: const pw.FlexColumnWidth(1.6),
          3: const pw.FlexColumnWidth(1.6),
          4: const pw.FlexColumnWidth(1.2),
        },
        children: [
          pw.TableRow(
            decoration: const pw.BoxDecoration(color: teal),
            children: [
              c('الطرف', head: true),
              c('العملة', head: true),
              c('الرصيد', head: true),
              c('المتأخر', head: true),
              c('أقصى تأخر', head: true),
            ],
          ),
          for (final p in list)
            pw.TableRow(
              children: [
                c(p.party),
                c(p.currency.isEmpty ? '-' : p.currency),
                c(fmtMoney(p.balance)),
                c(
                  fmtMoney(p.overdueAmount(at)),
                  color: p.overdueAmount(at) > 0 ? red : null,
                ),
                c('${p.maxOverdueDays(at)} يوم'),
              ],
            ),
        ],
      );
    }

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
                  'تقرير الديون',
                  style: pw.TextStyle(
                    font: bold,
                    fontSize: 16,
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
          for (final t in summary.byCurrency.values)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 4),
              child: pw.Text(
                '${t.currency.isEmpty ? 'بلا عملة' : t.currency}: لي ${fmtMoney(t.receivable)} • عليّ ${fmtMoney(t.payable)} • الصافي ${fmtMoney(t.net)} • متأخر لي ${fmtMoney(t.receivableOverdue)}',
                style: pw.TextStyle(font: bold, fontSize: 10),
              ),
            ),
          pw.SizedBox(height: 6),
          pw.Text('مستحقات لي', style: pw.TextStyle(font: bold, fontSize: 12)),
          pw.SizedBox(height: 4),
          table(DebtSide.receivable),
          pw.SizedBox(height: 12),
          pw.Text(
            'التزامات عليّ',
            style: pw.TextStyle(font: bold, fontSize: 12),
          ),
          pw.SizedBox(height: 4),
          table(DebtSide.payable),
        ],
      ),
    );
    return pdf.save();
  }
}
