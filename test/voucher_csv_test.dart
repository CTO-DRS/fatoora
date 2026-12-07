import 'package:fatoora/branding.dart';
import 'package:fatoora/models/payment_voucher.dart';
import 'package:fatoora/models/receipt_voucher.dart';
import 'package:fatoora/services/voucher_csv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('الخلية: اقتباس الفواصل وتحييد الصيغ', () {
    expect(VoucherCsv.cell('a,b'), '"a,b"');
    expect(VoucherCsv.cell('قال "نعم"'), '"قال ""نعم"""');
    expect(VoucherCsv.cell('=HYPERLINK("x")'), startsWith('"\'='));
    expect(VoucherCsv.cell('-5'), '-5');
    expect(VoucherCsv.cell('@x'), "'@x");
  });

  test('CSV السندات: رؤوس وصفوف وتوقيع العلامة الثابت', () {
    final r = VoucherCsv.receipts([
      ReceiptVoucher(
        number: 'RV-0001',
        dateIso: '2026-12-07',
        payerName: 'نور, وشركاه',
        amount: 150,
      ),
    ]);
    expect(r, contains('RV-0001,2026-12-07,"نور, وشركاه",150.0'));
    expect(r, contains(kInvoiceSignatureLine1));
    expect(r, contains(kInvoiceSignatureLine2));
    final p = VoucherCsv.payments([
      PaymentVoucher(
        number: 'PV-0001',
        dateIso: '2026-12-07',
        payeeName: 'مورد',
        amount: 20,
        account: 'payable',
      ),
    ]);
    expect(p, contains('سداد لمورد'));
    expect(p, contains(kInvoiceSignatureLine1));
    expect(VoucherCsv.bytes('x').take(3), [0xEF, 0xBB, 0xBF]);
  });
}
