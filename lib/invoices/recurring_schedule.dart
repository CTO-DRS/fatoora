/// جدولة الفواتير المتكررة (منطق نقي بلا اعتماد على قاعدة البيانات).
enum RecurFrequency { weekly, monthly, quarterly, yearly }

extension RecurFrequencyX on RecurFrequency {
  String get label {
    switch (this) {
      case RecurFrequency.weekly:
        return 'أسبوعياً';
      case RecurFrequency.monthly:
        return 'شهرياً';
      case RecurFrequency.quarterly:
        return 'كل 3 أشهر';
      case RecurFrequency.yearly:
        return 'سنوياً';
    }
  }
}

RecurFrequency parseRecurFrequency(String v) {
  for (final f in RecurFrequency.values) {
    if (f.name == v) return f;
  }
  return RecurFrequency.monthly;
}

class RecurringSchedule {
  const RecurringSchedule._();

  /// الموعد التالي بعد [from]. الشهور تُقصّ لآخر يوم صالح
  /// (31 يناير + شهر = 28/29 فبراير) دون تجاوز إلى الشهر التالي.
  static DateTime next(DateTime from, RecurFrequency f) {
    final d = DateTime(from.year, from.month, from.day);
    switch (f) {
      case RecurFrequency.weekly:
        return DateTime(d.year, d.month, d.day + 7);
      case RecurFrequency.monthly:
        return _addMonths(d, 1);
      case RecurFrequency.quarterly:
        return _addMonths(d, 3);
      case RecurFrequency.yearly:
        return _addMonths(d, 12);
    }
  }

  static DateTime _addMonths(DateTime d, int months) {
    final total = d.year * 12 + (d.month - 1) + months;
    final y = total ~/ 12;
    final m = total % 12 + 1;
    final lastDay = DateTime(y, m + 1, 0).day;
    return DateTime(y, m, d.day > lastDay ? lastDay : d.day);
  }

  /// مواعيد الإصدار المستحقة حتى [now] (شاملة)، بحد أقصى [maxRuns]
  /// حتى لا تُنشأ عشرات المسودات بعد انقطاع طويل. [resumeAt] هو الموعد
  /// الذي يُحفظ في القالب بعد التشغيل (أول موعد بعد [now]).
  static ({List<DateTime> due, DateTime resumeAt}) dueRuns(
    DateTime nextRun,
    DateTime now,
    RecurFrequency f, {
    int maxRuns = 3,
  }) {
    final today = DateTime(now.year, now.month, now.day);
    var cursor = DateTime(nextRun.year, nextRun.month, nextRun.day);
    final due = <DateTime>[];
    var guard = 0;
    while (!cursor.isAfter(today) && guard < 1000) {
      due.add(cursor);
      cursor = next(cursor, f);
      guard++;
    }
    final kept = due.length > maxRuns
        ? due.sublist(due.length - maxRuns)
        : due;
    return (due: kept, resumeAt: cursor);
  }
}
