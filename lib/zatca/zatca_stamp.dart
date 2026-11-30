/// الختم الرقمي لفواتير ZATCA المرحلة الثانية — بصمة SHA-256 وتوقيع ECDSA
/// على منحنى P-256، بنقية Dart عبر حزمة pointycastle (دون إنترنت).
///
/// القواعد المعتمدة:
/// - بصمة الفاتورة: SHA-256 لبايتات الـUTF-8 للـXML ثم Base64.
/// - توقيع QR (الوسم 7): ECDSA-SHA256 على بصمة الفاتورة، بصيغة خام
///   r||s (64 بايت: كل مكون 32 بايت بمحاذاة يسارية صفرية) ثم Base64.
/// - المفتاح العام (الوسم 8): DER بتركيبة SubjectPublicKeyInfo (SPKI)
///   لمنحنى prime256v1 — 91 بايتاً قياسياً — ثم Base64.
/// - ختم التوقيع (الوسم 9): توقيع ECDSA على بايتات UTF-8 لنص Base64
///   الخاص بالوسم 7 نفسه.
///
/// توليد المفتاح عشوائي آمن عبر Fortuna ببذرة من Random.secure، والمفتاح
/// الخاص يُخزن مشفراً عبر [ZatcaKeyStore] (قناة Keystore المشفرة على
/// Android) — لا يُخزن نصاً صريحاً في أي ملف.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/asn1.dart';
import 'package:pointycastle/export.dart';

/// خامة المفتاح: المركب الخاص d والمركبان العامان x و y (كل منها 32 بايتاً).
class ZatcaKeyMaterial {
  const ZatcaKeyMaterial({
    required this.d,
    required this.x,
    required this.y,
  });

  final Uint8List d;
  final Uint8List x;
  final Uint8List y;

  /// تسلسل JSON مضغوط للتخزين في الخزنة المشفرة.
  String toJson() => jsonEncode({
    'd': base64Encode(d),
    'x': base64Encode(x),
    'y': base64Encode(y),
  });

  /// استرجاع من JSON المخزن؛ يفشل بأي شكل آخر.
  static ZatcaKeyMaterial fromJson(String json) {
    final map = jsonDecode(json);
    if (map is! Map<String, dynamic>) {
      throw const FormatException('خامة مفتاح ZATCA غير صالحة');
    }
    final d = base64Decode('${map['d']}');
    final x = base64Decode('${map['x']}');
    final y = base64Decode('${map['y']}');
    if (d.isEmpty || x.isEmpty || y.isEmpty) {
      throw const FormatException('خامة مفتاح ZATCA ناقصة');
    }
    return ZatcaKeyMaterial(d: d, x: x, y: y);
  }
}

/// توقيع ECDSA خام: مركبا r و s.
class ZatcaSignatureParts {
  const ZatcaSignatureParts({required this.r, required this.s});

  final BigInt r;
  final BigInt s;

  /// التمثيل الخام r||s (كل مكون 32 بايتاً بمحاذاة يسارية).
  Uint8List toRawBytes() {
    final rB = _bigIntTo32(r);
    final sB = _bigIntTo32(s);
    final out = Uint8List(64);
    out.setRange(0, 32, rB);
    out.setRange(32, 64, sB);
    return out;
  }

  /// قراءة خام r||s (64 بايتاً) إلى مركبين.
  static ZatcaSignatureParts fromRawBytes(List<int> raw) {
    if (raw.length != 64) {
      throw ArgumentError('التوقيع الخام يجب أن يكون 64 بايتاً');
    }
    return ZatcaSignatureParts(
      r: BigInt.parse(_hex(raw.sublist(0, 32)), radix: 16),
      s: BigInt.parse(_hex(raw.sublist(32)), radix: 16),
    );
  }

  /// التمثيل DER القياسي (SEQUENCE INTEGER INTEGER) — للإرسال الرسمي.
  Uint8List toDer() {
    final seq = ASN1Sequence()
      ..add(ASN1Integer(r))
      ..add(ASN1Integer(s));
    return seq.encode();
  }

  /// قراءة توقيع DER إلى مركبين.
  static ZatcaSignatureParts fromDer(Uint8List der) {
    final seq = ASN1Sequence.fromBytes(der);
    final elements = seq.elements;
    if (elements == null || elements.length < 2) {
      throw const FormatException('توقيع DER غير صالح');
    }
    final r = (elements[0] as ASN1Integer).integer!;
    final s = (elements[1] as ASN1Integer).integer!;
    return ZatcaSignatureParts(r: r, s: s);
  }
}

/// عمليات الختم: البصمة والتوقيع والتحقق وبناء المفتاح العام DER.
class ZatcaStamp {
  const ZatcaStamp._();

  static final ECDomainParameters _domain = ECDomainParameters('prime256v1');

  /// بصمة الفاتورة: SHA-256 ثم Base64.
  static String hashXml(String xml) {
    final digest = SHA256Digest().process(
      Uint8List.fromList(utf8.encode(xml)),
    );
    return base64Encode(digest);
  }

