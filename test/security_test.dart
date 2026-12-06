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
  final hex = digest.bytes
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
  return '$saltHex:$hex';
}

void main() {
  group('خدمة التشفير AES-256-GCM', () {
    test('دورة تشفير وفك كاملة تحفظ البيانات', () async {
      const secret = '{"app":"fatoora","docs":[1,2,3],"arabic":"بيانات عربية"}';
      final encrypted = await CryptoService.encryptText(
        secret,
        'كلمة-سر-قوية1',
      );
      // الملف المغلف ليس نصاً مقروءاً.
      final asText = String.fromCharCodes(encrypted);
      expect(asText.contains('docs'), false);
      // البصمة موجودة.
      expect(String.fromCharCodes(encrypted.sublist(0, 7)), 'FTRENC1');
      // الفك يعيد الأصل.
      final decrypted = await CryptoService.decryptText(
        encrypted,
        'كلمة-سر-قوية1',
      );
      expect(decrypted, secret);
    });

    test('كلمة مرور خاطئة تفشل بأمان', () async {
      final encrypted = await CryptoService.encryptText(
        'بيانات حساسة',
        'password123',
      );
      expect(
        () => CryptoService.decryptText(encrypted, 'wrong-password'),
        throwsFormatException,
      );
    });

    test('ملف تالف أو قصير يرفض', () async {
      expect(
        () => CryptoService.decryptBytes(
          Uint8List.fromList([1, 2, 3]),
          'password123',
        ),
        throwsFormatException,
      );
      final ok = await CryptoService.encryptText('hello', 'password123');
      final corrupted = [...ok];
      // إتلاف بايت داخل النص المشفر.
      corrupted[corrupted.length - 20] =
          corrupted[corrupted.length - 20] ^ 0xFF;
      expect(
        () => CryptoService.decryptBytes(
          Uint8List.fromList(corrupted),
          'password123',
        ),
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
    test('تجزئة PIN بـ PBKDF2 والتحقق (تكرارات منخفضة للاختبار)', () async {
      final hash = await AppLockService.hashPin('1234', iterations: 1000);
      expect(
        hash.startsWith('pbkdf2\$1000\$'),
        true,
        reason: 'صيغة PBKDF2 الحديثة مع التكرارات المرمّزة',
      );
      expect(hash.split('\$').length, 4);
      expect(await AppLockService.verifyPin('1234', hash), true);
      expect(await AppLockService.verifyPin('4321', hash), false);
      expect(await AppLockService.verifyPin('1234', 'malformed'), false);
    });

    test('التكرارات الافتراضية للإنتاج = 210,000', () {
      expect(AppLockService.defaultIterations, 210000);
    });

    test('hashPin يرفض التكرارات الأقل من 1000', () async {
      expect(
        () => AppLockService.hashPin('1234', iterations: 500),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('ملح ثابت يعطي نفس التجزئة (للتحقق عبر الجلسات)', () async {
      final a = await AppLockService.hashPin(
        '9999',
        saltHex: 'abcd1234abcd1234',
        iterations: 1000,
      );
      final b = await AppLockService.hashPin(
        '9999',
        saltHex: 'abcd1234abcd1234',
        iterations: 1000,
      );
      expect(a, b);
    });

    test('كل تجزئة بملح عشوائي تعطي ناتجاً مختلفاً', () async {
      final a = await AppLockService.hashPin('1234', iterations: 1000);
      final b = await AppLockService.hashPin('1234', iterations: 1000);
      expect(a, isNot(b));
    });

    test('التكرارات تُرمَّز في التجزئة ويُتحقق بنفسها', () async {
      final low = await AppLockService.hashPin('1234', iterations: 1000);
      final high = await AppLockService.hashPin(
        '1234',
        saltHex: '0011223344556677',
        iterations: 5000,
      );
      expect(low.startsWith('pbkdf2\$1000\$'), isTrue);
      expect(high.startsWith('pbkdf2\$5000\$'), isTrue);
      // التحقق يعمل لكلٍّ بتكراراته.
      expect(await AppLockService.verifyPin('1234', low), true);
      expect(await AppLockService.verifyPin('1234', high), true);
    });

    test('توافق خلفي: التحقق من تجزئة SHA-256 قديمة', () async {
      final real = await _legacySha256('0001020304050607', '1234');
      expect(await AppLockService.verifyPin('1234', real), true);
      expect(await AppLockService.verifyPin('4321', real), false);
      expect(AppLockService.isLegacyPinHash(real), isTrue);
    });

    test('verifyPin يعيد false (لا استثناء) عند تلف تجزئة PBKDF2', () async {
      // تجزئة PBKDF2 بمحارف سداسية غير صالحة في الـsalt.
      const corruptedSalt = 'pbkdf2\$1000\$ZZnotHex\$aabbccdd';
      expect(await AppLockService.verifyPin('1234', corruptedSalt), isFalse);
      // تجزئة PBKDF2 بمحارف غير صالحة في الـhash.
      const corruptedHash = 'pbkdf2\$1000\$0011223344556677\$notHexAtAll';
      expect(await AppLockService.verifyPin('1234', corruptedHash), isFalse);
      // بنية مكسورة (أجزاء غير كافية).
      const broken = 'pbkdf2\$1000\$onlyone';
      expect(await AppLockService.verifyPin('1234', broken), isFalse);
      // تكرارات غير رقمية.
      const badIters = 'pbkdf2\$abc\$0011223344556677\$aabbccdd';
      expect(await AppLockService.verifyPin('1234', badIters), isFalse);
      // تكرارات أقل من 1000 (غير آمنة).
      const lowIters = 'pbkdf2\$500\$0011223344556677\$aabbccdd';
      expect(await AppLockService.verifyPin('1234', lowIters), isFalse);
    });

    test('verifyPin يعيد false عند تلف تجزئة SHA-256 قديمة', () async {
      const corrupted = 'salt:ZZnotHex';
      expect(await AppLockService.verifyPin('1234', corrupted), isFalse);
    });

    test('isLegacyPinHash يميّز القديم عن PBKDF2', () async {
      final modern = await AppLockService.hashPin('1234', iterations: 1000);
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
      final upgraded = await AppLockService.hashPin('4321', iterations: 1000);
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
      expect(
        service.shouldLock(
          autoLock: const Duration(seconds: 60),
          now: t0.add(const Duration(seconds: 30)),
        ),
        false,
      );
      // بعد دقيقتين: قفل.
      expect(
        service.shouldLock(
          autoLock: const Duration(seconds: 60),
          now: t0.add(const Duration(minutes: 2)),
        ),
        true,
      );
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
