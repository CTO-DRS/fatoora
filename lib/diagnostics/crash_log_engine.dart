/// محرك تتبع الأعطال المحلي (البند 13 — إضافات).
///
/// نقي بلا أي اعتماد على Flutter أو الملفات: يبني سجلات الأعطال،
/// يرتبها ويحدّ عددها، يسلسلها بصيغة JSON متسامحة، ويبني نص تقرير
/// عربي قابل للنسخ والمشاركة. التخزين الفعلي في
/// `lib/services/crash_log_service.dart`.
library;

import 'dart:convert';

/// مصدر الالتقاط — من أين جاء العطل.
enum CrashSource { flutterError, platformError, zoneError, databaseWrite }

extension CrashSourceX on CrashSource {
  /// تسمية عربية للعرض في التقرير والقائمة.
  String get label => switch (this) {
    CrashSource.flutterError => 'خطأ واجهة (Flutter)',
    CrashSource.platformError => 'خطأ غير معالَج (Dart)',
    CrashSource.zoneError => 'خطأ نطاق غير معالَج',
    CrashSource.databaseWrite => 'فشل حفظ (قاعدة البيانات)',
  };

  String get storage => name;
}

CrashSource parseCrashSource(String value) {
  for (final s in CrashSource.values) {
    if (s.name == value) return s;
  }
  return CrashSource.platformError;
}

/// سجل عطل واحد.
class CrashEntry {
  const CrashEntry({
    required this.id,
    required this.occurredAtIso,
    required this.source,
    required this.title,
    required this.details,
    required this.appVersion,
    required this.storeId,
  });

  /// معرف فريد: لحظة الالتقاط بالمللي + عدّاد تصادم.
  final String id;

  /// لحظة الالتقاط (ISO 8601 محلي).
  final String occurredAtIso;

  /// مصدر الالتقاط.
  final CrashSource source;

  /// سطر العنصر الأول من الرسالة (مطبع ومقصوص).
  final String title;

  /// تفاصيل العطل (الرسالة الكاملة + المكدس) — مقصوصة.
  final String details;

  /// إصدار التطبيق لحظة العطل.
  final String appVersion;

  /// معرف المتجر النشط لحظة العطل (تشخيص عزل تعدد المتاجر).
  final String storeId;

  Map<String, dynamic> toMap() => {
    'id': id,
    'occurred_at': occurredAtIso,
    'source': source.storage,
    'title': title,
    'details': details,
    'app_version': appVersion,
    'store_id': storeId,
  };

  /// قراءة متسامحة: أي حقل مفقود أو تالف يعود لقيمته الافتراضية الآمنة.
  static CrashEntry fromMap(Map<String, dynamic> map) {
    final occurredAt = (map['occurred_at'] as String?)?.trim() ?? '';
    return CrashEntry(
      id: (map['id'] as String?)?.trim() ?? occurredAt,
      occurredAtIso: occurredAt,
      source: parseCrashSource((map['source'] as String?) ?? ''),
      title: CrashLogEngine._sanitize((map['title'] as String?) ?? ''),
      details: CrashLogEngine._sanitize((map['details'] as String?) ?? ''),
      appVersion: (map['app_version'] as String?)?.trim() ?? '',
      storeId: (map['store_id'] as String?)?.trim() ?? '',
    );
  }
}

/// الحد الأقصى الافتراضي لعدد السجلات المحفوظة (الأحدث تبقى).
const int kCrashLogDefaultLimit = 50;

/// أقصى طول للعنوان داخل السجل.
const int kCrashTitleMaxLength = 160;

/// أقصى طول للتفاصيل داخل السجل (الرسالة + المكدس).
const int kCrashDetailsMaxLength = 8000;

/// أقصى طول للتفاصيل داخل نص التقرير لكل سجل.
const int kCrashReportDetailsMaxLength = 1200;

/// علامة استبدال قيم الاعتماد التي حُجبت من سجل العطل.
const String kCrashRedactionMarker = '[محجوب]';

/// محرك سجل الأعطال — دوال ثابتة بلا حالة، حتمية تماماً.
class CrashLogEngine {
  CrashLogEngine._();