  /// توليد زوج مفاتيح P-256 جديد بعشوائية آمنة.
  static ZatcaKeyMaterial generateKeyMaterial() {
    final generator = ECKeyGenerator()
      ..init(ParametersWithRandom(
        ECKeyGeneratorParameters(_domain),
        _fortuna(),
      ));
    final pair = generator.generateKeyPair();
    final priv = pair.privateKey as ECPrivateKey;
    final pub = pair.publicKey as ECPublicKey;

    return ZatcaKeyMaterial(
      d: _bigIntTo32(priv.d!),
      x: _bigIntTo32(pub.Q!.x!.toBigInteger()!),
      y: _bigIntTo32(pub.Q!.y!.toBigInteger()!),
    );
  }

  /// توقيع رسالة بمادة المفتاح، ويعيد التمثيل الخام r||s.
  static Uint8List signRaw(ZatcaKeyMaterial key, List<int> message) {
    final signer = ECDSASigner(SHA256Digest());
    signer.init(
      true,
      ParametersWithRandom(
        PrivateKeyParameter<ECPrivateKey>(_privateKey(key)),
        _fortuna(),
      ),
    );
    final sig = signer.generateSignature(Uint8List.fromList(message))
        as ECSignature;
    return ZatcaSignatureParts(r: sig.r, s: sig.s).toRawBytes();
  }

  /// تحقق من توقيع خام r||s بمركبي المفتاح العام.
  static bool verifyRaw({
    required Uint8List x,
    required Uint8List y,
    required List<int> message,
    required List<int> rawSignature,
  }) {
    try {
      final parts = ZatcaSignatureParts.fromRawBytes(rawSignature);
      return verifyParts(
        x: x,
        y: y,
        message: message,
        parts: parts,
      );
    } on FormatException {
      return false;
    } on ArgumentError {
      return false;
    }
  }

  /// تحقق من مركبي توقيع مباشرة.
  static bool verifyParts({
    required Uint8List x,
    required Uint8List y,
    required List<int> message,
    required ZatcaSignatureParts parts,
  }) {
    final verifier = ECDSASigner(SHA256Digest());
    verifier.init(
      false,
      PublicKeyParameter<ECPublicKey>(_publicKey(x, y)),
    );
    return verifier.verifySignature(
      Uint8List.fromList(message),
      ECSignature(parts.r, parts.s),
    );
  }

  /// DER للـSubjectPublicKeyInfo (SPKI) للمفتاح العام — 91 بايتاً قياسياً.
  static Uint8List spkiDer(ZatcaKeyMaterial key) {
    final point = _domain.curve.decodePoint(
      Uint8List.fromList([4, ...key.x, ...key.y]),
    );
    if (point == null) {
      throw ArgumentError('نقطة المفتاح العام غير صالحة على المنحنى');
    }
    final outer = ASN1Sequence()
      ..add(
        ASN1Sequence()
          ..add(ASN1ObjectIdentifier([1, 2, 840, 10045, 2, 1]))
          ..add(ASN1ObjectIdentifier([1, 2, 840, 10045, 3, 1, 7])),
      )
      ..add(
        ASN1BitString(
          stringValues: [4, ...key.x, ...key.y],
        ),
      );
    return outer.encode();
  }

  /// استرجاع المفتاح العام من SPKI DER (للاختبارات والمشاركة).
  static (Uint8List, Uint8List) publicPointFromSpki(Uint8List der) {
    final outer = ASN1Sequence.fromBytes(der);
    final bitString = outer.elements![1] as ASN1BitString;
    final values = bitString.stringValues!;
    if (values.isEmpty || values.first != 4) {
      throw const FormatException('نقطة المفتاح ليست بصيغة غير مضغوطة');
    }
    final rest = values.sublist(1);
    if (rest.length != 64) {
      throw const FormatException('طول نقطة المفتاح غير صالح');
    }
    return (
      Uint8List.fromList(rest.sublist(0, 32)),
      Uint8List.fromList(rest.sublist(32)),
    );
  }

  static ECPrivateKey _privateKey(ZatcaKeyMaterial key) {
    final d = BigInt.parse(_hex(key.d), radix: 16);
    if (d == BigInt.zero || d >= _domain.n) {
      throw ArgumentError('المركب الخاص خارج مدى المنحنى');
    }
    return ECPrivateKey(d, _domain);
  }

  static ECPublicKey _publicKey(Uint8List x, Uint8List y) {
    final point = _domain.curve.decodePoint(
      Uint8List.fromList([4, ...x, ...y]),
    );
    if (point == null) {
      throw ArgumentError('نقطة المفتاح العام غير صالحة على المنحنى');
    }
    return ECPublicKey(point, _domain);
  }

  /// مصدر عشوائية آمن للاستخدام في توليد المفتاح والـnonce k للتوقيع.
  static FortunaRandom _fortuna() {
    final secureRandom = FortunaRandom();
    final seedSource = Random.secure();
    final seed = Uint8List.fromList(
      List<int>.generate(32, (_) => seedSource.nextInt(256)),
    );
    secureRandom.seed(KeyParameter(seed));
    return secureRandom;
  }
}

/// تحويل BigInt إلى 32 بايتاً بمحاذاة يسارية صفرية.
Uint8List _bigIntTo32(BigInt value) {
  final hex = value.toRadixString(16).padLeft(64, '0');
  final out = Uint8List(32);
  for (var i = 0; i < 32; i++) {
    out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

String _hex(List<int> bytes) => bytes
    .map((b) => b.toRadixString(16).padLeft(2, '0'))
    .join();
