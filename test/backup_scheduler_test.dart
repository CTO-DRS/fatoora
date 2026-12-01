import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/backup_schedule_engine.dart';

/// اختبارات محرك جدولة النسخ الاحتياطي التلقائي (v0.3.5): تحليل
/// التكرار، قرارات الاستحقاق، وصف الاستحقاق، أسماء الملفات، وسياسة
/// الاحتفاظ — كلها طبقة نقية بلا ملفات ولا تفضيلات.

DateTime _at(String iso) => DateTime.parse(iso);

void main() {
  group('parseAutoBackupFrequency — التحليل', () {
    test('القيم المعروفة تُحلل مباشرة', () {
      expect(parseAutoBackupFrequency('daily'), AutoBackupFrequency.daily);
      expect(parseAutoBackupFrequency('weekly'), AutoBackupFrequency.weekly);
      expect(parseAutoBackupFrequency('monthly'), AutoBackupFrequency.monthly);
    });

    test('فارغ أو null أو مجهول يعود معطلاً باحتياط أمان', () {
      expect(parseAutoBackupFrequency(null), AutoBackupFrequency.disabled);
      expect(parseAutoBackupFrequency(''), AutoBackupFrequency.disabled);
      expect(parseAutoBackupFrequency('hourly'), AutoBackupFrequency.disabled);
      expect(parseAutoBackupFrequency('DAILY'), AutoBackupFrequency.disabled);
    });

    test('دوران القيمة عبر مفتاح التخزين', () {
      for (final f in AutoBackupFrequency.values) {
        expect(parseAutoBackupFrequency(f.storageKey), f);
      }
    });

    test('الفترات حتمية', () {
      expect(AutoBackupFrequency.daily.period, const Duration(days: 1));
      expect(AutoBackupFrequency.weekly.period, const Duration(days: 7));
      expect(AutoBackupFrequency.monthly.period, const Duration(days: 30));
      expect(AutoBackupFrequency.disabled.period, isNull);
    });

    test('الأسماء العربية لكل قيمة', () {
      expect(
        AutoBackupFrequency.disabled.arabicName,
        contains('معطل'),
      );
      expect(AutoBackupFrequency.daily.arabicName, 'يومي');
      expect(AutoBackupFrequency.weekly.arabicName, 'أسبوعي');
      expect(
        AutoBackupFrequency.monthly.arabicName,
        contains('30'),
      );
    });
  });

  group('isDue — قرار الاستحقاق', () {
    test('المعطل لا يستحق أبداً حتى بلا آخر تشغيل', () {
      expect(
        BackupScheduleEngine.isDue(
          frequency: AutoBackupFrequency.disabled,
          lastRunIso: null,
          now: _at('2026-12-01T09:00:00'),
        ),
        isFalse,
      );
    });

    test('مفعل بلا سجل سابق: مستحق فوراً', () {
      expect(
        BackupScheduleEngine.isDue(
          frequency: AutoBackupFrequency.daily,
          lastRunIso: null,
          now: _at('2026-12-01T09:00:00'),
        ),
        isTrue,
      );
    });

    test('تاريخ تالف يعامل كأنه بلا سجل', () {
      expect(
        BackupScheduleEngine.isDue(
          frequency: AutoBackupFrequency.weekly,
          lastRunIso: 'ليس تاريخاً',
          now: _at('2026-12-01T09:00:00'),
        ),
        isTrue,
      );
    });

    test('أقل من الفترة: غير مستحق', () {
      expect(
        BackupScheduleEngine.isDue(
          frequency: AutoBackupFrequency.daily,
          lastRunIso: '2026-12-01T08:30:00',
          now: _at('2026-12-01T09:00:00'),
        ),
        isFalse,
      );
    });

    test('الحد يساوي الفترة: مستحق (شامل الحد)', () {
      expect(
        BackupScheduleEngine.isDue(
          frequency: AutoBackupFrequency.daily,
          lastRunIso: '2026-11-30T09:00:00',
          now: _at('2026-12-01T09:00:00'),
        ),
        isTrue,
      );
    });

    test('تجاوز الفترة بكثير (جهاز كان مطفأً): مستحق', () {
      expect(
        BackupScheduleEngine.isDue(
          frequency: AutoBackupFrequency.monthly,
          lastRunIso: '2026-09-01T09:00:00',
          now: _at('2026-12-01T09:00:00'),
        ),
        isTrue,
      );
    });

    test('آخر تشغيل في المستقبل (ساعة رجعت للخلف): غير مستحق', () {
      expect(
        BackupScheduleEngine.isDue(
          frequency: AutoBackupFrequency.daily,
          lastRunIso: '2026-12-03T09:00:00',
          now: _at('2026-12-01T09:00:00'),
        ),
        isFalse,
      );
    });
  });

  group('nextDueAt و humanizeDue — العرض', () {
    test('معطل: لا موعد قادم', () {
      expect(
        BackupScheduleEngine.nextDueAt(
          frequency: AutoBackupFrequency.disabled,
          lastRunIso: null,
          now: _at('2026-12-01T09:00:00'),
        ),
        isNull,
      );
    });

    test('مستحق الآن: لا موعد قادم', () {
      expect(
        BackupScheduleEngine.nextDueAt(
          frequency: AutoBackupFrequency.daily,
          lastRunIso: '2026-11-29T09:00:00',
          now: _at('2026-12-01T09:00:00'),
        ),
        isNull,
      );
    });

    test('آخر تشغيل + الفترة = الاستحقاق القادم', () {
      expect(
        BackupScheduleEngine.nextDueAt(
          frequency: AutoBackupFrequency.daily,
          lastRunIso: '2026-11-30T09:00:00',
          now: _at('2026-12-01T08:00:00'),
        ),
        _at('2026-12-01T09:00:00'),
      );
    });

    test('الوصف: معطل / مستحق الآن / بعد أيام', () {
      expect(
        BackupScheduleEngine.humanizeDue(
          frequency: AutoBackupFrequency.disabled,
          lastRunIso: null,
          now: _at('2026-12-01T09:00:00'),
        ),
        contains('معطل'),
      );
      expect(
        BackupScheduleEngine.humanizeDue(
          frequency: AutoBackupFrequency.weekly,
          lastRunIso: '2026-11-20T09:00:00',
          now: _at('2026-12-01T09:00:00'),
        ),
        'مستحق الآن',
      );
      final text = BackupScheduleEngine.humanizeDue(
        frequency: AutoBackupFrequency.weekly,
        lastRunIso: '2026-11-30T09:00:00',
        now: _at('2026-12-01T09:00:00'),
      );
      expect(text, contains('خلال'));
      expect(text, contains('أيام'));
    });
  });

  group('أسماء الملفات والختم', () {
    test('الختم بصيغة YYYYMMDD_HHMMSS بطول 15', () {
      final s = BackupScheduleEngine.stampSuffix(_at('2026-11-30T14:07:09'));
      expect(s, '20261130_140709');
      expect(s.length, 15);
    });

    test('اسم الملف التلقائي كامل', () {
      expect(
        BackupScheduleEngine.autoFileName(_at('2026-11-30T09:05:03')),
        'fatoora_auto_20261130_090503.json',
      );
    });
  });

  group('selectForDeletion — سياسة الاحتفاظ', () {
    List<String> names(int count, {int startDay = 1}) => List.generate(
          count,
          (i) =>
              'fatoora_auto_202612${(startDay + i).toString().padLeft(2, '0')}_090000.json',
        );

    test('أقل من الحد: لا حذف', () {
      expect(
        BackupScheduleEngine.selectForDeletion(names(5)),
        isEmpty,
      );
    });

    test('يساوي الحد: لا حذف', () {
      expect(
        BackupScheduleEngine.selectForDeletion(names(7)),
        isEmpty,
      );
    });

    test('فوق الحد: يُحذف الأقدم فقط ويبقى الأحدث', () {
      final files = names(9);
      final deleted = BackupScheduleEngine.selectForDeletion(files);
      expect(deleted.length, 2);
      expect(deleted.first, files[0]);
      expect(deleted.last, files[1]);
      // الأحدث الثلاثة محفوظة: آخر اسم في القائمة ليس ضمن المحذوف.
      expect(deleted, isNot(contains(files[8])));
    });

    test('الحد المخصص يعمل (احتفاظ 3)', () {
      final files = names(6);
      final deleted = BackupScheduleEngine.selectForDeletion(files, keep: 3);
      expect(deleted.length, 3);
      expect(deleted, isNot(contains(files[5])));
    });

    test('الحد صفر أو سالب: لا حذف إطلاقاً (حماية)', () {
      expect(
        BackupScheduleEngine.selectForDeletion(names(9), keep: 0),
        isEmpty,
      );
      expect(
        BackupScheduleEngine.selectForDeletion(names(9), keep: -1),
        isEmpty,
      );
    });

    test('النسخ اليدوية والمشفرة لا تُمس أبداً', () {
      final files = [
        ...names(9),
        'fatoora_backup_20261130_120000.json',
        'fatoora_backup_20261129_120000.ftrenc',
        'ملاحظات.txt',
        'fatoora_auto_تالف.json',
        'fatoora_auto_20261130_1200.json', // ختم ناقص — ليس تلقائياً صالحاً.
      ];
      final deleted = BackupScheduleEngine.selectForDeletion(files);
      expect(deleted.length, 2);
      expect(deleted, isNot(contains('fatoora_backup_20261130_120000.json')));
      expect(
        deleted,
        isNot(contains('fatoora_backup_20261129_120000.ftrenc')),
      );
    });

    test('قائمة فارغة: لا حذف ولا استثناء', () {
      expect(
        BackupScheduleEngine.selectForDeletion(const <String>[]),
        isEmpty,
      );
    });
  });

  group('AutoBackupRunResult — التسجيل والاستعادة', () {
    test('استعادة بقيم كاملة', () {
      final r = AutoBackupRunResult.restore(
        ok: true,
        startedAtIso: '2026-11-30T09:00:00.000',
        path: '/tmp/fatoora_auto_20261130_090000.json',
      );
      expect(r.ok, isTrue);
      expect(r.startedAt, _at('2026-11-30T09:00:00.000'));
      expect(r.path, contains('fatoora_auto'));
    });

    test('تاريخ تالف يعود إلى عهدة صفرية بدل الاستثناء', () {
      final r = AutoBackupRunResult.restore(ok: false, startedAtIso: 'تالف');
      expect(r.startedAt.millisecondsSinceEpoch, 0);
      expect(r.ok, isFalse);
    });
  });

  group('AutoBackupStartupState — لقطة البدء', () {
    test('بناء مباشر بالقيم', () {
      const s = AutoBackupStartupState(
        enabled: true,
        frequency: AutoBackupFrequency.weekly,
        lastRunIso: '2026-11-30T09:00:00',
        defaultCurrency: 'ر.س',
      );
      expect(s.enabled, isTrue);
      expect(s.frequency, AutoBackupFrequency.weekly);
      expect(s.defaultCurrency, 'ر.س');
    });
  });
}
