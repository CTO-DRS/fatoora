/// خدمة سجل الأعطال المحلي: تخزين JSON في ذاكرة التطبيق + تثبيت
/// خطافات الالتقاط (FlutterError وPlatformDispatcher) بحيث لا يفلت
/// أي عطل دون تسجيله محلياً.
///
/// كل عمليات الخدمة تلتهم أخطاءها الخاصة بأمان — تتبع الأعطال لا
/// يُصبح هو نفسه مصدر عطل، ولا يوقف بدء التطبيق أبداً.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../diagnostics/crash_log_engine.dart';
import '../services/store_profile_service.dart';
import '../utils/app_meta.dart';

/// واجهة تخزين قابلة للحقن (الافتراضي ملف، والاختبارات ذاكرة).
abstract class CrashLogPersistence {
  /// قراءة محتوى السجل الخام — null إن لم يوجد ملف.
  Future<String?> read();

  /// كتابة المحتوى كاملاً (استبدال).
  Future<void> write(String content);
}

/// التخزين الافتراضي: ملف JSON داخل مجلد دعم التطبيق
/// `crash_reports/crash_log.json`.
class FileCrashLogPersistence implements CrashLogPersistence {
  FileCrashLogPersistence({this.fileName = 'crash_log.json'});

  final String fileName;
  File? _cachedFile;

  Future<File> _file() async {
    final cached = _cachedFile;
    if (cached != null) return cached;
    final dir = await getApplicationSupportDirectory();
    final folder = Directory('${dir.path}/crash_reports');
    if (!await folder.exists()) {
      await folder.create(recursive: true);
    }
    final file = File('${folder.path}/$fileName');
    _cachedFile = file;
    return file;
  }

  @override
  Future<String?> read() async {
    try {
      final file = await _file();
      if (!await file.exists()) return null;
      return await file.readAsString();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String content) async {
    try {
      final file = await _file();
      await file.writeAsString(content, flush: true);
    } catch (_) {
      // تعذر التخزين — لا يُثار خطأ من متتبع الأعطال نفسه.
    }
  }
}

/// خدمة سجل الأعطال — مفردة واحدة في التطبيق.
class CrashLogService {
  CrashLogService(this.persistence, {this.limit = kCrashLogDefaultLimit});

  /// المفردة المستخدمة في التطبيق.
  static final CrashLogService instance = CrashLogService(
    FileCrashLogPersistence(),
  );

  final CrashLogPersistence persistence;
  final int limit;

  bool _installed = false;

  /// عدّاد تسلسلي لضمان تفرد المعرف حتى لو التُقط عطلان في اللحظة
  /// نفسها (خطأ واجهة + خطأ غير معالج في اللفة نفسها مثلاً).
  int _sequence = 0;

  /// تحميل السجلات (مرتبة الأحدث أولاً ومحدودة العدد) — أي فشل
  /// في القراءة يعود بقائمة فارغة ولا يُثار خطأ.
  Future<List<CrashEntry>> load() async {
    try {
      final raw = await persistence.read();
      if (raw == null) return const [];
      return CrashLogEngine.sortAndCap(
        CrashLogEngine.parse(raw),
        limit: limit,
      );
    } catch (_) {
      return const [];
    }
  }

  /// إضافة سجل مع الالتزام بالحد الأقصى ثم الكتابة.
  Future<void> add(CrashEntry entry) async {
    try {
      final existing = await load();
      final updated = CrashLogEngine.sortAndCap(
        [...existing, entry],
        limit: limit,
      );
      await persistence.write(CrashLogEngine.serialize(updated));
    } catch (_) {
      // أمان تام — لا استثناء من متتبع الأعطال.
    }
  }

  /// تسجيل عطل من الاستثناء الملتقط مباشرة (يبني السجل بالسياق
  /// الحالي: الإصدار والمتجر النشط). المعرف يتضمن عدّاداً تسلسلياً
  /// يضمن التفرد داخل الجلسة حتى مع تطابق اللحظة بالمللي.
  ///
  /// ملاحظة (معروفة ومقبولة): عمليات الإضافة المتزامنة تنفّذ
  /// قراءة-كتابة دون قفل — تتبع الأعطال "أفضل جهد"، وفقد سجل واحد
  /// في سباق نادر أهون من قفل يحمل الخيط أثناء عطل حقيقي.
  Future<void> record({
    required CrashSource source,
    required Object error,
    StackTrace? stackTrace,
    String? storeId,
    DateTime? now,
  }) {
    final entry = CrashLogEngine.create(
      source: source,
      error: error,
      stackTrace: stackTrace,
      appVersion: AppMeta.version,
      storeId: storeId ?? StoreProfileService.activeStoreId,
      now: now,
      sequence: ++_sequence,
    );
    return add(entry);
  }

  /// نص التقرير القابل للنسخ من السجلات المحفوظة حالياً.
  Future<String> reportText() async {
    final entries = await load();
    return CrashLogEngine.buildReportText(entries, appVersion: AppMeta.version);
  }

  /// مسح كل السجلات المحفوظة.
  Future<void> clear() async {
    try {
      await persistence.write(CrashLogEngine.serialize(const []));
    } catch (_) {
      // أمان تام.
    }
  }

  /// تثبيت خطافات الالتقاط — مرة واحدة فقط، آمنة للاستدعاء المتكرر.
  /// تُحفظ المعالجات السابقة وتُستدعى بعد تسجيل العطل حتى لا تُكسر
  /// سلوكيات قائمة (مثل عرض الأخطاء في وضع التطوير).
  void install() {
    if (_installed) return;
    _installed = true;

    final previousFlutterError = FlutterError.onError;
    FlutterError.onError = (details) {
      try {
        _unawaited(
          record(
            source: CrashSource.flutterError,
            error: details.exception,
            stackTrace: details.stack,
          ),
        );
      } catch (_) {
        // أمان تام.
      }
      previousFlutterError?.call(details);
      if (previousFlutterError == null) {
        FlutterError.presentError(details);
      }
    };

    final previousDispatcherError = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (error, stack) {
      try {
        _unawaited(
          record(
            source: CrashSource.platformError,
            error: error,
            stackTrace: stack,
          ),
        );
      } catch (_) {
        // أمان تام.
      }
      final handled = previousDispatcherError?.call(error, stack) ?? false;
      return handled;
    };
  }
}

/// إطلاق مستقبلي دون انتظار — بديل مبسط لـ `unawaited` من dart:async
/// لتقليل الاعتماديات المستوردة في هذا الملف.
void _unawaited(Future<void> future) {
  future.catchError((_) {
    // أمان تام — أخطاء التسجيل تُبتلع.
  });
}