  /// بناء سجل من استثناء ملتقط: يطبع الفراغات، يقصّ العنوان
  /// والتفاصيل، ويولّد معرفاً فريداً حتى لو التُقط عطلان في اللحظة نفسها.
  static CrashEntry create({
    required CrashSource source,
    required Object error,
    StackTrace? stackTrace,
    String appVersion = '',
    String storeId = '',
    DateTime? now,
    int? sequence,
  }) {
    final at = now ?? DateTime.now();
    final seq = sequence ?? 0;
    final message = _sanitize(error.toString());
    final stack = _sanitize(stackTrace?.toString() ?? '');
    final detailsBuf = StringBuffer(message);
    if (stack.isNotEmpty) {
      detailsBuf
        ..writeln()
        ..write('--- المكدس ---')
        ..writeln()
        ..write(stack);
    }
    final details = _truncate(detailsBuf.toString(), kCrashDetailsMaxLength);
    return CrashEntry(
      id: '${at.toIso8601String()}_${at.millisecondsSinceEpoch}_$seq',
      occurredAtIso: at.toIso8601String(),
      source: source,
      title: _truncate(
        message
            .split('\n')
            .firstWhere(
              (l) => l.trim().isNotEmpty,
              orElse: () => 'عطل غير موصوف',
            ),
        kCrashTitleMaxLength,
      ),
      details: details,
      appVersion: appVersion.trim(),
      storeId: storeId.trim(),
    );
  }

  /// ترتيب تنازلي بالأحدث أولاً ثم قصّ إلى الحد الأقصى.
  /// التعادل بالوقت نفسه يُحسم بالمعرف نصاً لضمان الحتمية.
  static List<CrashEntry> sortAndCap(
    List<CrashEntry> entries, {
    int limit = kCrashLogDefaultLimit,
  }) {
    final sorted = [...entries]
      ..sort((a, b) {
        final byTime = b.occurredAtIso.compareTo(a.occurredAtIso);
        if (byTime != 0) return byTime;
        return b.id.compareTo(a.id);
      });
    if (sorted.length <= limit) return sorted;
    return sorted.sublist(0, limit);
  }

  /// التسلسل بصيغة JSON مع علامة صيغة — يكتبها التخزين كما هي.
  static String serialize(List<CrashEntry> entries) {
    final ordered = sortAndCap(entries);
    return const JsonEncoder.withIndent('  ').convert({
      'schema': 'crash_log_v1',
      'entries': [for (final e in ordered) _sanitizeEntry(e).toMap()],
    });
  }

