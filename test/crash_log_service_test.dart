import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/diagnostics/crash_log_engine.dart';
import 'package:fatoora/services/crash_log_service.dart';

/// تخزين ذاكرة للاختبار.
class _MemoryCrashLogPersistence implements CrashLogPersistence {
  String? content;

  @override
  Future<String?> read() async => content;

  @override
  Future<void> write(String content) async {
    this.content = content;
  }
}

void main() {
  group('CrashLogService — التخزين', () {
    test('add يكتب السجل في التخزين ويقرأه مرة أخرى بالحقول نفسها', () async {
      final storage = _MemoryCrashLogPersistence();
      final service = CrashLogService(storage, limit: 5);
      await service.add(
        CrashLogEngine.create(
          source: CrashSource.flutterError,
          error: 'عطل التخزين الأول',
          appVersion: '0.3.24',
          storeId: 'default',
          now: DateTime(2026, 2, 2),
        ),
      );
      expect(storage.content, isNotNull);
      final loaded = await service.load();
      expect(loaded.length, 1);
      expect(loaded.first.title, contains('عطل التخزين الأول'));
      expect(loaded.first.appVersion, '0.3.24');
    });

    test('الحد الأقصى للسجل يُلزَم عند الإضافة — الأقدم يُحذف', () async {
      final storage = _MemoryCrashLogPersistence();
      final service = CrashLogService(storage, limit: 3);
      for (var i = 1; i <= 5; i++) {
        await service.add(
          CrashLogEngine.create(
            source: CrashSource.platformError,
            error: 'عطل رقم $i',
            now: DateTime(2026, 1, i),
          ),
        );
      }
      final loaded = await service.load();
      expect(loaded.length, 3);
      // الأحدث أولاً: 5، 4، 3.
      expect(loaded.first.title, contains('عطل رقم 5'));
      expect(loaded.last.title, contains('عطل رقم 3'));
    });

    test('clear يفرّغ السجل تماماً', () async {
      final storage = _MemoryCrashLogPersistence();
      final service = CrashLogService(storage);
      await service.add(
        CrashLogEngine.create(
          source: CrashSource.platformError,
          error: 'عطل',
          now: DateTime(2026),
        ),
      );
      await service.clear();
      expect(await service.load(), isEmpty);
    });

    test('القراءة من ملف تالف تعود فارغة بلا استثناء', () async {
      final storage = _MemoryCrashLogPersistence()..content = '{تالف!';
      final service = CrashLogService(storage);
      expect(await service.load(), isEmpty);
    });

    test(
      'عطلان في اللحظة نفسها يعطيان معرفين مختلفين عبر العدّاد الداخلي',
      () async {
        final storage = _MemoryCrashLogPersistence();
        final service = CrashLogService(storage);
        final at = DateTime(2026, 7, 7, 15);
        await service.record(
          source: CrashSource.flutterError,
          error: 'عطل واجهة متزامن',
          now: at,
        );
        await service.record(
          source: CrashSource.platformError,
          error: 'عطل غير معالج متزامن',
          now: at,
        );
        final loaded = await service.load();
        expect(loaded.length, 2);
        expect(loaded.first.id == loaded.last.id, isFalse);
        expect(loaded.first.title, contains('عطل غير معالج متزامن'));
      },
    );

    test('reportText يبني تقريراً شاملاً من المخزون الحالي', () async {
      final storage = _MemoryCrashLogPersistence();
      final service = CrashLogService(storage);
      await service.add(
        CrashLogEngine.create(
          source: CrashSource.zoneError,
          error: 'عطل نطاق تجريبي',
          now: DateTime(2026, 4, 4),
        ),
      );
      final text = await service.reportText();
      expect(text, contains('تقرير أعطال تطبيق فاتورة'));
      expect(text, contains('عطل نطاق تجريبي'));
      expect(text, contains('عدد السجلات المحفوظة: 1'));
    });
  });

  group('CrashLogService — تثبيت الخطافات', () {
    testWidgets('install يلتقط أخطاء الواجهة عبر FlutterError.onError', (
      tester,
    ) async {
      final storage = _MemoryCrashLogPersistence();
      final service = CrashLogService(storage);
      // معالج سابق آمن (يبتلع) — بيئة الاختبار ترفض عرض الأخطاء،
      // والاختبار يتحقق من تسجيلنا للعطل قبل استدعاء السابق.
      final originalOnError = FlutterError.onError;
      FlutterError.onError = (_) {};
      service.install();

      try {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: Exception('عطل واجهة للاختبار'),
            library: 'crash_log_test',
            stack: StackTrace.current,
          ),
        );
        // تقدّم الوقت الوهمي في بيئة الاختبار لإتمام سلسلة التسجيل.
        await tester.pump(const Duration(milliseconds: 200));
        final loaded = await service.load();
        expect(loaded.length, 1);
        expect(loaded.first.source, CrashSource.flutterError);
        expect(loaded.first.title, contains('عطل واجهة للاختبار'));
      } finally {
        FlutterError.onError = originalOnError;
        await service.clear();
      }
    });

    testWidgets('install مرة ثانية لا يضاعف الخطافات', (tester) async {
      final storage = _MemoryCrashLogPersistence();
      final service = CrashLogService(storage);
      final originalOnError = FlutterError.onError;
      FlutterError.onError = (_) {};
      service.install();
      service.install();

      try {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: Exception('عطل التثبيت المزدوج'),
            library: 'crash_log_test',
          ),
        );
        // تقدّم الوقت الوهمي في بيئة الاختبار لإتمام سلسلة التسجيل.
        await tester.pump(const Duration(milliseconds: 200));
        final loaded = await service.load();
        expect(loaded.length, 1);
      } finally {
        FlutterError.onError = originalOnError;
        await service.clear();
      }
    });

    testWidgets('install يستدعي المعالج السابق بعد التسجيل', (tester) async {
      final storage = _MemoryCrashLogPersistence();
      final service = CrashLogService(storage);
      var previousCalled = false;
      final previous = FlutterError.onError;
      FlutterError.onError = (details) => previousCalled = true;
      service.install();

      try {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: Exception('تسلسل المعالجات'),
            library: 'crash_log_test',
          ),
        );
        // تقدّم الوقت الوهمي في بيئة الاختبار لإتمام سلسلة التسجيل.
        await tester.pump(const Duration(milliseconds: 200));
        expect(previousCalled, isTrue);
        expect((await service.load()).length, 1);
      } finally {
        FlutterError.onError = previous;
        await service.clear();
      }
    });
  });
}
