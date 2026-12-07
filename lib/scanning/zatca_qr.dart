/// قراءة رمز QR للفاتورة الإلكترونية السعودية (ZATCA، المرحلة الأولى): TLV بترميز Base64.
/// نقي بلا Flutter ويعمل دون إنترنت.
library;

import 'dart:convert';
import 'dart:typed_data';

class ZatcaQr {
  const ZatcaQr({
    required this.seller,
    required this.vatNumber,
    required this.timestamp,
    required this.total,
    required this.vat,
  });

  final String seller;
  final String vatNumber;

  /// كما في الرمز (ISO 8601 غالباً).
  final String timestamp;
  final double? total;
  final double? vat;

  /// التاريخ بصيغة YYYY-MM-DD إن أمكن.
  String get dateIso {
    final d = DateTime.tryParse(timestamp);
    return d == null ? '' : d.toIso8601String().substring(0, 10);
  }

  /// الرقم الضريبي سعودي صالح الشكل: 15 رقماً يبدأ وينتهي بـ 3.
  bool get vatNumberLooksValid =>
      RegExp(r'^3\d{13}3$').hasMatch(vatNumber.trim());

  /// فحص تماسك المبالغ: الضريبة لا تتجاوز الإجمالي وتقارب 15% من الأساس عادةً.
  bool get amountsConsistent {
    final t = total, v = vat;
    if (t == null || v == null || t <= 0 || v < 0 || v > t) return false;
    final base = t - v;
    return base > 0 && (v / base - 0.15).abs() < 0.02;
  }

  /// يفك نص QR (Base64 TLV). يعيد null إن لم يكن رمز فاتورة سعودية.
  static ZatcaQr? decode(String raw) {
    final cleaned = raw.trim().replaceAll(RegExp(r'\s+'), '');
    if (cleaned.length < 20) return null;
    Uint8List bytes;
    try {
      bytes = base64.decode(base64.normalize(cleaned));
    } catch (_) {
      return null;
    }
    final tags = <int, Uint8List>{};
    var i = 0;
    while (i + 2 <= bytes.length) {
      final tag = bytes[i];
      var len = bytes[i + 1];
      i += 2;
      if (len == 0 || i + len > bytes.length) return null;
      tags[tag] = Uint8List.sublistView(bytes, i, i + len);
      i += len;
    }
    if (i != bytes.length) return null;
    String s(int t) {
      final b = tags[t];
      if (b == null) return '';
      try {
        return utf8.decode(b);
      } catch (_) {
        return '';
      }
    }

    // الوسوم 1-5 إلزامية في المرحلة الأولى.
    if (s(1).isEmpty || s(2).isEmpty || s(3).isEmpty) return null;
    return ZatcaQr(
      seller: s(1),
      vatNumber: s(2),
      timestamp: s(3),
      total: double.tryParse(s(4)),
      vat: double.tryParse(s(5)),
    );
  }

  /// يبني نص QR (للاختبارات ولتوليد رموز).
  static String encode({
    required String seller,
    required String vatNumber,
    required String timestamp,
    required String total,
    required String vat,
  }) {
    final out = BytesBuilder();
    void put(int tag, String v) {
      final b = utf8.encode(v);
      out
        ..addByte(tag)
        ..addByte(b.length)
        ..add(b);
    }

    put(1, seller);
    put(2, vatNumber);
    put(3, timestamp);
    put(4, total);
    put(5, vat);
    return base64.encode(out.toBytes());
  }
}
