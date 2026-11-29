import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/invoices/recurring_schedule.dart';

void main() {
  test('شهري: 31 يناير يصبح 28 فبراير (سنة غير كبيسة)', () {
    expect(
      RecurringSchedule.next(DateTime(2027, 1, 31), RecurFrequency.monthly),
      DateTime(2027, 2, 28),
    );
  });

  test('شهري: عبور السنة', () {
    expect(
      RecurringSchedule.next(DateTime(2026, 12, 15), RecurFrequency.monthly),
      DateTime(2027, 1, 15),
    );
  });

  test('سنوي من 29 فبراير الكبيسة', () {
    expect(
      RecurringSchedule.next(DateTime(2028, 2, 29), RecurFrequency.yearly),
      DateTime(2029, 2, 28),
    );
  });

  test('المستحق: لا شيء قبل الموعد', () {
    final r = RecurringSchedule.dueRuns(
      DateTime(2026, 12, 1),
      DateTime(2026, 11, 28),
      RecurFrequency.monthly,
    );
    expect(r.due, isEmpty);
    expect(r.resumeAt, DateTime(2026, 12, 1));
  });

  test('المستحق: تعويض فترات فائتة مع سقف 3', () {
    final r = RecurringSchedule.dueRuns(
      DateTime(2026, 1, 10),
      DateTime(2026, 11, 28),
      RecurFrequency.monthly,
    );
    expect(r.due.length, 3);
    expect(r.due.last, DateTime(2026, 11, 10));
    expect(r.resumeAt, DateTime(2026, 12, 10));
  });
}
