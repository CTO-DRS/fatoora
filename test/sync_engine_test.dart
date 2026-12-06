import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/sync/sync_engine.dart';

void main() {
  group('SyncChannel — الأسماء والأوصاف', () {
    test('كل قناة لها label عربي', () {
      for (final c in SyncChannel.values) {
        expect(c.label, isNotEmpty, reason: 'label فارغ: $c');
      }
    });

    test('كل قناة لها description عربي', () {
      for (final c in SyncChannel.values) {
        expect(c.description, isNotEmpty, reason: 'description فارغ: $c');
      }
    });

    test('requiresConfig: supabase فقط', () {
      expect(SyncChannel.supabase.requiresConfig, isTrue);
      expect(SyncChannel.email.requiresConfig, isFalse);
      expect(SyncChannel.none.requiresConfig, isFalse);
    });

    test('isCloud: supabase فقط', () {
      expect(SyncChannel.supabase.isCloud, isTrue);
      expect(SyncChannel.email.isCloud, isFalse);
      expect(SyncChannel.none.isCloud, isFalse);
    });
  });

  group('SupabaseConfig — isValid', () {
    test('إعدادات صحيحة', () {
      const config = SupabaseConfig(
        url: 'https://xyz.supabase.co',
        anonKey: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9',
        tableName: 'invoices',
      );
      expect(config.isValid, isTrue);
    });

    test('url فارغة = غير صالح', () {
      const config = SupabaseConfig(url: '', anonKey: 'key', tableName: 't');
      expect(config.isValid, isFalse);
    });

    test('anonKey فارغ = غير صالح', () {
      const config = SupabaseConfig(
        url: 'https://xyz.supabase.co',
        anonKey: '',
        tableName: 't',
      );
      expect(config.isValid, isFalse);
    });

    test('url غير صالح (ليس URL) = غير صالح', () {
      const config = SupabaseConfig(
        url: 'not-a-url',
        anonKey: 'key',
        tableName: 't',
      );
      expect(config.isValid, isFalse);
    });

    test('tableName فارغ = غير صالح', () {
      const config = SupabaseConfig(
        url: 'https://xyz.supabase.co',
        anonKey: 'key',
        tableName: '',
      );
      expect(config.isValid, isFalse);
    });

    test('isInvalid عكس isValid', () {
      const valid = SupabaseConfig(
        url: 'https://xyz.supabase.co',
        anonKey: 'key',
        tableName: 't',
      );
      const invalid = SupabaseConfig(url: '', anonKey: '', tableName: '');
      expect(valid.isInvalid, isFalse);
      expect(invalid.isInvalid, isTrue);
    });
  });

  group('SyncEngine — computeChecksum', () {
    test('حتمي: نفس النص = نفس checksum', () {
      final c1 = SyncEngine.computeChecksum('مرحبا');
      final c2 = SyncEngine.computeChecksum('مرحبا');
      expect(c1, c2);
    });

    test('نصوص مختلفة = checksum مختلف', () {
      final c1 = SyncEngine.computeChecksum('aaa');
      final c2 = SyncEngine.computeChecksum('bbb');
      expect(c1, isNot(c2));
    });

    test('يحوي الطول', () {
      final c = SyncEngine.computeChecksum('abc');
      expect(c, contains('-3'));
    });
  });

  group('SyncEngine — buildSnapshot', () {
    test('يبني لقطة صالحة', () {
      final snap = SyncEngine.buildSnapshot(
        storeName: 'متجري',
        payload: '{"invoices":[]}',
        generatedAt: '2026-12-03T10:00:00.000',
      );
      expect(snap.storeName, 'متجري');
      expect(snap.generatedAt, '2026-12-03T10:00:00.000');
      expect(snap.payload, '{"invoices":[]}');
      expect(snap.isValid, isTrue);
    });

    test('generatedAt افتراضي = الآن', () {
      final before = DateTime.now();
      final snap = SyncEngine.buildSnapshot(storeName: 'x', payload: '{}');
      final after = DateTime.now();
      final snapTime = DateTime.parse(snap.generatedAt);
      expect(
        snapTime.isAfter(before.subtract(const Duration(seconds: 1))),
        isTrue,
      );
      expect(snapTime.isBefore(after.add(const Duration(seconds: 1))), isTrue);
    });
  });

  group('SyncEngine — validateSnapshot', () {
    test('لقطة صالحة', () {
      final snap = SyncEngine.buildSnapshot(storeName: 'x', payload: '{}');
      expect(SyncEngine.validateSnapshot(snap), isTrue);
    });

    test('لقطة بتالف payload = غير صالحة', () {
      final snap = SyncEngine.buildSnapshot(storeName: 'x', payload: '{}');
      // نعدّل payload يدوياً.
      final tampered = EmailSyncSnapshot(
        storeName: snap.storeName,
        generatedAt: snap.generatedAt,
        payload: 'tampered',
        checksum: snap.checksum, // checksum قديم.
      );
      expect(SyncEngine.validateSnapshot(tampered), isFalse);
    });
  });

  group('SyncEngine — extractPayload', () {
    test('لقطة صالحة → payload', () {
      final snap = SyncEngine.buildSnapshot(storeName: 'x', payload: 'my-data');
      expect(SyncEngine.extractPayload(snap), 'my-data');
    });

    test('لقطة تالفة → null', () {
      final tampered = EmailSyncSnapshot(
        storeName: 'x',
        generatedAt: '',
        payload: 'tampered',
        checksum: 'wrong',
      );
      expect(SyncEngine.extractPayload(tampered), isNull);
    });
  });

  group('SyncEngine — canSyncViaSupabase', () {
    test('config صالح + غير null = true', () {
      const config = SupabaseConfig(
        url: 'https://xyz.supabase.co',
        anonKey: 'key',
        tableName: 't',
      );
      expect(SyncEngine.canSyncViaSupabase(config), isTrue);
    });

    test('null = false', () {
      expect(SyncEngine.canSyncViaSupabase(null), isFalse);
    });

    test('config غير صالح = false', () {
      const config = SupabaseConfig(url: '', anonKey: '', tableName: '');
      expect(SyncEngine.canSyncViaSupabase(config), isFalse);
    });
  });

  group('EmailSyncSnapshot — toJson/fromJson', () {
    test('دورة كاملة: snapshot → json → snapshot', () {
      final original = SyncEngine.buildSnapshot(
        storeName: 'متجري',
        payload: '{"data":"test"}',
        generatedAt: '2026-12-03T10:00:00.000',
      );
      final json = original.toJson();
      final back = EmailSyncSnapshot.fromJson(json);
      expect(back, isNotNull);
      expect(back!.storeName, original.storeName);
      expect(back.generatedAt, original.generatedAt);
      expect(back.payload, original.payload);
      expect(back.checksum, original.checksum);
      expect(back.isValid, isTrue);
    });

    test('JSON تالف (ليس JSON) → null', () {
      expect(EmailSyncSnapshot.fromJson('not json'), isNull);
    });

    test('JSON بتالف checksum → null', () {
      final snap = SyncEngine.buildSnapshot(storeName: 'x', payload: '{}');
      final map = jsonDecode(snap.toJson()) as Map<String, dynamic>;
      map['checksum'] = 'wrong';
      final tamperedJson = jsonEncode(map);
      expect(EmailSyncSnapshot.fromJson(tamperedJson), isNull);
    });

    test('JSON فارغ الحقول → null (checksum لا يطابق payload الفارغ)', () {
      // payload='' + checksum='' لكن computeChecksum('')='00000000-0' ≠ ''.
      // لذا اللقطة غير صالحة وتعود null.
      expect(EmailSyncSnapshot.fromJson('{}'), isNull);
    });
  });

  group('SyncEngine — buildMailtoLink', () {
    test('رابط mailto صحيح', () {
      final snap = SyncEngine.buildSnapshot(
        storeName: 'متجري',
        payload: '{}',
        generatedAt: '2026-12-03T10:00:00.000',
      );
      final link = SyncEngine.buildMailtoLink(
        to: 'user@example.com',
        snapshot: snap,
      );
      expect(link, startsWith('mailto:user@example.com'));
      expect(link, contains('subject='));
      expect(link, contains('body='));
    });

    test('موضوع مخصص', () {
      final snap = SyncEngine.buildSnapshot(storeName: 'x', payload: '{}');
      final link = SyncEngine.buildMailtoLink(
        to: 'user@example.com',
        snapshot: snap,
        subject: 'موضوع مخصص',
      );
      expect(link, contains(Uri.encodeComponent('موضوع مخصص')));
    });

    test('موضوع افتراضي يحوي اسم المتجر', () {
      final snap = SyncEngine.buildSnapshot(
        storeName: 'متجري الخاص',
        payload: '{}',
      );
      final link = SyncEngine.buildMailtoLink(
        to: 'user@example.com',
        snapshot: snap,
      );
      expect(link, contains(Uri.encodeComponent('متجري الخاص')));
    });
  });

  group('SyncEngine — buildEmailMessage', () {
    test('رسالة تحوي اسم المتجر والتاريخ', () {
      final snap = SyncEngine.buildSnapshot(
        storeName: 'متجري',
        payload: '{}',
        generatedAt: '2026-12-03T10:00:00.000',
      );
      final msg = SyncEngine.buildEmailMessage(snap);
      expect(msg, contains('متجري'));
      expect(msg, contains('2026-12-03T10:00:00.000'));
      expect(msg, contains('BEGIN FATOORA SNAPSHOT'));
      expect(msg, contains('END FATOORA SNAPSHOT'));
    });

    test('الرسالة تحوي JSON اللقطة', () {
      final snap = SyncEngine.buildSnapshot(storeName: 'x', payload: '{}');
      final msg = SyncEngine.buildEmailMessage(snap);
      expect(msg, contains(snap.toJson()));
    });
  });
}
