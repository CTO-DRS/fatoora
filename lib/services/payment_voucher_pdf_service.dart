/// PDF سند الصرف: صفحة A5 أفقية واحدة بترويسة المتجر والمبلغ رقماً وتفقيطاً
/// وحقول التوقيع، وتوقيع العلامة الثابت أسفلها (pdf_signature).
library;

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/payment.dart';
import '../models/payment_voucher.dart';
import '../utils/arabic_amount_words.dart';
import '../utils/formatters.dart';
import 'pdf_service.dart' show PdfService;
import 'pdf_signature.dart';
import 'settings_provider.dart';

class PaymentVoucherPdfService {
  PaymentVoucherPdfService._();

  static Future<List<int>> build(PaymentVoucher v, {OrgInfo? org}) async {
    final (regular, bold) = await PdfService.loadFonts();
    final pdf = pw.Document();
    const teal = PdfColor.fromInt(0xFF9A3412);
    const accent = PdfColor.fromInt(0xFFEA580C);
    final orgName = org?.name.trim() ?? '';
    final money = '${fmtMoney(v.amount)} ${v.currency}'.trimRight();

    pw.Widget row(String label, String value) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: 90,
            child: pw.Text(
              label,
              style: pw.TextStyle(font: bold, fontSize: 11, color: teal),
            ),
          ),
          pw.Expanded(
            child: pw.Text(
              value,
              style: pw.TextStyle(font: regular, fontSize: 12),
            ),
          ),
        ],
      ),
    );

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a5.landscape,
        margin: const pw.EdgeInsets.all(18),
        theme: pw.ThemeData.withFont(base: regular, bold: bold),
        build: (ctx) => pw.Directionality(
          textDirection: pw.TextDirection.rtl,
          child: pw.Container(
            padding: const pw.EdgeInsets.all(12),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: accent, width: 1.5),
              borderRadius: pw.BorderRadius.circular(10),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        if (orgName.isNotEmpty)
                          pw.Text(
                            orgName,
                            style: pw.TextStyle(
                              font: bold,
                              fontSize: 15,
                              color: teal,
                            ),
                          ),
                        if (org?.phone.trim().isNotEmpty ?? false)
                          pw.Text(
                            'هاتف: ${org!.phone.trim()}',
                            style: pw.TextStyle(font: regular, fontSize: 10),
                          ),
                      ],
                    ),
                    pw.Container(
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      decoration: pw.BoxDecoration(
                        color: accent,
                        borderRadius: pw.BorderRadius.circular(8),
                      ),
                      child: pw.Text(
                        'سند صرف',
                        style: pw.TextStyle(
                          font: bold,
                          fontSize: 16,
                          color: PdfColors.white,
                        ),
                      ),
                    ),
                  ],
                ),
                pw.SizedBox(height: 8),
                row('رقم السند', v.number),
                row('التاريخ', fmtDate(v.dateIso)),
                row('صرفنا إلى', v.payeeName.trim()),
                row('المبلغ', money),
                row('كتابةً', amountInArabicWords(v.amount, v.currency)),
                row('طريقة الدفع', v.method.label),
                row(
                  'نوع الصرف',
                  v.account == 'payable' ? 'سداد لمورد' : 'مصروف',
                ),
                if (v.purpose.trim().isNotEmpty)
                  row('البيان', v.purpose.trim()),
                pw.Spacer(),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'توقيع المستفيد: ____________',
                          style: pw.TextStyle(font: regular, fontSize: 10),
                        ),
                        pw.SizedBox(height: 6),
                        pw.Text(
                          'توقيع المحاسب: ____________',
                          style: pw.TextStyle(font: regular, fontSize: 10),
                        ),
                      ],
                    ),
                    pdfFooterSignature(
                      font: regular,
                      fontSize: 7,
                      color: PdfColors.grey700,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return pdf.save();
  }

  static String fileName(PaymentVoucher v) => 'سند صرف ${v.number}.pdf';
}
