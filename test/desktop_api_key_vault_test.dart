/// اختبارات خزنة سطح المكتب المُشفَّرة (المرحلة 3 — المخاطرة 9):
/// تدوير السر عبر ملفات مشفرة AES-256-GCM، ربط AAD بمفتاح المزود،
/// القائمة البيضاء المطابقة لقناة Android، الحد الأقصى للطول،
/// فشل آمن عند العبث بالملفات، والاستمرارية عبر نسخ الخزنة.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/ai/ai_provider_kind.dart';
import 'package:fatoora/security/desktop_api_key_vault.dart';

Directory _freshDir() {
  final path =
      '${Directory.systemTemp.path}/fatoora_vault_test_'
      '${DateTime.now().microsecondsSinceEpoch}_'
      '${DateTime.now().microsecondsSinceEpoch % 9973}';
  return Directory(path);
}

DesktopFileApiKeyVault _vault(Directory dir) =>
    DesktopFileApiKeyVault(directory: () async => dir);

void main() {
  group('DesktopFileApiKeyVault — تدوير مفاتيح مزودي الذكاء', () {
    test('كتابة ثم قراءة لكل مزود مسموح', () async {
      final dir = _freshDir();
      final v = _vault(dir);
      for (final p in AiProviderKind.values) {
        await v.writeKey(p, 'secret-${p.storageKey}-123');
        expect(await v.readKey(p), 'secret-${p.storageKey}-123');
        expect(await v.hasKey(p), isTrue);
      }
      dir.deleteSync(recursive: true);
    });

    test('المفتاح الرئيسي يُعاد استخدامه عبر نسخ الخزنة', () async {
      final dir = _freshDir();
      final v1 = _vault(dir);
      await v1.writeKey(AiProviderKind.gemini, 'gemini-key-abc');
      final master1 = File('${dir.path}/vault.master').readAsBytesSync();

      final v2 = _vault(dir);
      expect(await v2.readKey(AiProviderKind.gemini), 'gemini-key-abc');
      final master2 = File('${dir.path}/vault.master').readAsBytesSync();
      // نفس المفتاح الرئيسي — لم يُعَد توليده.
      expect(master2.length, master1.length);
      expect(master2.sublist(6).join(','), master1.sublist(6).join(','));

      dir.deleteSync(recursive: true);
    });

    test('الكتابة فوق المفتاح تحل محل القديم', () async {
      final dir = _freshDir();
      final v = _vault(dir);
      await v.writeKey(AiProviderKind.openRouter, 'old');
      await v.writeKey(AiProviderKind.openRouter, 'new-value');
      expect(await v.readKey(AiProviderKind.openRouter), 'new-value');
      dir.deleteSync(recursive: true);
    });

    test('الحذف يزيل السر نهائياً', () async {
      final dir = _freshDir();
      final v = _vault(dir);
      await v.writeKey(AiProviderKind.gemini, 'x');
      await v.deleteKey(AiProviderKind.gemini);
      expect(await v.hasKey(AiProviderKind.gemini), isFalse);
      expect(await v.readKey(AiProviderKind.gemini), isNull);
      dir.deleteSync(recursive: true);
    });

    test('قائمة بيضاء صارمة: مزود غير مسموح يُرفض', () async {
      final dir = _freshDir();
      final v = _vault(dir);
      await expectLater(
        v
            .writeKey(AiProviderKind.gemini, 'ok')
            .then(
              (_) => DesktopEncryptedSecretStore(
                directory: () async => dir,
              ).write('telegram', 'leak'),
            ),
        throwsA(isA<ArgumentError>()),
      );
      dir.deleteSync(recursive: true);
    });

    test('الحد الأقصى للطول 4096 يُفرض', () async {
      final dir = _freshDir();
      final v = _vault(dir);
      await expectLater(
        v.writeKey(AiProviderKind.gemini, 'k' * 4097),
        throwsA(isA<ArgumentError>()),
      );
      // 4096 يمر.
      await v.writeKey(AiProviderKind.gemini, 'k' * 4096);
      expect((await v.readKey(AiProviderKind.gemini))!.length, 4096);
      dir.deleteSync(recursive: true);
    });

    test('العبث بالملف يفشل بأمان: null وحذف تلقائي', () async {
      final dir = _freshDir();
      final v = _vault(dir);
      await v.writeKey(AiProviderKind.gemini, 'precious');
      final f = File('${dir.path}/vault.key.gemini');
      final bytes = f.readAsBytesSync();
      // قلب بايت داخل النص المشفر (بعد magic 6 + nonce 12).
      bytes[18] = bytes[18] ^ 0xFF;
      f.writeAsBytesSync(bytes);
      expect(await v.readKey(AiProviderKind.gemini), isNull);
      expect(await v.hasKey(AiProviderKind.gemini), isFalse);
      // الملف التالف حُذف — مساحة نظيفة لإعادة الإدخال.
      expect(f.existsSync(), isFalse);
      dir.deleteSync(recursive: true);
    });

    test('ملف بصمة تالفة يُعامل كغائب', () async {
      final dir = _freshDir();
      final v = _vault(dir);
      await v.writeKey(AiProviderKind.gemini, 'v');
      final f = File('${dir.path}/vault.key.gemini');
      final bytes = f.readAsBytesSync();
      bytes[2] = 88; // كسر magic.
      f.writeAsBytesSync(bytes);
      expect(await v.readKey(AiProviderKind.gemini), isNull);
      dir.deleteSync(recursive: true);
    });
  });

  group('DesktopFileZatcaKeyStore — أسرار ZATCA مكتبياً', () {
    test('كتابة وقراءة وحذف خامة المفتاح', () async {
      final dir = _freshDir();
      final s = DesktopFileZatcaKeyStore(directory: () async => dir);
      const json = '{"privateKey":"xxx","publicKey":"yyy"}';
      await s.write(json);
      expect(await s.read(), json);
      expect(await s.has(), isTrue);
      await s.delete();
      expect(await s.has(), isFalse);
      dir.deleteSync(recursive: true);
    });

    test('قناتا zatca و zatca_csid معزولتان', () async {
      final dir = _freshDir();
      final key = DesktopFileZatcaKeyStore(directory: () async => dir);
      final csid = DesktopFileZatcaKeyStore(
        provider: 'zatca_csid',
        directory: () async => dir,
      );
      await key.write('KEY-MATERIAL');
      await csid.write('CSID-MATERIAL');
      expect(await key.read(), 'KEY-MATERIAL');
      expect(await csid.read(), 'CSID-MATERIAL');
      dir.deleteSync(recursive: true);
    });

    test('AAD يمنع تبديل ملف المزود بين الخزنتين', () async {
      final dir = _freshDir();
      final key = DesktopFileZatcaKeyStore(directory: () async => dir);
      await key.write('REAL-KEY');
      // نقل ملف zatca إلى اسم zatca_csid — AAD يجب أن يكشف التبديل.
      final src = File('${dir.path}/vault.key.zatca');
      src.renameSync('${dir.path}/vault.key.zatca_csid');
      // كلا المسارين غير قابلين للقراءة الآن: الأصل غاب والمقصد فشل AAD.
      expect(await key.read(), isNull);
      expect(
        await DesktopFileZatcaKeyStore(
          provider: 'zatca_csid',
          directory: () async => dir,
        ).read(),
        isNull,
      );
      dir.deleteSync(recursive: true);
    });

    test('تجاوز حجم خامة ZATCA يُرفض', () async {
      final dir = _freshDir();
      final s = DesktopFileZatcaKeyStore(directory: () async => dir);
      expect(() => s.write('x' * 4097), throwsArgumentError);
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
  });

  test('القائمة البيضاء مطابقة لقائمة قناة Kotlin', () {
    expect(kDesktopSecretVaultWhitelist, {
      'gemini',
      'openrouter',
      'zatca',
      'zatca_csid',
    });
  });
}
