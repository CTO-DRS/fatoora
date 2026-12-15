import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/diagnostics/crash_log_engine.dart';

void main() {
  group('CrashLogEngine — بناء السجل', () {
    test('بناء سجل بسيط: العنوان أول سطر غير فارغ والوقت صحيح', () {
      final at = DateTime(2026, 12, 2, 10, 30);
      final entry = CrashLogEngine.create(
        source: CrashSource.flutterError,
        error: Exception('فشل تحميل البيانات'),
        appVersion: '0.3.24',
        storeId: 'default',
        now: at,
      );
      expect(entry.title, contains('فشل تحميل البيانات'));
      expect(entry.occurredAtIso, '2026-12-02T10:30:00.000');
      expect(entry.source, CrashSource.flutterError);
      expect(entry.appVersion, '0.3.24');
      expect(entry.storeId, 'default');
      expect(entry.id, contains(at.millisecondsSinceEpoch.toString()));
    });

    test('رسالة متعددة الأسطر: العنوان أول سطر فقط والتفاصيل تشمل المكدس', () {
      final entry = CrashLogEngine.create(
        source: CrashSource.platformError,
        error: StateError('السطر الأول\nالسطر الثاني'),
        stackTrace: StackTrace.current,
        now: DateTime(2026),
      );
      // Exception يسبق الرسالة بـ "Bad state: " — يكفي احتواء السطر الأول.
      expect(entry.title.contains('السطر الأول'), isTrue);
      expect(entry.title.contains('السطر الثاني'), isFalse);
      expect(entry.details, contains('السطر الأول'));
      expect(entry.details, contains('--- المكدس ---'));
    });

    test('تطبيع المحارف غير المرئية وضوابط الاتجاه', () {
      final entry = CrashLogEngine.create(
        source: CrashSource.zoneError,
        error: 'عطل\u200f مع\u202E تحويل\u0007 الاتجاه',
        now: DateTime(2026),
      );
      expect(entry.title, 'عطل مع تحويل الاتجاه');
    });

    test(
      'يحجب مفاتيح API وكلمات المرور ورموز الوصول من الرسالة والمكدس',
      () {
        final entry = CrashLogEngine.create(
          source: CrashSource.platformError,
          error:
              'HTTP 401 {"apiKey":"api-secret-123",'
              '"password":"private pass","access_token":"access-token-789"}',
          stackTrace: StackTrace.fromString(
            'Authorization: Bearer bearer-secret-456\n'
            'GET /api?key=url-key-123&retry=2\n'
            'https://svc-user:db-secret@host.test/api\n'
            'Raw keys: sk-proj-1234567890abcdef '
            'ghp_012345678901234567890123456789012345',
          ),
          now: DateTime(2026),
        );

        for (final secret in [
          'api-secret-123',
          'private pass',
          'access-token-789',
          'bearer-secret-456',
          'url-key-123',
          'db-secret',
          'sk-proj-1234567890abcdef',
          'ghp_012345678901234567890123456789012345',
        ]) {
          expect(entry.details, isNot(contains(secret)));
        }
        expect(entry.details, contains(kCrashRedactionMarker));
        expect(entry.details, contains('retry=2'));
      },
    );

    test('عطل بلا رسالة مقروءة: عنوان صريح لا نص فارغ', () {
      final entry = CrashLogEngine.create(
        source: CrashSource.platformError,
        error: '',
        now: DateTime(2026),
      );
      expect(entry.title, 'عطل غير موصوف');
    });

    test('قصّ العنوان الطويل إلى الحد مع علامة القص', () {
      final entry = CrashLogEngine.create(
        source: CrashSource.platformError,
        error: 'ط' * 500,
        now: DateTime(2026),
      );
      // القصّ يبقي الحد كاملاً ثم تُلحق علامة القص.
      expect(entry.title.startsWith('ط' * kCrashTitleMaxLength), isTrue);
      expect(entry.title.length, kCrashTitleMaxLength + '…[مقصوص]'.length);
      expect(entry.title.endsWith('…[مقصوص]'), isTrue);
    });

    test('معرفان فريدان لعدطين بنفس اللحظة عبر العدّاد', () {
      final at = DateTime(2026);
      final a = CrashLogEngine.create(
        source: CrashSource.platformError,
        error: 'أ',
        now: at,
        sequence: 1,
      );
      final b = CrashLogEngine.create(
        source: CrashSource.platformError,
        error: 'ب',
        now: at,
        sequence: 2,
      );
      expect(a.id == b.id, isFalse);
    });
  });

  group('CrashLogEngine — الترتيب والحد', () {
    CrashEntry entryOf(String iso, String id) => CrashEntry(
      id: id,
      occurredAtIso: iso,
      source: CrashSource.platformError,
      title: 'عطل',
      details: 'تفاصيل',
      appVersion: '0.3.24',
      storeId: 'default',
    );

    test('الأحدث أولاً بغض النظر عن ترتيب الإدخال', () {
      final out = CrashLogEngine.sortAndCap([
        entryOf('2026-01-01T00:00:00.000', 'a'),
        entryOf('2026-03-01T00:00:00.000', 'c'),
        entryOf('2026-02-01T00:00:00.000', 'b'),
      ]);
      expect(out.map((e) => e.id).toList(), ['c', 'b', 'a']);
    });

    test('الحد الأقصى يبقي الأحدث فقط', () {
      final entries = [
        for (var i = 1; i <= 10; i++)
          entryOf(
            '2026-01-01T00:00:${i.toString().padLeft(2, '0')}.000',
            'e$i',
          ),
      ];
      final out = CrashLogEngine.sortAndCap(entries, limit: 3);
      expect(out.length, 3);
      expect(out.map((e) => e.id).toList(), ['e10', 'e9', 'e8']);
    });

    test('التعادل بالوقت يُحسم بالمعرف نصاً — حتمية', () {
      final out = CrashLogEngine.sortAndCap([
        entryOf('2026-01-01T00:00:00.000', 'zz'),
        entryOf('2026-01-01T00:00:00.000', 'aa'),
      ]);
      expect(out.map((e) => e.id).toList(), ['zz', 'aa']);
    });
  });

  group('CrashLogEngine — التسلسل والقراءة', () {
    test('دورة serialize/parse كاملة تحفظ كل الحقول', () {
      final entry = CrashLogEngine.create(
        source: CrashSource.flutterError,
        error: 'فشل الحفظ',
        appVersion: '0.3.24',
        storeId: 'store-2',
        now: DateTime(2026, 6, 1, 9),
      );
      final raw = CrashLogEngine.serialize([entry]);
      final parsed = CrashLogEngine.parse(raw);
      expect(parsed.length, 1);
      expect(parsed.first.id, entry.id);
      expect(parsed.first.title, entry.title);
      expect(parsed.first.details, entry.details);
      expect(parsed.first.source, CrashSource.flutterError);
      expect(parsed.first.appVersion, '0.3.24');
      expect(parsed.first.storeId, 'store-2');
    });

    test('علامة الصيغة موجودة في الملف', () {
      final raw = CrashLogEngine.serialize([]);
      expect(raw, contains('crash_log_v1'));
    });

    test('قراءة متسامحة: ملف تالف يعود فارغاً بلا استثناء', () {
      expect(CrashLogEngine.parse('نص عشوائي ليس JSON'), isEmpty);
      expect(CrashLogEngine.parse('{"entries": "ليست قائمة"}'), isEmpty);
      expect(CrashLogEngine.parse('[1,2,3]'), isEmpty);
      expect(CrashLogEngine.parse(''), isEmpty);
      expect(CrashLogEngine.parse('   '), isEmpty);
    });

    test('قراءة متسامحة: سجل بلا حقول كاملة لا يُكسر', () {
      const raw =
          '{"schema": "crash_log_v1", "entries": [{"occurred_at": '
          '"2026-01-01T00:00:00.000"}]}';
      final parsed = CrashLogEngine.parse(raw);
      expect(parsed.length, 1);
      expect(parsed.first.title, '');
      expect(parsed.first.source, CrashSource.platformError);
      expect(parsed.first.occurredAtIso, '2026-01-01T00:00:00.000');
    });

    test('حقل بنوع خاطئ يسقط سجله فقط ويبقي السجلات السليمة', () {
      const raw =
          '{"entries": ['
          '{"occurred_at": "2026-01-01T00:00:00.000", "title": "سليم"},'
          '{"id": 42, "occurred_at": "2026-01-02T00:00:00.000"},'
          '{"occurred_at": 99, "title": "وقت رقمي"}'
          ']}';
      final parsed = CrashLogEngine.parse(raw);
      expect(parsed.length, 1);
      expect(parsed.first.title, 'سليم');
      expect(parsed.first.occurredAtIso, '2026-01-01T00:00:00.000');
    });

    test('العناصر غير الخرائطية داخل القائمة تُتخطى', () {
      const raw =
          '{"entries": ["نص", 42, {"occurred_at": '
          '"2026-01-01T00:00:00.000", "title": "سليم"}]}';
      final parsed = CrashLogEngine.parse(raw);
      expect(parsed.length, 1);
      expect(parsed.first.title, 'سليم');
    });

    test('السجلات القديمة والتسلسل الجديد يحجبان القيم قبل التقرير', () {
      const oldRaw =
          '{"entries":[{"id":"old","occurred_at":"2026-01-01T00:00:00.000",'
          '"title":"token: legacy-title-token",'
          '"details":"password=legacy-db-password"}]}';
      final oldEntry = CrashLogEngine.parse(oldRaw).single;
      final oldReport = CrashLogEngine.buildReportText([oldEntry]);
      expect(oldReport, contains(kCrashRedactionMarker));
      expect(oldReport, isNot(contains('legacy-title-token')));
      expect(oldReport, isNot(contains('legacy-db-password')));

      final directEntry = CrashEntry(
        id: 'direct',
        occurredAtIso: '2026-01-02T00:00:00.000',
        source: CrashSource.platformError,
        title: 'api_key=direct-api-secret',
        details: 'client_secret: direct-client-secret',
        appVersion: '0.3.24',
        storeId: 'default',
      );
      final serialized = CrashLogEngine.serialize([directEntry]);
      expect(serialized, contains(kCrashRedactionMarker));
      expect(serialized, isNot(contains('direct-api-secret')));
      expect(serialized, isNot(contains('direct-client-secret')));
    });
  });

  group('CrashLogEngine — نص التقرير', () {
    test('التقرير الفارغ يعلن الصفر صراحةً بلا ادعاءات', () {
      final text = CrashLogEngine.buildReportText([]);
      expect(text, contains('تقرير أعطال تطبيق فاتورة'));
      expect(text, contains('عدد السجلات المحفوظة: 0'));
      expect(text, contains('لا توجد أعطال محفوظة'));
    });

    test('التقرير يشمل الإصدار والعدد والعنوان والمصدر', () {
      final entry = CrashLogEngine.create(
        source: CrashSource.flutterError,
        error: 'فشل فتح قاعدة البيانات',
        appVersion: '0.3.24',
        storeId: 'default',
        now: DateTime(2026, 5, 5),
      );
      final text = CrashLogEngine.buildReportText([
        entry,
      ], appVersion: '0.3.24');
      expect(text, contains('الإصدار 0.3.24'));
      expect(text, contains('عدد السجلات المحفوظة: 1'));
      expect(text, contains('فشل فتح قاعدة البيانات'));
      expect(text, contains('خطأ واجهة (Flutter)'));
      expect(text, contains('المتجر: default'));
    });

    test('الحتمية: نفس المدخلات تعطي نفس النص بايتاً بايتاً', () {
      final entry = CrashLogEngine.create(
        source: CrashSource.platformError,
        error: 'عطل تجريبي',
        now: DateTime(2026, 3, 3, 12),
      );
      final a = CrashLogEngine.buildReportText([entry], appVersion: '0.3.24');
      final b = CrashLogEngine.buildReportText([entry], appVersion: '0.3.24');
      expect(a == b, isTrue);
    });

    test('التفاصيل الطويلة تُقص في التقرير إلى الحد المعلن', () {
      final entry = CrashEntry(
        id: 'x',
        occurredAtIso: '2026-01-01T00:00:00.000',
        source: CrashSource.platformError,
        title: 'عطل',
        details: 'د' * 5000,
        appVersion: '0.3.24',
        storeId: 'default',
      );
      final text = CrashLogEngine.buildReportText([entry]);
      expect(text, contains('…[مقصوص]'));
      // التقرير لا يتجاوز التفاصيل المقصوصة + الترويسة.
      expect(text.length, lessThan(kCrashReportDetailsMaxLength + 400));
    });
  });
}
