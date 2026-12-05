/// خزنة سطح المكتب المُشفَّرة لمفاتيح API وأسرار ZATCA (Windows/Linux/macOS).
///
/// لماذا؟ قناة `fatoora/ai_vault` تعمل على Android فقط (Keystore Kotlin)،
/// فكل قراءة/كتابة للمفاتيح على الأجهزة المكتبية كانت تفشل صراحةً —
/// المخاطرة 9 من التدقيق: مزود الذكاء السحابي معطّل كلياً على ويندوز
/// وما بعده. (المرحلة 3)
///
/// التصميم:
/// - مفتاح رئيسي عشوائي 256 بت يُولَّد مرة واحدة في مجلد بيانات التطبيق
///   (Application Support) ويعاد استخدامه — لا يمر عبر الشبكة إطلاقاً.
/// - كل سر يُشفَّر AES-256-GCM بنفس مبدأ CryptoService: nonce عشوائي 12
///   بايت لكل كتابة، ومصادقة AEAD تربط العنصر بمفتاح مزوده (AAD) كي لا
///   يُستبدل ملف مزود بملف مزود آخر.
/// - كتابة ذرية (tmp ثم rename) وقائمة بيضاء مطابقة لقائمة قناة Kotlin:
///   gemini و openrouter و zatca و zatca_csid فقط.
/// - ملف تالف → يُحذف ويُعامل كغائب (قراءة null) بدل الانهيار، ليتيح
///   إعادة إدخال المفتاح.
///
/// ملاحظة صريحة عن مستوى الحماية: هذه حماية على مستوى مستخدم النظام
/// (مفتاح رئيسي في مجلد خاص بالمستخدم) وليست Keystore عتادياً كأندرويد؛
/// أفضل من النص الصريح بكثير — لا يوجد نص سري صريح على القرص إطلاقاً —
/// وبنفس مستوى تشفير النسخ الاحتياطية في التطبيق.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:path_provider/path_provider.dart';

import '../ai/ai_provider_kind.dart';
import '../zatca/zatca_key_store.dart';
import 'api_key_vault.dart';

/// القائمة البيضاء المسموح تخزينها — مطابقة لقائمة بيضاء Kotlin للقناة.
const Set<String> kDesktopSecretVaultWhitelist = {
  'gemini',
  'openrouter',
  'zatca',
  'zatca_csid',
};

/// المتجر المشفر العام: مفتاح رئيسي واحد + ملف مشفر لكل مزود.
///
/// يخدم كلاً من [DesktopFileApiKeyVault] ومخزن ZATCA المكتبي بنفس
/// الضمانات (تشفير AEAD + AAD + كتابة ذرية + قائمة بيضاء).
class DesktopEncryptedSecretStore {
  DesktopEncryptedSecretStore({
    required Future<Directory> Function() directory,
    Random? random,
  }) : _directory = directory,
       _random = random ?? Random.secure();

  static final AesGcm _algo = AesGcm.with256bits();

  /// المجلد الذي تُحفظ فيه الملفات (قابل للحقن للاختبارات).
  final Future<Directory> Function() _directory;

  final Random _random;

  /// البصمات المميزة: ملف المفتاح الرئيسي وملفات العناصر.
  static const List<int> _masterMagic = [70, 86, 76, 84, 77, 49]; // FVLTM1
  static const List<int> _entryMagic = [70, 86, 76, 84, 75, 49]; // FVLTK1
  static const int _masterLen = 32;
  static const int _nonceLen = 12;
  static const int _macLen = 16;

  /// الحد الأقصى لطول السر — مطابق لحد القناة على Android.
  static const int maxValueLength = 4096;

  Future<Directory> _ensureDir() async {
    final dir = await _directory();
    await dir.create(recursive: true);
    return dir;
  }

  /// المفتاح الرئيسي: يُقرأ من الملف أو يُولَّد ويُكتب مرة واحدة.
  Future<SecretKey> _masterKey() async {
    final dir = await _ensureDir();
    final f = File('${dir.path}/vault.master');
    if (f.existsSync()) {
      final bytes = f.readAsBytesSync();
      if (bytes.length == _masterMagic.length + _masterLen) {
        var ok = true;
        for (var i = 0; i < _masterMagic.length; i++) {
          if (bytes[i] != _masterMagic[i]) {
            ok = false;
            break;
          }
        }
        if (ok) {
          return SecretKey(bytes.sublist(_masterMagic.length));
        }
      }
      // ملف رئيسي تالف — يُحذف ويُعاد توليده؛ العناصر المشفرة بمفتاح
      // قديم تصبح غير قابلة للقراءة (تُعامل كغائبة) والمستخدم يعيد
      // إدخال مفاتيحه.
      f.deleteSync();
    }
    final keyBytes = Uint8List.fromList(
      List<int>.generate(_masterLen, (_) => _random.nextInt(256)),
    );
    final out = BytesBuilder();
    out.add(_masterMagic);
    out.add(keyBytes);
    // كتابة ذرية: tmp ثم rename.
    final tmp = File('${f.path}.tmp');
    tmp.writeAsBytesSync(out.toBytes(), flush: true);
    tmp.renameSync(f.path);
    return SecretKey(keyBytes);
  }

  File _entryFile(Directory dir, String providerId) =>
      File('${dir.path}/vault.key.$providerId');

