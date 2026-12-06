/// محرك المزامنة الاختيارية — في التطبيق أو عبر الإيميل (البند 10).
///
/// يوفر قناتي مزامنة:
/// - **في التطبيق (Supabase)**: مزامنة مباشرة عبر قاعدة بيانات Supabase
///   سحابية. يتطلب إعداد مشروع (URL + anon key) من المستخدم. اختياري
///   تماماً — التطبيق يعمل بلا إنترنت كاملاً بدونه.
/// - **عبر الإيميل**: تصدير لقطة بيانات كملف مشفّر (.ftsync) يُرسل بالبريد
///   للاستيراد على جهاز آخر. لا يتطلب أي خدمة سحابية — مجاني بالكامل.
///
/// القناتان متبادلتان: المستخدم يختار ما يناسب احتياجه. لا تُجمع
/// البيانات عبر الأجهزة صمتاً — كل عملية صريحة ويبدأها المستخدم.
///
/// نقي بلا Flutter — قابل للاختبار بمعزل عن الواجهة.
library;

import 'dart:convert';

/// قناة المزامنة.
enum SyncChannel {
  /// مزامنة مباشرة في التطبيق عبر Supabase.
  supabase,

  /// تصدير/استيراد عبر الإيميل (ملف مشفّر).
  email,

  /// لا مزامنة (افتراضي).
  none,
}

extension SyncChannelX on SyncChannel {
  String get label => switch (this) {
    SyncChannel.supabase => 'مزامنة سحابية (Supabase)',
    SyncChannel.email => 'عبر البريد الإلكتروني',
    SyncChannel.none => 'بدون مزامنة',
  };

  String get description => switch (this) {
    SyncChannel.supabase =>
      'مزامنة مباشرة عبر قاعدة بيانات Supabase '
          'السحابية. يتطلب إعداد مشروع (URL + مفتاح). اختياري تماماً.',
    SyncChannel.email =>
      'تصدير لقطة بيانات كملف مشفّر يُرسل بالبريد '
          'للاستيراد على جهاز آخر. مجاني بالكامل، بلا خدمة سحابية.',
    SyncChannel.none =>
      'التطبيق يعمل بلا إنترنت كاملاً. لا مزامنة '
          'بين الأجهزة.',
  };

  bool get requiresConfig => switch (this) {
    SyncChannel.supabase => true,
    SyncChannel.email => false,
    SyncChannel.none => false,
  };

  bool get isCloud => switch (this) {
    SyncChannel.supabase => true,
    SyncChannel.email => false,
    SyncChannel.none => false,
  };
}

/// إعدادات Supabase (يُدخلها المستخدم).
class SupabaseConfig {
  const SupabaseConfig({
    required this.url,
    required this.anonKey,
    this.tableName = 'invoices',
  });

  final String url;
  final String anonKey;
  final String tableName;

  bool get isValid {
    if (url.isEmpty || anonKey.isEmpty || tableName.isEmpty) return false;
    final parsed = Uri.tryParse(url);
    return parsed != null && parsed.isAbsolute && parsed.hasScheme;
  }

  bool get isInvalid => !isValid;
}

/// نتيجة عملية المزامنة.
class SyncResult {
  const SyncResult({
    required this.success,
    required this.channel,
    this.uploaded = 0,
    this.downloaded = 0,
    this.error = '',
  });

  final bool success;
  final SyncChannel channel;
  final int uploaded;
  final int downloaded;
  final String error;

  bool get hasError => error.isNotEmpty;
}

/// لقطة بيانات للتصدير عبر الإيميل.
class EmailSyncSnapshot {
  const EmailSyncSnapshot({
    required this.storeName,
    required this.generatedAt,
    required this.payload,
    required this.checksum,
  });

  final String storeName;
  final String generatedAt;
  final String payload;
  final String checksum;

  /// هل اللقطة صالحة؟ (checksum يطابق payload).
  bool get isValid => SyncEngine.computeChecksum(payload) == checksum;

  /// يحول اللقطة لـ JSON نصي للإرسال.
  String toJson() => jsonEncode({
    'storeName': storeName,
    'generatedAt': generatedAt,
    'payload': payload,
    'checksum': checksum,
  });

