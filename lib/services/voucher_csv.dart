/// تصدير سندات القبض والصرف إلى CSV (UTF-8 + BOM ليفتحه Excel بالعربية).
/// يحمل الملف توقيع العلامة الثابت في آخره (توجيه التوقيع الدائم).
library;

import 'dart:convert';

import '../branding.dart';
import '../models/payment.dart';
import '../models/payment_voucher.dart';
import '../models/receipt_voucher.dart';

class VoucherCsv {
  VoucherCsv._();

  /// يحيّد خلايا قد تُفسَّر كصيغ في Excel (= + - @) ويقتبس الفواصل والأسطر.
  static String cell(Object? v) {
    var s = '${v ?? ''}';
    if (s.isNotEmpty && '=+-@'.contains(s[0]) && double.tryParse(s) == null) {
      s = "'$s";
    }
    if (s.contains(',') ||
        s.contains('"') ||
        s.contains('\n') ||
        s.contains('\r')) {
      s = '"${s.replaceAll('"', '""')}"';
    }
    return s;
  }

  /// سطرا التوقيع الثابتان في آخر أي ملف CSV يصدره التطبيق للسندات.
  static String signature() => _sig();

  static String _sig() =>
      '\r\n${cell(kInvoiceSignatureLine1)}\r\n${cell(kInvoiceSignatureLine2)}\r\n';

  static String receipts(List<ReceiptVoucher> list) {
    final b = StringBuffer(
      'الرقم,التاريخ,الدافع,المبلغ,العملة,الطريقة,البيان,الفاتورة\r\n',
    );
    for (final v in list) {
      b.write(
        [
          v.number,
          v.dateIso,
          v.payerName,
          v.amount,
          v.currency,
          v.method.label,
          v.purpose,
          v.invoiceRef,
        ].map(cell).join(','),
      );
      b.write('\r\n');
    }
    b.write(_sig());
    return b.toString();
  }

  static String payments(List<PaymentVoucher> list) {
    final b = StringBuffer(
      'الرقم,التاريخ,المستفيد,المبلغ,العملة,الطريقة,البيان,نوع الصرف\r\n',
    );
    for (final v in list) {
      b.write(
        [
          v.number,
          v.dateIso,
          v.payeeName,
          v.amount,
          v.currency,
          v.method.label,
          v.purpose,
          v.account == 'payable' ? 'سداد لمورد' : 'مصروف',
        ].map(cell).join(','),
      );
      b.write('\r\n');
    }
    b.write(_sig());
    return b.toString();
  }

  static List<int> bytes(String csv) => [0xEF, 0xBB, 0xBF, ...utf8.encode(csv)];
}
