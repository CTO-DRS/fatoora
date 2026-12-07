/// محرك جدولة التذكيرات المحلية — نقي قابل للاختبار بلا جهاز.
///
/// يحسب متى يجب تذكير المستخدم بثلاثة أنواع:
/// - ملخص الأسبوع (إذا مرّت 7 أيام أو أكثر منذ آخر ملخص أسبوعي).
/// - النسخ الاحتياطي المستحق (حسب محرك جدولة النسخ الاحتياطي).
/// - فاتورة متأخرة (آجل تجاوز تاريخ الاستحقاق).
///
/// النتيجة قائمة [Reminder] يُمرِّرها المناديب إلى خدمة الإشعارات المحلية،
/// فتُعرض فوراً (بدون جدولة زمنية معقّدة) — يكفي منطق التشغيل عند بدء
/// التطبيق.
library;

import 'package:fatoora/intelligence/backup_schedule_engine.dart';
import 'package:fatoora/models/invoice.dart';

/// نوع التذكير المحلي.
enum ReminderKind {
  weeklySummary,
  backupDue,
  overdueInvoice,
  debtsDue,
  lowStock,
}

/// تذكير محلي واحد جاهز للعرض.
class Reminder {
  const Reminder({
    required this.kind,
    required this.title,
    required this.body,
    required this.id,
  });

  final ReminderKind kind;
  final String title;
  final String body;

  /// معرّف فريد للإشعار (لكل نوع نطاق ثابت لتفادي التضارب).
  final int id;
}

/// مُحددات حساب التذكيرات (تُحقن للاختبار بلا ساعة حقيقية).
class ReminderInputs {
  const ReminderInputs({
    this.now,
    this.lastWeeklySummaryIso,
    this.lastBackupIso,
    this.backupFrequency = AutoBackupFrequency.weekly,
    this.overdueInvoices = const [],
  });

  final DateTime? now;
  final String? lastWeeklySummaryIso;
  final String? lastBackupIso;
  final AutoBackupFrequency backupFrequency;

  /// الفواتير الآجلة المتأخرة (متبقّين > 0 وتجاوزت تاريخ الاستحقاق).
  final List<InvoiceDoc> overdueInvoices;
}

/// محرك حساب التذكيرات (نقي).
class NotificationScheduleEngine {
  NotificationScheduleEngine._();

  /// ملخص الأسبوع مستحق إن لم يُعرض منذ 7 أيام أو أكثر (أو لم يُعرض أبداً
  /// وكانت هناك فواتير هذا الأسبوع).
  static bool isWeeklySummaryDue(ReminderInputs input) {
    final now = input.now ?? DateTime.now();
    final last = DateTime.tryParse(input.lastWeeklySummaryIso ?? '');
    if (last == null) return false; // لم يُفعَّل بعد — لا تذكير قبل أول ملخص.
    return now.difference(last).inDays >= 7;
  }

  /// النسخ الاحتياطي مستحق حسب تكراره وآخر نسخة.
  static bool isBackupDue(ReminderInputs input) {
    if (input.backupFrequency == AutoBackupFrequency.disabled) return false;
    final now = input.now ?? DateTime.now();
    return BackupScheduleEngine.isDue(
      frequency: input.backupFrequency,
      lastRunIso: input.lastBackupIso,
      now: now,
    );
  }

  /// يحسب التذكيرات المستحقة الآن من المدخلات.
  static List<Reminder> computeDueReminders(ReminderInputs input) {
    final out = <Reminder>[];
    final now = input.now ?? DateTime.now();
    if (isWeeklySummaryDue(input)) {
      out.add(
        Reminder(
          kind: ReminderKind.weeklySummary,
          id: 101,
          title: 'ملخص الأسبوع جاهز',
          body: 'مرّ أسبوع على آخر ملخص — اضغط لعرض ملخص المبيعات والأرصدة.',
        ),
      );
    }
    if (isBackupDue(input)) {
      out.add(
        Reminder(
          kind: ReminderKind.backupDue,
          id: 102,
          title: 'نسخة احتياطية مستحقة',
          body: 'حان وقت النسخ الاحتياطي المجدول — احفظ نسخة من بياناتك.',
        ),
      );
    }
    // أقدم فاتورة متأخرة كتذكير واحد (تفادي إغراق المستخدم).
    InvoiceDoc? oldestOverdue;
    for (final d in input.overdueInvoices) {
      if (d.docType != DocType.invoice) continue;
      if (d.remaining <= 0) continue;
      if (!d.isOverdue(now: now)) continue;
      if (oldestOverdue == null ||
          d.dateIso.compareTo(oldestOverdue.dateIso) < 0) {
        oldestOverdue = d;
      }
    }
    if (oldestOverdue != null) {
      out.add(
        Reminder(
          kind: ReminderKind.overdueInvoice,
          id: 103,
          title: 'فاتورة متأخرة',
          body:
              'الفاتورة ${oldestOverdue.docNumber} لـ ${oldestOverdue.clientName} '
              'متبقّي ${oldestOverdue.remaining.toStringAsFixed(2)}.',
        ),
      );
    }
    return out;
  }
}