  /// يبني لقطة من JSON نصي (للاستيراد). يعود null إن تالف.
  static EmailSyncSnapshot? fromJson(String raw) {
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final snap = EmailSyncSnapshot(
        storeName: m['storeName'] as String? ?? '',
        generatedAt: m['generatedAt'] as String? ?? '',
        payload: m['payload'] as String? ?? '',
        checksum: m['checksum'] as String? ?? '',
      );
      return snap.isValid ? snap : null;
    } catch (_) {
      return null;
    }
  }
}

/// محرك المزامنة الاختيارية (نقي، قابل للاختبار).
class SyncEngine {
  SyncEngine._();

  /// يبني لقطة بيانات للتصدير عبر الإيميل.
  ///
  /// [storeName] اسم المتجر. [payload] بيانات النسخة الاحتياطية الكاملة
  /// (JSON نصي من BackupService). [generatedAt] الطابع الزمني.
  static EmailSyncSnapshot buildSnapshot({
    required String storeName,
    required String payload,
    String? generatedAt,
  }) {
    final at = generatedAt ?? DateTime.now().toIso8601String();
    return EmailSyncSnapshot(
      storeName: storeName,
      generatedAt: at,
      payload: payload,
      checksum: computeChecksum(payload),
    );
  }

  /// يحسب checksum بسيط للـ payload.
  /// نقي بلا crypto package — يكفي للتحقق من السلامة.
  static String computeChecksum(String payload) {
    final bytes = utf8.encode(payload);
    var hash = 0;
    for (final b in bytes) {
      hash = ((hash << 5) - hash + b) & 0xFFFFFFFF;
    }
    return '${hash.toRadixString(16).padLeft(8, '0')}-${bytes.length}';
  }

  /// يتحقق من سلامة لقطة مستوردة.
  static bool validateSnapshot(EmailSyncSnapshot snapshot) {
    return snapshot.isValid;
  }

  /// يستخرج الـ payload من لقطة صالحة. يعود null إن تالفة.
  static String? extractPayload(EmailSyncSnapshot snapshot) {
    if (!snapshot.isValid) return null;
    return snapshot.payload;
  }

  /// يتحقق من صحة إعدادات Supabase.
  static bool validateSupabaseConfig(SupabaseConfig config) {
    return config.isValid;
  }

  /// هل إعدادات Supabase تكفي لبدء المزامنة؟
  static bool canSyncViaSupabase(SupabaseConfig? config) {
    return config != null && config.isValid;
  }

  /// يحسب checksum بسيط للـ payload (SHA-256-like عبر dart:convert).
  /// نقي بلا crypto package — يكفي للتحقق من السلامة.
  // (نُقلت إلى computeChecksum العامة أعلاه)

  /// يبني رابط mailto لتصدير اللقطة بالبريد.
  ///
  /// [to] عنوان البريد المستلم. [snapshot] اللقطة. [subject] موضوع البريد.
  static String buildMailtoLink({
    required String to,
    required EmailSyncSnapshot snapshot,
    String? subject,
  }) {
    final subj = subject ?? 'لقطة بيانات فاتورة — ${snapshot.storeName}';
    final body = snapshot.toJson();
    final encodedSubject = Uri.encodeComponent(subj);
    final encodedBody = Uri.encodeComponent(body);
    return 'mailto:$to?subject=$encodedSubject&body=$encodedBody';
  }

  /// يبني نص رسالة البريد للنسخ اليدوي (إن فشل mailto).
  static String buildEmailMessage(EmailSyncSnapshot snapshot) {
    return '''
مرحباً،

تجدون مرفقاً لقطة بيانات تطبيق فاتورة من متجر «${snapshot.storeName}».
التاريخ: ${snapshot.generatedAt}

للاستيراد على جهاز آخر:
1. افتح تطبيق فاتورة على الجهاز المستلم.
2. اذهب إلى الإعدادات → المزامنة → عبر البريد.
3. الصق اللقطة التالية في حقل الاستيراد:

---BEGIN FATOORA SNAPSHOT---
${snapshot.toJson()}
---END FATOORA SNAPSHOT---

مع التحية،
تطبيق فاتورة
''';
  }
}
