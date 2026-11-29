/// خدمة التشفير: نسخ احتياطية مشفرة AES-256-GCM مع اشتقاق مفتاح PBKDF2.
///
/// المبادئ:
/// - مفتاح مشتق من كلمة مرور المستخدم (لا يُخزن المفتاح الصريح).
/// - Salt عشوائي 16 بايت لكل نسخة.
/// - Nonce عشوائي 12 بايت لكل تشفير.
/// - مصادقة AEAD (GCM) تتحقق من سلامة البيانات عند الفك تلقائياً.
/// - صيغة الملف المغلف: magic + salt + nonce + ciphertext.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// خدمة التشفير (نقية قابلة للاختبار).
class CryptoService {
  CryptoService._();

  /// خوارزمية AES-256-GCM من حزمة cryptography النقية.
  static final AesGcm _algo = AesGcm.with256bits();

  /// اشتقاق مفتاح PBKDF2-HMAC-SHA256 (210,000 تكرار — معيار 2024+).
  static final Pbkdf2 _kdf = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: 210000,
    bits: 256,
  );

  /// البصمة المميزة لملفات النسخ المشفرة (FATOORA-ENC).
  static const String magic = 'FTRENC1';
  static const int _saltLen = 16;
  static const int _nonceLen = 12;

  /// تشفير نص JSON إلى ملف مغلف جاهز للحفظ/المشاركة.
  ///
  /// يعيد بايتات: magic + salt + nonce + ciphertext(AES-GCM).
  static Future<Uint8List> encryptBytes(
    Uint8List plain,
    String password,
  ) async {
    // ملح عشوائي آمن (Random.secure كافٍ للملح والـ nonce هنا).
    final rnd = Random.secure();
    final salt16 = Uint8List.fromList(
      List<int>.generate(_saltLen, (_) => rnd.nextInt(256)),
    );
    final secretKey = await _kdf.deriveKeyFromPassword(
      password: password,
      nonce: salt16,
    );
    final nonce = Uint8List.fromList(
      List<int>.generate(_nonceLen, (_) => rnd.nextInt(256)),
    );
    final secretBox = await _algo.encrypt(
      plain,
      secretKey: secretKey,
      nonce: nonce,
    );
    final out = BytesBuilder();
    out.add(utf8.encode(magic));
    out.add(salt16);
    out.add(secretBox.nonce);
    out.add(secretBox.cipherText);
    out.add(secretBox.mac.bytes);
    return out.toBytes();
  }

  /// فك التشفير والتحقق من سلامة البيانات.
  ///
  /// يفشل بكلمة مرور خاطئة أو ملف تالف (mac mismatch).
  static Future<Uint8List> decryptBytes(
    Uint8List encrypted,
    String password,
  ) async {
    final magicBytes = utf8.encode(magic);
    if (encrypted.length < magicBytes.length + _saltLen + _nonceLen + 16) {
      throw const FormatException('الملف قصير جداً أو غير مغلف');
    }
    for (var i = 0; i < magicBytes.length; i++) {
      if (encrypted[i] != magicBytes[i]) {
        throw const FormatException('الملف ليس نسخة فاتورة مشفرة');
      }
    }
    var offset = magicBytes.length;
    final salt = encrypted.sublist(offset, offset + _saltLen);
    offset += _saltLen;
    final nonce = encrypted.sublist(offset, offset + _nonceLen);
    offset += _nonceLen;
    // الباقي: ciphertext + mac (16 بايت في النهاية).
    final cipherText = encrypted.sublist(offset, encrypted.length - 16);
    final mac = encrypted.sublist(encrypted.length - 16);

    final secretKey = await _kdf.deriveKeyFromPassword(
      password: password,
      nonce: salt,
    );
    final secretBox = SecretBox(
      cipherText,
      nonce: nonce,
      mac: Mac(mac),
    );
    try {
      final plain = await _algo.decrypt(
        secretBox,
        secretKey: secretKey,
      );
      return Uint8List.fromList(plain);
    } catch (_) {
      throw const FormatException(
        'كلمة المرور خاطئة أو الملف تالف — فشل التحقق من السلامة',
      );
    }
  }

  /// تشفير نص مباشر.
  static Future<Uint8List> encryptText(String text, String password) =>
      encryptBytes(Uint8List.fromList(utf8.encode(text)), password);

  /// فك نص مباشر.
  static Future<String> decryptText(Uint8List data, String password) async {
    final plain = await decryptBytes(data, password);
    return utf8.decode(plain);
  }

  /// توليد بصمة تحقق سريعة (SHA-256 truncated hex) لملف نسخة.
  static Future<String> checksum(Uint8List data) async {
    final h = Sha256();
    final digest = await h.hash(data);
    return digest.bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join()
        .substring(0, 16);
  }
}
