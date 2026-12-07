/// خدمة توليد PDF رمز الدفع: صفحة A4 واحدة برمز QR يحمله العميل لرؤية
/// بيانات السداد. تستخدم خطوط Amiri المضمنة (مشاركة مع [PdfService])
/// وحزمة barcode النقية — بلا إضافة أصلية، صالحة للاختبار بلا جهاز.
library;

import 'pdf_signature.dart';
import 'package:barcode/barcode.dart' as bc;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/invoice.dart';
import '../utils/formatters.dart';
import 'payment_qr_service.dart';
import 'pdf_service.dart' show PdfService, PdfTemplateOptions;
import 'settings_provider.dart';

class PaymentQrPdfService {
  PaymentQrPdfService._();

  /// يبني بايتات PDF رمز الدفع (نقية قابلة للاختبار بلا حفظ).
  static Future<List<int>> buildPaymentQrPdf(
    InvoiceDoc doc, {
    OrgInfo? org,
    PdfTemplateOptions? options,
  }) async {
    final (regular, bold) = await PdfService.loadFonts();
    final pdf = pw.Document();
    final orgName = org?.name.trim() ?? '';
    final payload = PaymentQrService.buildPaymentPayload(doc, orgName: orgName);
    const teal = PdfColor.fromInt(0xFF0F766E);
    const accent = PdfColor.fromInt(0xFF12B886);

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        theme: pw.ThemeData.withFont(base: regular, bold: bold),
        build: (ctx) {
          return pw.Padding(
            padding: const pw.EdgeInsets.all(32),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                if (orgName.isNotEmpty)
                  pw.Text(
                    orgName,
                    style: pw.TextStyle(font: bold, fontSize: 18, color: teal),
                  ),
                if (org?.phone.trim().isNotEmpty ?? false)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(top: 2),
                    child: pw.Text(
                      'هاتف: ${org!.phone.trim()}',
                      style: pw.TextStyle(font: regular, fontSize: 11),
                    ),
                  ),
                pw.SizedBox(height: 14),
                pw.Text(
                  'رمز دفع الفاتورة',
                  style: pw.TextStyle(font: bold, fontSize: 16, color: accent),
                ),
                pw.SizedBox(height: 12),
                pw.Center(
                  child: pw.BarcodeWidget(
                    barcode: bc.Barcode.qrCode(),
                    data: payload,
                    width: 70 * PdfPageFormat.mm,
                    height: 70 * PdfPageFormat.mm,
                    color: PdfColors.black,
                  ),
                ),
                pw.SizedBox(height: 16),
                _detailRow(regular, 'رقم الفاتورة', doc.docNumber),
                _detailRow(regular, 'التاريخ', fmtDate(doc.dateIso)),
                if (doc.clientName.trim().isNotEmpty)
                  _detailRow(regular, 'العميل', doc.clientName.trim()),
                _detailRow(
                  regular,
                  'المبلغ',
                  '${fmtMoney(doc.grandTotal)} ${doc.currency}'.trimRight(),
                ),
                if (doc.remaining > 0)
                  _detailRow(
                    regular,
                    'المتبقي',
                    '${fmtMoney(doc.remaining)} ${doc.currency}'.trimRight(),
                  ),
                if (doc.dueDateIso != null && doc.dueDateIso!.isNotEmpty)
                  _detailRow(
                    regular,
                    'تاريخ الاستحقاق',
                    fmtDate(doc.dueDateIso!),
                  ),
                pw.SizedBox(height: 18),
                pw.Container(
                  padding: const pw.EdgeInsets.all(10),
                  decoration: pw.BoxDecoration(
                    color: accent,
                    borderRadius: pw.BorderRadius.circular(10),
                  ),
                  child: pw.Text(
                    'امسح الرمز لإتمام السداد',
                    style: pw.TextStyle(
                      font: bold,
                      fontSize: 13,
                      color: PdfColors.white,
                    ),
                  ),
                ),
                pw.SizedBox(height: 28),
                pdfFooterSignature(
                  font: regular,
                  fontSize: 9,
                  color: PdfColors.grey700,
                ),
              ],
            ),
          );
        },
      ),
    );
    return pdf.save();
  }

  static pw.Widget _detailRow(pw.Font font, String label, String value) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 3),
      child: pw.Row(
        children: [
          pw.Expanded(
            flex: 2,
            child: pw.Text(
              '$label:',
              style: pw.TextStyle(font: font, fontSize: 12),
            ),
          ),
          pw.Expanded(
            flex: 3,
            child: pw.Text(
              value,
              style: pw.TextStyle(font: font, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  /// اسم ملف مقترح لرمز الدفع.
  static String fileName(InvoiceDoc doc) => 'رمز دفع ${doc.docNumber}.pdf';
}
