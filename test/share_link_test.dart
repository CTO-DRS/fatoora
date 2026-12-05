// اختبارات روابط المشاركة الآمنة: تشفير وفك، تخزين محلي، وحالات فشل —
// كلها بلا شبكة (نقل مزيف) لأن التحقق الحي موثق في e2e.mjs على الخادم الحقيقي.

import 'dart:convert';
import 'dart:typed_data';

import 'package:fatoora/sharing/share_link_crypto.dart';
import 'package:fatoora/sharing/share_link_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeTransport implements ShareTransport {
  final List<Uint8List> uploaded = [];
  final List<String> revoked = [];
  bool failRevoke = false;

  @override
  Future<UploadResult> upload({
    required Uint8List blob,
    required String revokeHash,
    required int days,
  }) async {
    uploaded.add(blob);
    return UploadResult(
      id: 'T_${uploaded.length}',
      // الخادم يرجع exp بثواني epoch (مثل الخادم الحقيقي: now + days*86400).
      expSeconds: DateTime.now().millisecondsSinceEpoch ~/ 1000 + days * 86400,
    );
  }

  @override
  Future<bool> revoke({required String id, required String secret}) async {
    if (failRevoke) {
      throw const ShareLinkException('تعذر إلغاء الرابط (رمز 500)');
    }
    revoked.add(id);
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ShareLinkCrypto', () {
    test('يشفّر ويفك بلا فقد (رحلة ذهاب وعودة)', () async {
      final plain = Uint8List.fromList(
        utf8.encode('فاتورة تجريبية %PDF-1.7 مبلغ 115'),
      );
      final enc = await ShareLinkCrypto.encrypt(plain);
      expect(enc.blob.length, plain.length + 12 + 16);
      expect(enc.keyB64u.contains('='), isFalse);
      final back = await ShareLinkCrypto.decrypt(enc.blob, enc.keyB64u);
      expect(back, plain);
    });

    test('بايت واحد مختلف في المفتاح يفشل فك التشفير', () async {
      final plain = Uint8List.fromList(List<int>.generate(64, (i) => i));
      final enc = await ShareLinkCrypto.encrypt(plain);
      final key = ShareLinkCrypto.fromB64u(enc.keyB64u);
      key[0] ^= 1;
      expect(
        () => ShareLinkCrypto.decrypt(enc.blob, ShareLinkCrypto.b64u(key)),
        throwsA(anything),
      );
    });

    test('نص مشفر معدّل يفشل (GCM يكشف العبث)', () async {
      final plain = Uint8List.fromList(utf8.encode('بيانات سرية'));
      final enc = await ShareLinkCrypto.encrypt(plain);
      enc.blob[20] ^= 1;
      expect(
        () => ShareLinkCrypto.decrypt(enc.blob, enc.keyB64u),
        throwsA(anything),
      );
    });

    test('base64url بلا حشو يدور ذهاباً وإياباً', () {
      final raw = Uint8List.fromList(
        List<int>.generate(32, (i) => (i * 7) & 0xff),
      );
      final s = ShareLinkCrypto.b64u(raw);
      expect(s.contains('='), isFalse);
      expect(s.contains('/'), isFalse);
      expect(ShareLinkCrypto.fromB64u(s), raw);
    });

    test('بصمة الإلغاء 64 حرفاً hex ومستقرة', () async {
      final h = await ShareLinkCrypto.revokeHash('سر-ثابت');
      expect(h, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(h, await ShareLinkCrypto.revokeHash('سر-ثابت'));
    });
  });

  group('ShareLinkRecord', () {
    test('JSON يدور ويبقي الحقول', () {
      final rec = ShareLinkRecord(
        id: 'abc',
        url: 'https://cto-drs.com/f/abc#key',
        label: 'فاتورة ١٢٣',
        createdMs: 1700,
        expMs: 9999,
        revokeSecret: 's1',
      );
      final back = ShareLinkRecord.fromJson(rec.toJson());
      expect(back, isNotNull);
      expect(back!.id, rec.id);
      expect(back.url, rec.url);
      expect(back.label, rec.label);
      expect(back.expMs, rec.expMs);
      expect(rec.isExpired(DateTime.fromMillisecondsSinceEpoch(5000)), isFalse);
      expect(rec.isExpired(DateTime.fromMillisecondsSinceEpoch(10000)), isTrue);
    });

    test('JSON ناقص أو غريب يرجع null', () {
      expect(ShareLinkRecord.fromJson({'id': 'x'}), isNull);
      expect(ShareLinkRecord.fromJson('x'), isNull);
      expect(ShareLinkRecord.fromJson(null), isNull);
    });
  });

  group('ShareLinkService', () {
    late _FakeTransport transport;
    late ShareLinkService svc;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      transport = _FakeTransport();
      svc = ShareLinkService(transport: transport);
    });

    test('إنشاء رابط يرفع مشفراً ويحفظ السجل برابط #مفتاح', () async {
      final pdf = Uint8List.fromList(utf8.encode('%PDF-test'));
      final rec = await svc.createLink(pdf: pdf, label: 'فاتورة أ', days: 7);
      expect(rec.url, startsWith('https://cto-drs.com/f/T_1#'));
      expect(rec.url.contains('#'), isTrue);
      expect(transport.uploaded.single.length, greaterThan(pdf.length));
      final all = await svc.list();
      expect(all.single.id, rec.id);
      expect(all.single.label, 'فاتورة أ');
    });

    test('الملف الفارغ والأكبر من 700KB يرفضان قبل أي رفع', () async {
      expect(
        () => svc.createLink(pdf: Uint8List(0), label: 'x'),
        throwsA(isA<ShareLinkException>()),
      );
      expect(
        () => svc.createLink(pdf: Uint8List(kShareMaxPdfBytes + 1), label: 'x'),
        throwsA(isA<ShareLinkException>()),
      );
      expect(transport.uploaded, isEmpty);
    });

    test('الأيام تقيد بين 1 و30', () async {
      final pdf = Uint8List.fromList([1, 2, 3]);
      final r0 = await svc.createLink(pdf: pdf, label: 'a', days: 0);
      final r99 = await svc.createLink(pdf: pdf, label: 'b', days: 99);
      expect(r99.expMs - r0.expMs, 29 * 86400 * 1000);
    });

    test('الإلغاء يحذف السجل محلياً بعد نجاح الخادم', () async {
      final pdf = Uint8List.fromList([9]);
      final rec = await svc.createLink(pdf: pdf, label: 'x');
      await svc.revoke(rec);
      expect(transport.revoked, [rec.id]);
      expect(await svc.list(), isEmpty);
    });

    test('فشل الإلغاء يبقي السجل ويرفع الاستثناء', () async {
      final pdf = Uint8List.fromList([9]);
      final rec = await svc.createLink(pdf: pdf, label: 'x');
      transport.failRevoke = true;
      expect(() => svc.revoke(rec), throwsA(isA<ShareLinkException>()));
      expect(await svc.list(), isNotEmpty);
    });

    test('pruneExpired يزيل المنتهية ويبقي السارية', () async {
      final pdf = Uint8List.fromList([7]);
      final old = await svc.createLink(pdf: pdf, label: 'قديمة');
      await svc.createLink(pdf: pdf, label: 'جديدة');
      final prefs = await SharedPreferences.getInstance();
      final j = jsonDecode(prefs.getString('share_links_v1')!) as List;
      (j[1] as Map)['exp'] = 1; // القديمة (الثانية في القائمة) منتهية
      await prefs.setString('share_links_v1', jsonEncode(j));
      await svc.pruneExpired();
      final all = await svc.list();
      expect(all.length, 1);
      expect(all.single.id, isNot(old.id));
    });

    test('سجل تالف واحد لا يكسر القراءة', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'share_links_v1',
        jsonEncode([
          'معطل',
          {
            'id': 'ok',
            'url': 'https://cto-drs.com/f/ok#k',
            'created': 1,
            'exp': 99999999999999,
            'rs': 's',
          },
        ]),
      );
      final all = await svc.list();
      expect(all.single.id, 'ok');
    });
  });
}
