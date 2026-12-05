/// تشفير روابط المشاركة الآمنة: AES-256-GCM على الجهاز، والمفتاح يسافر في
/// جزء الرابط (#) الذي لا يرسله أي متصفح إلى الخادم، فيرى الخادم نصاً مشفراً
/// فقط ولا يقدر على قراءة الفاتورة.
///
/// صيغة الحزمة المرفوعة: nonce(12) + ciphertext + mac(16) — وهي ما تفك
/// تشفيره صفحة العرض بـ WebCrypto مباشرة. نقي بلا تبعيات منصة.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

class ShareEncrypted {
  const ShareEncrypted({required this.blob, required this.keyB64u});

  /// nonce + ciphertext + mac.
  final Uint8List blob;

  /// المفتاح 32 بايت base64url بلا حشو — يوضع بعد # في الرابط.
  final String keyB64u;
}

class ShareLinkCrypto {
  ShareLinkCrypto._();

  static final AesGcm _algo = AesGcm.with256bits();
  static const int nonceLen = 12;
  static const int macLen = 16;

  static Uint8List _random(int n) {
    final r = Random.secure();
    return Uint8List.fromList(List<int>.generate(n, (_) => r.nextInt(256)));
  }

  static String b64u(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');

  static Uint8List fromB64u(String s) {
    final pad = (4 - s.length % 4) % 4;
    return Uint8List.fromList(base64Url.decode(s + '=' * pad));
  }

  /// يشفّر [plain] بمفتاح جديد عشوائي لكل مشاركة.
  static Future<ShareEncrypted> encrypt(Uint8List plain) async {
    final keyBytes = _random(32);
    final box = await _algo.encrypt(
      plain,
      secretKey: SecretKey(keyBytes),
      nonce: _random(nonceLen),
    );
    return ShareEncrypted(
      blob: Uint8List.fromList(box.concatenation()),
      keyB64u: b64u(keyBytes),
    );
  }

  /// يفك التشفير (للاختبار والتحقق؛ الصفحة تفكه في المتصفح).
  static Future<Uint8List> decrypt(Uint8List blob, String keyB64u) async {
    if (blob.length < nonceLen + macLen) {
      throw const FormatException('حزمة مشاركة قصيرة جداً');
    }
    final box = SecretBox.fromConcatenation(
      blob,
      nonceLength: nonceLen,
      macLength: macLen,
    );
    final clear = await _algo.decrypt(
      box,
      secretKey: SecretKey(fromB64u(keyB64u)),
    );
    return Uint8List.fromList(clear);
  }

  /// سر إلغاء عشوائي (16 بايت) يبقى على الجهاز، وبصمته SHA-256 فقط تُرفع.
  static String newRevokeSecret() => b64u(_random(16));

  static Future<String> revokeHash(String secret) async {
    final h = await Sha256().hash(utf8.encode(secret));
    return h.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}
