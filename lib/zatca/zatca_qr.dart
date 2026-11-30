/// رمز QR للفاتورة الإلكترونية المبسطة — المرحلة الثانية (هيئة الزكاة
/// والضريبة والجمارك).
///
/// يبني وسوم TLV التسعة ثم يُرمّزها Base64:
///   1) اسم البائع
///   2) الرقم الضريبي (15 رقماً)
///   3) الطابع الزمني ISO 8601
///   4) الإجمالي شاملاً الضريبة
///   5) مبلغ الضريبة
///   6) بصمة XML الفاتورة (Base64 SHA-256)
///   7) توقيع ECDSA على البصمة (Base64 خام r||s)
///   8) المفتاح العام ECDSA بتركيبة SPKI DER (Base64)
///   9) ختم التوقيع: توقيع على بايتات نص الوسم 7 نفسها (Base64 خام r||s)
///
/// الوسوم 6-9 إلزامية في المرحلة الثانية؛ الرمز بلاها يفشل التحقق في
/// تطبيق هيئة الفحص. القيم الستة الأخيرة تُدار عبر [ZatcaStamp] و
/// [ZatcaInvoiceXml] ولا تُقبل فارغة هنا.
library;

import 'dart:convert';

import '../accounting/zatca_tlv.dart';

/// مخرجات الختم الجاهزة للتضمين في QR.
class ZatcaQrCrypto {
  const ZatcaQrCrypto({
    required this.invoiceHashB64,
    required this.signatureB64,
    required this.publicKeyB64,
    required this.stampB64,
  });

  /// بصمة XML الفاتورة (Base64).
  final String invoiceHashB64;

  /// توقيع ECDSA على البصمة (Base64 خام r||s).
  final String signatureB64;

  /// المفتاح العام SPKI DER (Base64).
  final String publicKeyB64;

  /// ختم التوقيع: توقيع على نص توقيع الوسم 7 (Base64 خام r||s).
  final String stampB64;
}

/// رمز QR المرحلة الثانية.
class ZatcaQrPhase2 {
  const ZatcaQrPhase2._();

  /// يبني نص QR (Base64 لسلسلة TLV من 9 وسوم).
  static String encodeBase64({
    required String sellerName,
    required String vatNumber,
    required DateTime issuedAt,
    required double totalWithVat,
    required double vatAmount,
    required ZatcaQrCrypto crypto,
  }) {
    if (crypto.invoiceHashB64.trim().isEmpty ||
        crypto.signatureB64.trim().isEmpty ||
        crypto.publicKeyB64.trim().isEmpty ||
        crypto.stampB64.trim().isEmpty) {
      throw ArgumentError('مكونات الختم غير مكتملة — الوسوم 6-9 إلزامية');
    }
    final tag7 = crypto.signatureB64.trim();
    final out = <int>[
      ...ZatcaTlv.field(1, sellerName.trim()),
      ...ZatcaTlv.field(2, ZatcaTlv.normalizeDigits(vatNumber).trim()),
      ...ZatcaTlv.field(3, ZatcaTlv.timestamp(issuedAt)),
      ...ZatcaTlv.field(4, ZatcaTlv.amount(totalWithVat)),
      ...ZatcaTlv.field(5, ZatcaTlv.amount(vatAmount)),
      ...ZatcaTlv.field(6, crypto.invoiceHashB64.trim()),
      ...ZatcaTlv.field(7, tag7),
      ...ZatcaTlv.field(8, crypto.publicKeyB64.trim()),
      ...ZatcaTlv.field(9, crypto.stampB64.trim()),
    ];
    return base64Encode(out);
  }

  /// فك QR (للاختبار والتحقق): يعيد {الوسم: النص}.
  static Map<int, String> decodeBase64(String b64) =>
      ZatcaTlv.decodeBase64(b64);
}
