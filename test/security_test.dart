import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/security/app_lock.dart';
import 'package:fatoora/security/crypto_service.dart';
import 'package:fatoora/services/file_service.dart';

/// يعيد بناء تجزئة SHA-256 القديمة `<saltHex>:<hashHex>` المطابقة للخوارزمية
/// قبل الترحيل إلى PBKDF2 (للتحقق من التوافق الخلفي).
Future<String> _legacySha256(String saltHex, String pin) async {
  final digest = await Sha256().hash(utf8.encode('$saltHex:$pin'));
  final hex = digest.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '$saltHex:$hex';
}

void main() {
  group('خدمة التشفير AES-256-GCM', () {
    test('دورة تشفير وفك كاملة تحفظ البيانات', () async {
      const secret = '{"app":"fatoora","docs":[1,2,3],"arabic":"بيانات عربية"}';
      final encrypted = await CryptoService.encryptText(secret, 'كلمة-سر-قوية1');
      // الملف المغلف ليس نصاً مقروءاً.
      final asText = String.fromCharCodes(encrypted);
      expect(asText.contains('docs'), false);
      // البصمة موجودة.
      expect(String.fromCharCodes(encrypted.sublist(0, 7)), 'FTRENC1');
      // الفك يعيد الأصل.
      final decrypted = await CryptoService.decryptText(encrypted, 'كلمة-سر-قوية1');
      expect(decrypted, secret);
    });

    test('كلمة مرور خاطئة تفشل بأمان', () async {
      final encrypted = await CryptoService.encryptText('بيانات حساسة', 'password123');
      expect(
        () => CryptoService.decryptText(encrypted, 'wrong-password'),
        throwsFormatException,
      );
    });

    test('ملف تالف أو قصير يرفض', () async {
      expect(
        () => CryptoService.decryptBytes(Uint8List.fromList([1, 2, 3]), 'password123'),
        throwsFormatException,
      );
      final ok = await CryptoService.encryptText('hello', 'password123');
      final corrupted = [...ok];
      // إتلاف بايت داخل النص المشفر.
      corrupted[corrupted.length - 20] = corrupted[corrupted.length - 20] ^ 0xFF;
      expect(
        () => CryptoService.decryptBytes(Uint8List.fromList(corrupted), 'password123'),
        throwsFormatException,
      );
    });

    test('كل تشفير يعطي مخرجات مختلفة (salt وnonce عشوائيان)', () async {
      final a = await CryptoService.encryptText('same-data', 'password123');
      final b = await CryptoService.encryptText('same-data', 'password123');
      expect(a.join(','), isNot(b.join(',')));
    });

    test('البصمة تحقق من الملف', () async {
      final data = await CryptoService.encryptText('check', 'password123');
      final sum = await CryptoService.checksum(data);
      expect(sum.length, 16);
      final sum2 = await CryptoService.checksum(data);
      expect(sum, sum2);
    });
  });

  group('قفل التطبيق', () {
    test('تجزئة PIN بـ PBKDF2 والتحقق', () async {
      final hash = await AppLockService.hashPin('1234');
      expect(hash.startsWith('pbkdf2\$210000\$'), true,
          reason: 'صيغة PBKDF2 الحديثة');
      expect(hash.contains('\$'), true);
      expect(await AppLockService.verifyPin('1234', hash), true);
      expect(await AppLockService.verifyPin('4321', hash), false);
      expect(await AppLockService.verifyPin('1234', 'malformed'), false);
    });

    test('ملح ثابت يعطي نفس التجزئة (للتحقق عبر الجلسات)', () async {
      final a = await AppLockService.hashPin('9999', saltHex: 'abcd1234abcd1234');
      final b = await AppLockService.hashPin('9999', saltHex: 'abcd1234abcd1234');
      expect(a, b);
    });

    test('كل تجزئة بملح عشوائي تعطي ناتجاً مختلفاً', () async {
      final a = await AppLockService.hashPin('1234');
      final b = await AppLockService.hashPin('1234');
      expect(a, isNot(b));
    });

    test('توافق خلفي: التحقق من تجزئة SHA-256 قديمة', () async {
      // نبني تجزئة قديمة فعلياً عبر خوارزمية SHA-256 القديمة المعادلة.
      final real = await _legacySha256('0001020304050607', '1234');
      expect(await AppLockService.verifyPin('1234', real), true);
      expect(await AppLockService.verifyPin('4321', real), false);
      expect(AppLockService.isLegacyPinHash(real), isTrue);
    });

    test('isLegacyPinHash يميّز القديم عن PBKDF2', () async {
      final modern = await AppLockService.hashPin('1234');
      expect(AppLockService.isLegacyPinHash(modern), isFalse);
      const legacy = 'salt:hash';
      expect(AppLockService.isLegacyPinHash(legacy), isTrue);
      expect(AppLockService.isLegacyPinHash(''), isFalse);
    });

    test('الترحيل الكسول: تجزئة قديمة تُعاد بـ PBKDF2 بعد التحقق', () async {
      final legacy = await _legacySha256('aabbccdd11223344', '4321');
      expect(AppLockService.isLegacyPinHash(legacy), isTrue);
      expect(await AppLockService.verifyPin('4321', legacy), true);
      // إعادة التجزئة تنتج صيغة PBKDF2.
      final upgraded = await AppLockService.hashPin('4321');
      expect(AppLockService.isLegacyPinHash(upgraded), isFalse);
      expect(await AppLockService.verifyPin('4321', upgraded), true);
    });

    test('قوة PIN', () {
      expect(AppLockService.pinStrength(''), 0);
      expect(AppLockService.pinStrength('12'), 1);
      expect(AppLockService.pinStrength('1234'), 2);
      expect(AppLockService.pinStrength('123456'), 3);
      expect(AppLockService.pinStrength('abc'), 0);
    });

    test('القفل التلقائي بالخمول', () {
      final service = AppLockService.instance;
      final t0 = DateTime(2026, 1, 1, 10, 0, 0);
      service.markPaused(at: t0);
      // بعد 30 ثانية مع مهلة دقيقة: لا قفل.
      expect(service.shouldLock(autoLock: const Duration(seconds: 60), now: t0.add(const Duration(seconds: 30))), false);
      // بعد دقيقتين: قفل.
      expect(service.shouldLock(autoLock: const Duration(seconds: 60), now: t0.add(const Duration(minutes: 2))), true);
      service.markActive();
    });
  });

  group('حماية حقن CSV', () {
    test('القيم الخطرة تحصل على بادئة اقتباس', () {
      expect(CsvGuard.sanitize('=SUM(A1)'), contains("'=SUM"));
      expect(CsvGuard.sanitize('+1'), startsWith("'"));
      expect(CsvGuard.sanitize('-1+cmd'), startsWith("'"));
      expect(CsvGuard.sanitize('@import'), startsWith("'"));
      expect(CsvGuard.sanitize('نص عادي'), 'نص عادي');
    });

    test('اقتباسات مزدوجة تُطوَّب', () {
      expect(CsvGuard.sanitize('he said "hi"'), 'he said ""hi""');
    });

    test('الصف الكامل مقوي', () {
      final row = CsvGuard.row(['FTR-0001', '=cmd|exec', 100]);
      expect(row, contains("'=cmd|exec"));
    });

    test('أحرف تحكم غير مرئية تُحذف', () {
      final cleaned = CsvGuard.sanitize('a\x00b\x1Fc');
      expect(cleaned, 'abc');
    });
  });
}
