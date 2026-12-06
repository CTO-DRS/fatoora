/// محرك جدولة النسخ الاحتياطي التلقائي — طبقة نقية بلا اعتماديات Flutter
/// أو مسارات نظام، قابلة للاختبار على Dart SDK مستقل (v0.3.5).
///
/// التعهدات:
/// - القرار النقي فقط: هل الاستحقاق قد نوا؟ وما الذي يُحذف من النسخ القديمة؟
/// - لا يلمس الملفات ولا تفضيلات الجهاز — طبقة الخدمة والواجهة فوقه.
/// - التكرار الشهري = 30 يوماً ثابتة (حتمية ومقصودة — موثقة في السجل).
library;

/// تكرار النسخ التلقائي.
enum AutoBackupFrequency {
  /// معطل — لا نسخ تلقائية إطلاقاً.
  disabled,

  /// مرة كل يوم.
  daily,

  /// مرة كل أسبوع.
  weekly,

  /// مرة كل 30 يوماً (تحديد ثابت حتمي بدل طول الشهر المتغير).
  monthly,
}

extension AutoBackupFrequencyX on AutoBackupFrequency {
  /// الاسم العربي الودي المعروض في الواجهة.
  String get arabicName {
    switch (this) {
      case AutoBackupFrequency.disabled:
        return 'معطل';
      case AutoBackupFrequency.daily:
        return 'يومي';
      case AutoBackupFrequency.weekly:
        return 'أسبوعي';
      case AutoBackupFrequency.monthly:
        return 'شهري (كل 30 يوماً)';
    }
  }

  /// فترة التكرار — فارغة للمعطل.
  Duration? get period {
    switch (this) {
      case AutoBackupFrequency.disabled:
        return null;
      case AutoBackupFrequency.daily:
        return const Duration(days: 1);
      case AutoBackupFrequency.weekly:
        return const Duration(days: 7);
      case AutoBackupFrequency.monthly:
        return const Duration(days: 30);
    }
  }

  /// المفتاح المحفوظ في التفضيلات.
  String get storageKey {
    switch (this) {
      case AutoBackupFrequency.disabled:
        return 'disabled';
      case AutoBackupFrequency.daily:
        return 'daily';
      case AutoBackupFrequency.weekly:
        return 'weekly';
      case AutoBackupFrequency.monthly:
        return 'monthly';
    }
  }
}

/// تحليل قيمة مخزنة إلى تكرار — أي قيمة غير معروفة (فارغة/تالفة/مجهولة)
/// تعود إلى [AutoBackupFrequency.disabled] باحتياط أمان.
AutoBackupFrequency parseAutoBackupFrequency(String? raw) {
  switch (raw) {
    case 'daily':
      return AutoBackupFrequency.daily;
    case 'weekly':
      return AutoBackupFrequency.weekly;
    case 'monthly':
      return AutoBackupFrequency.monthly;
    default:
      return AutoBackupFrequency.disabled;
  }
}

/// لقطة قرار النسخ التلقائي عند بدء التطبيق — تُقرأ من التفضيلات
/// مباشرة (حالة مستقلة عن دورة تحميل مزوّد الإعدادات).
class AutoBackupStartupState {
  const AutoBackupStartupState({
    required this.enabled,
    required this.frequency,
    required this.lastRunIso,
    required this.defaultCurrency,
  });

  /// هل النسخ التلقائي مفعل؟
  final bool enabled;

  /// التكرار المختار.
  final AutoBackupFrequency frequency;

  /// آخر تشغيل مسجل (ISO) أو فارغ إن لم يسبق تشغيل.
  final String? lastRunIso;

  /// العملة الافتراضية الحالية للتصدير.
  final String defaultCurrency;
}

/// نتيجة تشغيل نسخة تلقائية — تُسجَّل في التفضيلات للعرض في الإعدادات.
class AutoBackupRunResult {
  const AutoBackupRunResult({
    required this.ok,
    required this.startedAt,
    this.path,
    this.message,
  });

  /// نجاح أو فشل التشغيل.
  final bool ok;

  /// لحظة بدء التشغيل (ISO 8601 محلي).
  final DateTime startedAt;

  /// مسار الملف المحفوظ عند النجاح.
  final String? path;

  /// رسالة عربية مختصرة للعرض عند الفشل.
  final String? message;

  Map<String, Object> toStorageMap() => <String, Object>{
    'ok': ok,
    'startedAtIso': startedAt.toIso8601String(),
    if (path != null) 'path': path!,
    if (message != null) 'message': message!,
  };

