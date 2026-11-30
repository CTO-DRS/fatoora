/// منسّق الختم الكامل لفاتورة ZATCA المرحلة الثانية: من مستند التطبيق
/// إلى (XML، بصمة، توقيع، مفتاح عام، ختم، رمز QR) — كل ذلك محلياً دون
/// إنترنت، وخطوة الإبلاغ للبوابة منفصلة في [ZatcaReportingClient].
///
/// التسلسل القياسي:
///   1) توليد XML UBL للمستند (يرفض المسودات وأنواع المستندات غير الضريبية).
///   2) بصمة SHA-256 لبايتات XML → Base64 (الوسم 6).
///   3) توقيع ECDSA-P256-SHA256 على البصمة → Base64 خام r||s (الوسم 7).
///   4) المفتاح العام SPKI DER → Base64 (الوسم 8).
///   5) ختم التوقيع: توقيع على بايتات UTF-8 لنص الوسم 7 → Base64 خام (الوسم 9).
///   6) رمز QR بالوسوم 1-9.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../models/invoice.dart';
import 'zatca_invoice_xml.dart';
import 'zatca_qr.dart';
import 'zatca_stamp.dart';

/// نتيجة الختم الكاملة.
class ZatcaStampedInvoice {
  const ZatcaStampedInvoice({
    required this.xml,
    required this.invoiceHashB64,
    required this.signatureB64,
    required this.publicKeyB64,
    required this.stampB64,
    required this.qrB64,
  });

  /// XML UBL الكامل.
  final String xml;

  /// بصمة XML (الوسم 6).
  final String invoiceHashB64;

  /// توقيع البصمة (الوسم 7).
  final String signatureB64;

  /// المفتاح العام SPKI DER (الوسم 8).
  final String publicKeyB64;

  /// ختم التوقيع (الوسم 9).
  final String stampB64;

  /// نص رمز QR الجاهز للطباعة (Base64 لوسوم TLV).
  final String qrB64;
}

/// توليد UUID v4 (يُخزن مع المستند عند الاعتماد ليظل ثابتاً).
String zatcaNewUuid() {
  final rnd = Random.secure();
  final bytes = List<int>.generate(16, (_) => rnd.nextInt(256));
  // إصدار 4 وبتا الشكل حسب RFC 4122.
  bytes[6] = (bytes[6] & 0x0F) | 0x40;
  bytes[8] = (bytes[8] & 0x3F) | 0x80;
  final h = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-'
      '${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// ختم فاتورة كامل محلياً.
class ZatcaInvoiceBuilder {
  const ZatcaInvoiceBuilder();

  /// يختم المستند ويبني QR المرحلة الثانية.
  ///
  /// [issuedAt] وقت الإصدار (افتراضياً تاريخ المستند)؛ [key] مادة المفتاح
  /// الجهازي المخزنة في [ZatcaKeyStore] المشفرة.
  ZatcaStampedInvoice stamp({
    required InvoiceDoc doc,
    required ZatcaSeller seller,
    ZatcaBuyer? buyer,
    required String uuid,
    required ZatcaKeyMaterial key,
    DateTime? issuedAt,
  }) {
    final at = issuedAt ?? doc.date;
    final xml = ZatcaInvoiceXml.build(
      number: doc.docNumber,
      uuid: uuid,
      issuedAt: at,
      doc: doc,
      seller: seller,
      buyer: buyer,
    );

    final hashB64 = ZatcaStamp.hashXml(xml);
    final hashBytes = Uint8List.fromList(base64Decode(hashB64));
    final signatureRaw = ZatcaStamp.signRaw(key, hashBytes);
    final signatureB64 = base64Encode(signatureRaw);

    // ختم التوقيع: توقيع على بايتات UTF-8 لنص الوسم 7 نفسه.
    final stampRaw = ZatcaStamp.signRaw(
      key,
      utf8.encode(signatureB64),
    );
    final stampB64 = base64Encode(stampRaw);

    final spkiDer = ZatcaStamp.spkiDer(key);
    final publicKeyB64 = base64Encode(spkiDer);

    // تحقق ذاتي قبل التسليم: التوقيع يتحقق بمفتاحنا العام دائماً.
    final (px, py) = ZatcaStamp.publicPointFromSpki(spkiDer);
    final ok = ZatcaStamp.verifyRaw(
      x: px,
      y: py,
      message: hashBytes,
      rawSignature: signatureRaw,
    );
    if (!ok) {
      throw StateError('فشل التحقق الذاتي من التوقيع بعد الختم');
    }

    final qr = ZatcaQrPhase2.encodeBase64(
      sellerName: seller.name,
      vatNumber: seller.vatNumber,
      issuedAt: at,
      totalWithVat: doc.grandTotal,
      vatAmount: doc.vatAmount,
      crypto: ZatcaQrCrypto(
        invoiceHashB64: hashB64,
        signatureB64: signatureB64,
        publicKeyB64: publicKeyB64,
        stampB64: stampB64,
      ),
    );

    return ZatcaStampedInvoice(
      xml: xml,
      invoiceHashB64: hashB64,
      signatureB64: signatureB64,
      publicKeyB64: publicKeyB64,
      stampB64: stampB64,
      qrB64: qr,
    );
  }

  /// التحقق المستقل من توقيع مرفق برسالة (أداة فحص داخلية).
  bool verify({
    required String publicKeyB64,
    required String signatureB64,
    required List<int> message,
  }) {
    final (px, py) = ZatcaStamp.publicPointFromSpki(
      Uint8List.fromList(base64Decode(publicKeyB64)),
    );
    return ZatcaStamp.verifyRaw(
      x: px,
      y: py,
      message: message,
      rawSignature: base64Decode(signatureB64),
    );
  }
}
