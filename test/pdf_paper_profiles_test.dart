import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';

import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/services/pdf_service.dart';
import 'package:fatoora/services/settings_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final invoice = InvoiceDoc(
    docNumber: 'FTR-THERMAL-01',
    docType: DocType.invoice,
    dateIso: '2026-11-28T10:30:00.000',
    clientName: 'مؤسسة الاختبار التجارية',
    currency: 'ر.س',
    vatRate: 15,
    paidAmount: 20,
    items: [
      InvoiceItem(
        id: 'thermal-1',
        type: 'عبوة مياه معدنية',
        quantity: 2,
        unit: 'كرتون',
        unitPrice: 25,
        code: 'W-100',
      ),
    ],
  );

  for (final size in PdfPaperSize.values) {
    test('إنشاء PDF صالح لمقاس ${size.label}', () async {
      final options = PdfTemplateOptions(paperSize: size);
      final format = PdfService.pageFormatFor(
        size,
        doc: invoice,
        org: const OrgInfo(name: 'متجر التجربة', phone: '0500000000'),
        options: options,
      );
      final bytes = await PdfService.buildPdf(
        invoice,
        org: const OrgInfo(name: 'متجر التجربة', phone: '0500000000'),
        options: options,
      );

      expect(format.width, closeTo(size.widthMm * PdfPageFormat.mm, 0.01));
      expect(format.height.isFinite, isTrue);
      expect(format.height, greaterThan(0));
      expect(bytes.lengthInBytes, greaterThan(1000));
      final mediaBox = RegExp(
        r'/MediaBox\s*\[\s*0\s+0\s+([\d.]+)\s+([\d.]+)\s*\]',
      ).firstMatch(String.fromCharCodes(bytes));
      expect(mediaBox, isNotNull);
      expect(double.parse(mediaBox!.group(1)!), closeTo(format.width, 0.1));
      expect(PdfService.extractPageCount(bytes), greaterThanOrEqualTo(1));
    });
  }

  test('مساحة الإيصال الحراري تنمو مع عدد البنود', () {
    final oneItem = PdfService.pageFormatFor(
      PdfPaperSize.thermal58mm,
      doc: invoice,
    );
    final longerInvoice = InvoiceDoc(
      docNumber: 'FTR-THERMAL-02',
      docType: DocType.invoice,
      dateIso: '2026-11-28T10:30:00.000',
      items: [
        for (var i = 0; i < 5; i++)
          InvoiceItem(
            id: 'thermal-$i',
            type: 'صنف تجريبي $i',
            quantity: 1,
            unitPrice: 10,
          ),
      ],
    );
    final manyItems = PdfService.pageFormatFor(
      PdfPaperSize.thermal58mm,
      doc: longerInvoice,
    );

    expect(manyItems.width, oneItem.width);
    expect(manyItems.height, greaterThan(oneItem.height));
  });
}
