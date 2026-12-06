/// اختبارات: محرك جدولة التذكيرات المحلية (البند 8) — نقي بلا جهاز.
library;

import 'package:fatoora/intelligence/backup_schedule_engine.dart';
import 'package:fatoora/intelligence/notification_schedule_engine.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:flutter_test/flutter_test.dart';

InvoiceDoc _invoice({
  required String number,
  required String date,
  required String client,
  required double grand,
  double paid = 0,
  String? dueIso,
}) {
  return InvoiceDoc(
    docNumber: number,
    docType: DocType.invoice,
    dateIso: date,
    clientName: client,
    currency: 'SAR',
    paidAmount: paid,
    dueDateIso: dueIso,
    items: [InvoiceItem(id: 'i', type: 'صنف', quantity: 1, unitPrice: grand)],
  );
}

void main() {
  final now = DateTime(2026, 12, 2, 10);

  group('ملخص الأسبوع', () {
    test('مستحق إن مرّت 7 أيام منذ آخر عرض', () {
      final inputs = ReminderInputs(
        now: now,
        lastWeeklySummaryIso: now
            .subtract(const Duration(days: 8))
            .toIso8601String(),
      );
      expect(NotificationScheduleEngine.isWeeklySummaryDue(inputs), isTrue);
    });

    test('غير مستحق إن لم يمرّ أسبوع', () {
      final inputs = ReminderInputs(
        now: now,
        lastWeeklySummaryIso: now
            .subtract(const Duration(days: 3))
            .toIso8601String(),
      );
      expect(NotificationScheduleEngine.isWeeklySummaryDue(inputs), isFalse);
    });

    test('غير مستحق إن لم يُعرض الملخص أبداً (لا تذكير قبل أول استخدام)', () {
      const inputs = ReminderInputs(now: null);
      expect(NotificationScheduleEngine.isWeeklySummaryDue(inputs), isFalse);
    });
  });

  group('النسخ الاحتياطي المستحق', () {
    test('أسبوعي مستحق إن مرّ 8 أيام', () {
      final inputs = ReminderInputs(
        now: now,
        lastBackupIso: now.subtract(const Duration(days: 8)).toIso8601String(),
        backupFrequency: AutoBackupFrequency.weekly,
      );
      expect(NotificationScheduleEngine.isBackupDue(inputs), isTrue);
    });

    test('أسبوعي غير مستحق إن مرّ يومان فقط', () {
      final inputs = ReminderInputs(
        now: now,
        lastBackupIso: now.subtract(const Duration(days: 2)).toIso8601String(),
        backupFrequency: AutoBackupFrequency.weekly,
      );
      expect(NotificationScheduleEngine.isBackupDue(inputs), isFalse);
    });

    test('معطّل لا يُذكّر أبداً', () {
      const inputs = ReminderInputs(
        backupFrequency: AutoBackupFrequency.disabled,
      );
      expect(NotificationScheduleEngine.isBackupDue(inputs), isFalse);
    });
  });

  group('الفاتورة المتأخرة', () {
    test('فاتورة بعد تاريخ الاستحقاق بمتبقٍّ > 0 تُذكّر', () {
      final inv = _invoice(
        number: 'FTR-900',
        date: '2026-11-01T09:00:00.000',
        client: 'عميل متأخر',
        grand: 200,
        paid: 0,
        dueIso: '2026-11-15T09:00:00.000',
      );
      final inputs = ReminderInputs(now: now, overdueInvoices: [inv]);
      final reminders = NotificationScheduleEngine.computeDueReminders(inputs);
      final overdue = reminders.where(
        (r) => r.kind == ReminderKind.overdueInvoice,
      );
      expect(overdue, hasLength(1));
      expect(overdue.single.body, contains('FTR-900'));
      expect(overdue.single.body, contains('عميل متأخر'));
    });

    test('فاتورة مسدّدة (متبقٍّ 0) لا تُذكّر', () {
      final inv = _invoice(
        number: 'FTR-901',
        date: '2026-11-01T09:00:00.000',
        client: 'عميل مسدد',
        grand: 200,
        paid: 200,
        dueIso: '2026-11-15T09:00:00.000',
      );
      final inputs = ReminderInputs(now: now, overdueInvoices: [inv]);
      final reminders = NotificationScheduleEngine.computeDueReminders(inputs);
      expect(
        reminders.where((r) => r.kind == ReminderKind.overdueInvoice),
        isEmpty,
      );
    });

    test('فاتورة قبل تاريخ الاستحقاق لا تُذكّر', () {
      final inv = _invoice(
        number: 'FTR-902',
        date: '2026-11-25T09:00:00.000',
        client: 'عميل حديث',
        grand: 100,
        dueIso: '2026-12-20T09:00:00.000',
      );
      final inputs = ReminderInputs(now: now, overdueInvoices: [inv]);
      final reminders = NotificationScheduleEngine.computeDueReminders(inputs);
      expect(
        reminders.where((r) => r.kind == ReminderKind.overdueInvoice),
        isEmpty,
      );
    });
  });

  group('computeDueReminders — تكامل', () {
    test('كل التذكيرات المستحقة تُجمع', () {
      final inv = _invoice(
        number: 'FTR-950',
        date: '2026-11-01T09:00:00.000',
        client: 'عميل',
        grand: 300,
        dueIso: '2026-11-10T09:00:00.000',
      );
      final inputs = ReminderInputs(
        now: now,
        lastWeeklySummaryIso: now
            .subtract(const Duration(days: 10))
            .toIso8601String(),
        lastBackupIso: now.subtract(const Duration(days: 10)).toIso8601String(),
        backupFrequency: AutoBackupFrequency.weekly,
        overdueInvoices: [inv],
      );
      final reminders = NotificationScheduleEngine.computeDueReminders(inputs);
      expect(reminders, hasLength(3));
      final kinds = reminders.map((r) => r.kind).toSet();
      expect(kinds, contains(ReminderKind.weeklySummary));
      expect(kinds, contains(ReminderKind.backupDue));
      expect(kinds, contains(ReminderKind.overdueInvoice));
    });

    test('لا شيء مستحق → قائمة فارغة', () {
      const inputs = ReminderInputs(
        backupFrequency: AutoBackupFrequency.disabled,
      );
      expect(NotificationScheduleEngine.computeDueReminders(inputs), isEmpty);
    });
  });
}