  /// قراءة متسامحة: تالف أو غريب أو فارغ → قائمة فارغة أبداً لا استثناء.
  static List<CrashEntry> parse(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return const [];
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map<String, dynamic>) return const [];
      final list = decoded['entries'];
      if (list is! List) return const [];
      final out = <CrashEntry>[];
      for (final item in list) {
        if (item is Map<String, dynamic>) {
          try {
            out.add(CrashEntry.fromMap(item));
          } catch (_) {
            // سجل تالف حقل واحد (نوع خاطئ مثلاً) — يُتخطى وحده
            // ولا يُسقط بقية السجلات السليمة.
          }
        }
      }
      return sortAndCap(out);
    } catch (_) {
      return const [];
    }
  }

  /// نص التقرير العربي القابل للنسخ والمشاركة — حتمي بايتاً بايتاً
  /// لنفس المدخلات، وبلا اكتمال زائف: سجل فارغ يُعلن ذلك صراحةً.
  static String buildReportText(
    List<CrashEntry> entries, {
    String appVersion = '',
  }) {
    final ordered = sortAndCap(entries);
    final version = appVersion.trim();
    final buf = StringBuffer();
    buf.write('تقرير أعطال تطبيق فاتورة');
    if (version.isNotEmpty) buf.write(' — الإصدار $version');
    buf.writeln();
    buf.writeln('عدد السجلات المحفوظة: ${ordered.length}');
    if (ordered.isEmpty) {
      buf.writeln('لا توجد أعطال محفوظة — التطبيق يعمل بلا أعطال مسجلة.');
      return buf.toString();
    }
    buf.writeln('آخر عطل: ${ordered.first.occurredAtIso}');
    buf.writeln();
    for (var i = 0; i < ordered.length; i++) {
      final e = _sanitizeEntry(ordered[i]);
      buf
        ..writeln('(${i + 1}) ${e.title}')
        ..writeln('المصدر: ${e.source.label}')
        ..writeln('الوقت: ${e.occurredAtIso}')
        ..writeln('الإصدار: ${e.appVersion.isEmpty ? version : e.appVersion}')
        ..writeln('المتجر: ${e.storeId.isEmpty ? 'غير محدد' : e.storeId}');
      final details = _truncate(e.details.trim(), kCrashReportDetailsMaxLength);
      if (details.isNotEmpty) {
        buf
          ..writeln('التفاصيل:')
          ..writeln(details);
      }
      buf.writeln();
    }
    return buf.toString().trimRight();
  }

  /// تطبيع النص وحجب قيم الاعتماد الشائعة قبل تخزينه أو مشاركته.
  static String _sanitize(String raw) {
    if (raw.isEmpty) return '';
    final normalized = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final buf = StringBuffer();
    for (final ch in normalized.runes) {
      final isControl = ch < 0x20 && ch != 0x0A;
      final isBidiControl =
          (ch >= 0x200B && ch <= 0x200F) ||
          (ch >= 0x202A && ch <= 0x202E) ||
          ch == 0x2066 ||
          ch == 0x2067 ||
          ch == 0x2068 ||
          ch == 0x2069;
      if (!isControl && !isBidiControl) buf.writeCharCode(ch);
    }
    return _redactSensitiveValues(buf.toString().trim());
  }

  static const String _sensitiveKeyPattern =
      r'(?:x-api-key|api[_ -]?key|access[_ -]?token|refresh[_ -]?token|client[_ -]?secret|private[_ -]?key|secret[_ -]?key|password|passwd|secret|token|credential(?:s)?|authorization)';

  static final RegExp _quotedSecretPattern = RegExp(
    r'''(["']?''' +
        _sensitiveKeyPattern +
        r'''["']?\s*[:=]\s*)(["'])(.*?)\2''',
    caseSensitive: false,
  );

  static final RegExp _unquotedSecretPattern = RegExp(
    r'''(["']?''' +
        _sensitiveKeyPattern +
        r'''["']?\s*[:=]\s*)(?!["'])(?:Bearer\s+|Basic\s+)?([^\s&;,}\]]+)''',
    caseSensitive: false,
  );

  static final RegExp _bearerSecretPattern = RegExp(
    r'\bBearer\s+[^\s&;,}\]]+',
    caseSensitive: false,
  );

  static final RegExp _queryKeySecretPattern = RegExp(
    r'([?&]key=)[^&#\s]+',
    caseSensitive: false,
  );

  static final RegExp _knownSecretPattern = RegExp(
    r'\b(?:sk-[A-Za-z0-9_-]{16,}|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|AIza[0-9A-Za-z_-]{30,})\b',
  );

  static final RegExp _urlPasswordPattern = RegExp(
    r'(https?://[^:/@\s]+:)[^/@\s]+(@)',
    caseSensitive: false,
  );

  static String _redactSensitiveValues(String text) {
    var redacted = text.replaceAllMapped(_quotedSecretPattern, (match) {
      final quote = match[2]!;
      return '${match[1]}$quote$kCrashRedactionMarker$quote';
    });
    redacted = redacted.replaceAllMapped(
      _unquotedSecretPattern,
      (match) => '${match[1]}$kCrashRedactionMarker',
    );
    redacted = redacted.replaceAllMapped(
      _queryKeySecretPattern,
      (match) => '${match[1]}$kCrashRedactionMarker',
    );
    redacted = redacted.replaceAll(_knownSecretPattern, kCrashRedactionMarker);
    redacted = redacted.replaceAll(
      _bearerSecretPattern,
      'Bearer $kCrashRedactionMarker',
    );
    return redacted.replaceAllMapped(
      _urlPasswordPattern,
      (match) => '${match[1]}$kCrashRedactionMarker${match[2]}',
    );
  }

  static CrashEntry _sanitizeEntry(CrashEntry entry) => CrashEntry(
    id: entry.id,
    occurredAtIso: entry.occurredAtIso,
    source: entry.source,
    title: _sanitize(entry.title),
    details: _sanitize(entry.details),
    appVersion: entry.appVersion,
    storeId: entry.storeId,
  );

  /// قصّ بالطول مع علامة القص — الحد 0 يعني النص كما هو.
  static String _truncate(String text, int max) {
    if (max <= 0 || text.length <= max) return text;
    return '${text.substring(0, max)}…[مقصوص]';
  }
}
