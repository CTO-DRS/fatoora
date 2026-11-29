import 'dart:convert';
import 'dart:typed_data';

/// رمز QR للفاتورة الإلكترونية المبسطة — المرحلة الأولى (هيئة الزكاة والضريبة والجمارك).
///
/// يبني حقول TLV الخمسة الإلزامية ثم يُرمّزها Base64:
///   1) اسم البائع  2) الرقم الضريبي (15 رقماً)  3) الطابع الزمني ISO 8601
///   4) الإجمالي شاملاً الضريبة  5) مبلغ الضريبة
///
/// تنبيه: هذا تنسيق المرحلة الأولى (الإصدار والتخزين) فقط. لا يعني اعتماداً
/// رسمياً ولا ربطاً مع منصة فاتورة؛ المرحلة الثانية (CSID والتوقيع الرقمي
/// وXML وفق UBL) تحتاج تسجيلاً وشهادات من الهيئة ولم تُنفَّذ هنا.
class ZatcaTlv {
  const ZatcaTlv._();

  /// الرقم الضريبي السعودي: 15 رقماً، يبدأ وينتهي بالرقم 3.
  static bool isValidVatNumber(String value) =>
      RegExp(r'^3\d{13}3$').hasMatch(value.trim());

  /// تحويل الأرقام العربية الهندية إلى لاتينية (يُستخدم لتنظيف إدخال المستخدم).
  static String normalizeDigits(String input) {
    const arabic = '٠١٢٣٤٥٦٧٨٩';
    const persian = '۰۱۲۳۴۵۶۷۸۹';
    final sb = StringBuffer();
    for (final r in input.runes) {
      final c = String.fromCharCode(r);
      final a = arabic.indexOf(c);
      final p = persian.indexOf(c);
      sb.write(a >= 0 ? '$a' : (p >= 0 ? '$p' : c));
    }
    return sb.toString();
  }

  /// يبني حقل TLV واحداً. الطول بايت واحد، لذا يُرفض أي حقل يتجاوز 255 بايتاً
  /// بدل قصّه بصمت (القص يُفسد المحتوى ويُنتج رمزاً غير صالح).
  static List<int> field(int tag, String value) {
    final bytes = utf8.encode(value);
    if (bytes.length > 255) {
      throw ArgumentError('حقل ZATCA رقم $tag يتجاوز 255 بايتاً');
    }
    return [tag, bytes.length, ...bytes];
  }

  /// تنسيق مبلغ بخانتين عشريتين وفاصلة نقطة لاتينية دون فواصل آلاف.
  static String amount(double v) => v.toStringAsFixed(2);

  /// الطابع الزمني بصيغة ISO 8601 بتوقيت UTC، مثل 2026-11-28T09:30:00Z.
  static String timestamp(DateTime t) {
    final u = t.toUtc();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${u.year.toString().padLeft(4, '0')}-${two(u.month)}-${two(u.day)}'
        'T${two(u.hour)}:${two(u.minute)}:${two(u.second)}Z';
  }

  /// البايتات الخام لحقول TLV.
  static Uint8List encodeBytes({
    required String sellerName,
    required String vatNumber,
    required DateTime issuedAt,
    required double totalWithVat,
    required double vatAmount,
  }) {
    final out = <int>[
      ...field(1, sellerName.trim()),
      ...field(2, normalizeDigits(vatNumber).trim()),
      ...field(3, timestamp(issuedAt)),
      ...field(4, amount(totalWithVat)),
      ...field(5, amount(vatAmount)),
    ];
    return Uint8List.fromList(out);
  }

  /// النص الذي يوضع داخل رمز QR (Base64 لحقول TLV).
  static String encodeBase64({
    required String sellerName,
    required String vatNumber,
    required DateTime issuedAt,
    required double totalWithVat,
    required double vatAmount,
  }) => base64Encode(
    encodeBytes(
      sellerName: sellerName,
      vatNumber: vatNumber,
      issuedAt: issuedAt,
      totalWithVat: totalWithVat,
      vatAmount: vatAmount,
    ),
  );

  /// فك TLV (للاختبار والتحقق): يعيد {الوسم: النص}.
  static Map<int, String> decodeBase64(String b64) {
    final bytes = base64Decode(b64);
    final result = <int, String>{};
    var i = 0;
    while (i + 2 <= bytes.length) {
      final tag = bytes[i];
      final len = bytes[i + 1];
      if (i + 2 + len > bytes.length) {
        throw const FormatException('TLV مقطوع');
      }
      result[tag] = utf8.decode(bytes.sublist(i + 2, i + 2 + len));
      i += 2 + len;
    }
    return result;
  }
}