  /// كتابة سر لمزود ضمن القائمة البيضاء.
  Future<void> write(String providerId, String value) async {
    _assertAllowed(providerId);
    if (value.isEmpty || value.length > maxValueLength) {
      throw ArgumentError(
        'قيمة الخزنة فارغة أو تتجاوز الحد المسموح ($maxValueLength)',
      );
    }
    final dir = await _ensureDir();
    final master = await _masterKey();
    final nonce = Uint8List.fromList(
      List<int>.generate(_nonceLen, (_) => _random.nextInt(256)),
    );
    final box = await _algo.encrypt(
      utf8.encode(value),
      secretKey: master,
      nonce: nonce,
      // AAD يربط العنصر بمفتاح مزوده — لا يمكن نقل ملف مزود إلى مزود آخر.
      aad: utf8.encode(providerId),
    );
    final out = BytesBuilder();
    out.add(_entryMagic);
    out.add(box.nonce);
    out.add(box.cipherText);
    out.add(box.mac.bytes);
    final f = _entryFile(dir, providerId);
    final tmp = File('${f.path}.tmp');
    tmp.writeAsBytesSync(out.toBytes(), flush: true);
    tmp.renameSync(f.path);
  }

  /// قراءة سر — null إن غاب أو تلف الملف (يُحذف التالف تلقائياً).
  Future<String?> read(String providerId) async {
    _assertAllowed(providerId);
    final dir = await _ensureDir();
    final f = _entryFile(dir, providerId);
    if (!f.existsSync()) return null;
    final bytes = f.readAsBytesSync();
    final headerLen = _entryMagic.length + _nonceLen + _macLen;
    if (bytes.length <= headerLen) {
      f.deleteSync();
      return null;
    }
    for (var i = 0; i < _entryMagic.length; i++) {
      if (bytes[i] != _entryMagic[i]) {
        f.deleteSync();
        return null;
      }
    }
    var offset = _entryMagic.length;
    final nonce = bytes.sublist(offset, offset + _nonceLen);
    offset += _nonceLen;
    final cipherText = bytes.sublist(offset, bytes.length - _macLen);
    final mac = bytes.sublist(bytes.length - _macLen);
    final master = await _masterKey();
    try {
      final plain = await _algo.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: Mac(mac)),
        secretKey: master,
        aad: utf8.encode(providerId),
      );
      return utf8.decode(plain);
    } catch (_) {
      // ملف تالف أو مفتاح رئيسي تغيّر — يُحذف ليتيح إعادة الإدخال.
      f.deleteSync();
      return null;
    }
  }

  Future<void> delete(String providerId) async {
    _assertAllowed(providerId);
    final dir = await _ensureDir();
    final f = _entryFile(dir, providerId);
    if (f.existsSync()) f.deleteSync();
  }

  static void _assertAllowed(String providerId) {
    if (!kDesktopSecretVaultWhitelist.contains(providerId)) {
      throw ArgumentError(
        'مزود غير مسموح في الخزنة المكتبية: $providerId '
        '(القائمة البيضاء: ${kDesktopSecretVaultWhitelist.join(", ")})',
      );
    }
  }
}

/// المجلد الافتراضي للخزنة المكتبية — بيانات التطبيق الخاصة بالمستخدم.
Future<Directory> defaultDesktopVaultDirectory() async {
  final support = await getApplicationSupportDirectory();
  return Directory('${support.path}/vault');
}

/// خزنة مفاتيح API على الأجهزة المكتبية.
class DesktopFileApiKeyVault implements ApiKeyVault {
  DesktopFileApiKeyVault({
    Future<Directory> Function()? directory,
    Random? random,
  }) : _store = DesktopEncryptedSecretStore(
         directory: directory ?? defaultDesktopVaultDirectory,
         random: random,
       );

  final DesktopEncryptedSecretStore _store;

  @override
  Future<void> writeKey(AiProviderKind provider, String key) =>
      _store.write(provider.storageKey, key);

  @override
  Future<String?> readKey(AiProviderKind provider) =>
      _store.read(provider.storageKey);

  @override
  Future<bool> hasKey(AiProviderKind provider) async =>
      await _store.read(provider.storageKey) != null;

  @override
  Future<void> deleteKey(AiProviderKind provider) =>
      _store.delete(provider.storageKey);
}

/// خزنة أسرار ZATCA على الأجهزة المكتبية — نفس آلية التشفير المكتبية
/// بمفتاحي مزود مستقلين ('zatca' و'zatca_csid') مطابقين لقناة Android.
class DesktopFileZatcaKeyStore implements ZatcaKeyStore {
  DesktopFileZatcaKeyStore({
    this.provider = 'zatca',
    Future<Directory> Function()? directory,
    Random? random,
  }) : _store = DesktopEncryptedSecretStore(
         directory: directory ?? defaultDesktopVaultDirectory,
         random: random,
       );

  final String provider;

  final DesktopEncryptedSecretStore _store;

  @override
  Future<void> write(String keyMaterialJson) {
    if (keyMaterialJson.length > DesktopEncryptedSecretStore.maxValueLength) {
      throw ArgumentError('خامة مفتاح ZATCA تتجاوز حجم الخزنة المسموح');
    }
    return _store.write(provider, keyMaterialJson);
  }

  @override
  Future<String?> read() => _store.read(provider);

  @override
  Future<bool> has() async => await _store.read(provider) != null;

  @override
  Future<void> delete() => _store.delete(provider);
}