  /// إعادة بناء من قيم التفضيلات (المفاتيح منفصلة في الإعدادات).
  static AutoBackupRunResult restore({
    required bool ok,
    required String? startedAtIso,
    String? path,
    String? message,
  }) {
    final at =
        DateTime.tryParse(startedAtIso ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0);
    return AutoBackupRunResult(
      ok: ok,
      startedAt: at,
      path: path,
      message: message,
    );
  }
}

/// محرك الجدولة والاحتفاظ — دوال نقية ثابتة.
class BackupScheduleEngine {
  BackupScheduleEngine._();

  /// بادئة أسماء ملفات النسخ التلقائية (تُميزها عن اليدوية fatoora_backup_).
  static const String autoFileNamePrefix = 'fatoora_auto_';

  /// عدد النسخ التلقائية التي تبقى بعد كل تشغيل؛ الأقدم يُحذف.
  static const int keepCount = 7;

  /// هل وَلّى وقت نسخة تلقائية؟
  ///
  /// - التكرار معطل: لا أبداً.
  /// - بلا آخر تشغيل (أو تاريخ تالف): مستحق — أول تشغيل بعد التفعيل.
  /// - آخر تشغيل في المستقبل (ساعة الجهاز رجعت للخلف): غير مستحق —
  ///   الفرق السالب لا يُحتسب استحقاقاً، ولا يُمس التاريخ المخزن.
  /// - الاستحقاق عند: (now - lastRun) >= الفترة (الحد يساوي مستحق).
  static bool isDue({
    required AutoBackupFrequency frequency,
    required String? lastRunIso,
    required DateTime now,
  }) {
    final period = frequency.period;
    if (period == null) return false;
    final last = DateTime.tryParse(lastRunIso ?? '');
    if (last == null) return true;
    final diff = now.difference(last);
    if (diff.isNegative) return false;
    return diff >= period;
  }

  /// موعد الاستحقاق القادم — فارغ إن كان معطلاً أو مستحقاً الآن.
  static DateTime? nextDueAt({
    required AutoBackupFrequency frequency,
    required String? lastRunIso,
    required DateTime now,
  }) {
    final period = frequency.period;
    if (period == null) return null;
    final last = DateTime.tryParse(lastRunIso ?? '');
    if (last == null) return null; // مستحق الآن — لا موعد قادم.
    final due = last.add(period);
    if (!due.isAfter(now)) return null; // استحقاق متجاوز — الآن.
    return due;
  }

  /// وصف عربي مختصر لحالة الاستحقاق يظهر في بطاقة الإعدادات.
  static String humanizeDue({
    required AutoBackupFrequency frequency,
    required String? lastRunIso,
    required DateTime now,
  }) {
    if (frequency == AutoBackupFrequency.disabled) return 'النسخ التلقائي معطل';
    final due = nextDueAt(
      frequency: frequency,
      lastRunIso: lastRunIso,
      now: now,
    );
    if (due == null) return 'مستحق الآن';
    final days = due.difference(now).inDays;
    if (days <= 0) {
      final hours = due.difference(now).inHours;
      if (hours <= 0)
        return 'مستحق خلال ${due.difference(now).inMinutes} دقيقة';
      return 'مستحق خلال $hours ساعة';
    }
    return 'مستحق خلال $days ${days == 1 ? 'يوم' : 'أيام'}';
  }

  /// لاحقة اسم ملف النسخة التلقائية: YYYYMMDD_HHMMSS (15 محرفاً).
  static String stampSuffix(DateTime at) {
    String p2(int v) => v.toString().padLeft(2, '0');
    return '${at.year.toString().padLeft(4, '0')}${p2(at.month)}${p2(at.day)}'
        '_${p2(at.hour)}${p2(at.minute)}${p2(at.second)}';
  }

  /// اسم ملف النسخة التلقائية الكامل.
  static String autoFileName(DateTime at) =>
      '${autoFileNamePrefix}${stampSuffix(at)}.json';

  /// اختيار الملفات المرشحة للحذف بعد تشغيل ناجح — الاحتفاظ بأحدث
  /// [keep] ملف من ملفات النسخ التلقائية فقط (البادئة واللاحقة json)،
  /// والترتيب بالاسم نفسه يعني الترتيب الزمني لأن الختم مضمّن بالاسم.
  ///
  /// لا يحذف النسخ اليدوية (fatoora_backup_ / .ftrenc) أبداً.
  static List<String> selectForDeletion(
    List<String> fileNames, {
    int keep = keepCount,
  }) {
    if (keep <= 0) return const <String>[];
    final pattern = RegExp(
      '^${RegExp.escape(autoFileNamePrefix)}\\d{8}_\\d{6}\\.json\$',
    );
    final autos = fileNames.where(pattern.hasMatch).toList()..sort();
    if (autos.length <= keep) return const <String>[];
    return autos.sublist(0, autos.length - keep);
  }
}
