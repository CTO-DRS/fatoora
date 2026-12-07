import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('خيار مشاركة كصورة موجود في السندين ويستخدم نفس PDF', () {
    for (final k in ['receipt', 'payment']) {
      final s = File(
        'lib/screens/${k}_vouchers_screen.dart',
      ).readAsStringSync();
      expect(s, contains("voucher_act_image"));
      expect(s, contains("case 'image'"));
      expect(s, contains('PdfImageShare.share'));
      expect(
        s,
        contains(
          'VoucherPdfService.build'
              .replaceFirst(
                'Voucher',
                k == 'receipt' ? 'ReceiptVoucher' : 'PaymentVoucher',
              )
              .replaceFirst('ReceiptReceiptVoucher', 'ReceiptVoucher'),
        ),
      );
    }
    final h = File('lib/services/pdf_image_share.dart').readAsStringSync();
    expect(h, contains('Printing.raster'));
  });
}
