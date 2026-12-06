import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/security/security_policy_engine.dart';

void main() {
  group('AutoLockTimeout — الأسماء والمدد', () {
    test('كل مهلة لها label عربي', () {
      for (final t in AutoLockTimeout.values) {
        expect(t.label, isNotEmpty, reason: 'label فارغ: $t');
      }
    });

    test('كل مهلة لها description عربي', () {
      for (final t in AutoLockTimeout.values) {
        expect(t.description, isNotEmpty, reason: 'description فارغ: $t');
      }
    });

    test('immediate = Duration.zero', () {
      expect(AutoLockTimeout.immediate.duration, Duration.zero);
    });

    test('oneMinute = دقيقة', () {
      expect(AutoLockTimeout.oneMinute.duration, const Duration(minutes: 1));
    });

    test('fiveMinutes = 5 دقائق', () {
      expect(AutoLockTimeout.fiveMinutes.duration, const Duration(minutes: 5));
    });

    test('fifteenMinutes = 15 دقيقة', () {
      expect(
        AutoLockTimeout.fifteenMinutes.duration,
        const Duration(minutes: 15),
      );
    });

    test('thirtyMinutes = 30 دقيقة', () {
      expect(
        AutoLockTimeout.thirtyMinutes.duration,
        const Duration(minutes: 30),
      );
    });

    test('never = null', () {
      expect(AutoLockTimeout.never.duration, isNull);
    });

    test('locksInstantly فقط لـ immediate', () {
      expect(AutoLockTimeout.immediate.locksInstantly, isTrue);
      expect(AutoLockTimeout.oneMinute.locksInstantly, isFalse);
      expect(AutoLockTimeout.never.locksInstantly, isFalse);
    });

    test('hasAutoLock لكل المهام ما عدا never', () {
      expect(AutoLockTimeout.immediate.hasAutoLock, isTrue);
      expect(AutoLockTimeout.oneMinute.hasAutoLock, isTrue);
      expect(AutoLockTimeout.never.hasAutoLock, isFalse);
    });
  });

  group('SecurityPolicyEngine — evaluateFailedAttempts', () {
    test('أقل من الحد = لا تأخير', () {
      final p = SecurityPolicyEngine.evaluateFailedAttempts(3);
      expect(p.shouldLockout, isFalse);
      expect(p.requiredDelay, Duration.zero);
    });

    test('عند الحد (5) = تأخير دقيقة', () {
      final p = SecurityPolicyEngine.evaluateFailedAttempts(5);
      expect(p.shouldLockout, isTrue);
      expect(p.requiredDelay, const Duration(minutes: 1));
    });

    test('7 محاولات = تأخير 5 دقائق', () {
      final p = SecurityPolicyEngine.evaluateFailedAttempts(7);
      expect(p.requiredDelay, const Duration(minutes: 5));
    });

    test('10 محاولات = تأخير 15 دقيقة', () {
      final p = SecurityPolicyEngine.evaluateFailedAttempts(10);
      expect(p.requiredDelay, const Duration(minutes: 15));
    });

    test('15 محاولات = تأخير 60 دقيقة', () {
      final p = SecurityPolicyEngine.evaluateFailedAttempts(15);
      expect(p.requiredDelay, const Duration(minutes: 60));
    });

    test('20 محاولات = أعلى تأخير (60 دقيقة)', () {
      final p = SecurityPolicyEngine.evaluateFailedAttempts(20);
      expect(p.requiredDelay, const Duration(minutes: 60));
    });

    test('حد مخصص (3) = تأخير عند 3', () {
      final p = SecurityPolicyEngine.evaluateFailedAttempts(3, maxAttempts: 3);
      expect(p.shouldLockout, isTrue);
    });
  });

  group('SecurityPolicyEngine — shouldClearClipboard', () {
    test('بعد المهلة = true', () {
      final copied = DateTime(2026, 12, 3, 10, 0, 0);
      final now = DateTime(2026, 12, 3, 10, 0, 31);
      expect(
        SecurityPolicyEngine.shouldClearClipboard(copiedAt: copied, now: now),
        isTrue,
      );
    });

    test('قبل المهلة = false', () {
      final copied = DateTime(2026, 12, 3, 10, 0, 0);
      final now = DateTime(2026, 12, 3, 10, 0, 29);
      expect(
        SecurityPolicyEngine.shouldClearClipboard(copiedAt: copied, now: now),
        isFalse,
      );
    });

    test('بالضبط عند المهلة = true', () {
      final copied = DateTime(2026, 12, 3, 10, 0, 0);
      final now = DateTime(2026, 12, 3, 10, 0, 30);
      expect(
        SecurityPolicyEngine.shouldClearClipboard(copiedAt: copied, now: now),
        isTrue,
      );
    });

    test('مهلة مخصصة', () {
      final copied = DateTime(2026, 12, 3, 10, 0, 0);
      final now = DateTime(2026, 12, 3, 10, 0, 10);
      expect(
        SecurityPolicyEngine.shouldClearClipboard(
          copiedAt: copied,
          now: now,
          delay: const Duration(seconds: 10),
        ),
        isTrue,
      );
    });
  });

  group('SecurityPolicyEngine — shouldLock', () {
    test('immediate + appSwitched = true', () {
      final last = DateTime(2026, 12, 3, 10, 0, 0);
      final now = DateTime(2026, 12, 3, 10, 0, 1);
      expect(
        SecurityPolicyEngine.shouldLock(
          timeout: AutoLockTimeout.immediate,
          lastActive: last,
          now: now,
          appSwitched: true,
        ),
        isTrue,
      );
    });

    test('immediate + لا appSwitched + بعد مهلة = true', () {
      final last = DateTime(2026, 12, 3, 10, 0, 0);
      final now = DateTime(2026, 12, 3, 10, 0, 1);
      expect(
        SecurityPolicyEngine.shouldLock(
          timeout: AutoLockTimeout.immediate,
          lastActive: last,
          now: now,
          appSwitched: false,
        ),
        isTrue,
      );
    });

    test('5 دقائق + 3 دقائق خمول = false', () {
      final last = DateTime(2026, 12, 3, 10, 0, 0);
      final now = DateTime(2026, 12, 3, 10, 3, 0);
      expect(
        SecurityPolicyEngine.shouldLock(
          timeout: AutoLockTimeout.fiveMinutes,
          lastActive: last,
          now: now,
        ),
        isFalse,
      );
    });

    test('5 دقائق + 6 دقائق خمول = true', () {
      final last = DateTime(2026, 12, 3, 10, 0, 0);
      final now = DateTime(2026, 12, 3, 10, 6, 0);
      expect(
        SecurityPolicyEngine.shouldLock(
          timeout: AutoLockTimeout.fiveMinutes,
          lastActive: last,
          now: now,
        ),
        isTrue,
      );
    });

    test('never + خمول طويل = false', () {
      final last = DateTime(2026, 12, 3, 10, 0, 0);
      final now = DateTime(2026, 12, 4, 10, 0, 0);
      expect(
        SecurityPolicyEngine.shouldLock(
          timeout: AutoLockTimeout.never,
          lastActive: last,
          now: now,
        ),
        isFalse,
      );
    });

    test('oneMinute + appSwitched (غير فوري) = لا قفل فوري', () {
      final last = DateTime(2026, 12, 3, 10, 0, 0);
      final now = DateTime(2026, 12, 3, 10, 0, 5);
      expect(
        SecurityPolicyEngine.shouldLock(
          timeout: AutoLockTimeout.oneMinute,
          lastActive: last,
          now: now,
          appSwitched: true,
        ),
        isFalse,
      );
    });
  });

  group('SecurityPolicyEngine — timeUntilLock', () {
    test('never = null', () {
      expect(
        SecurityPolicyEngine.timeUntilLock(
          timeout: AutoLockTimeout.never,
          lastActive: DateTime.now(),
          now: DateTime.now(),
        ),
        isNull,
      );
    });

    test('5 دقائق + 2 دقائق مرت = 3 دقائق متبقية', () {
      final last = DateTime(2026, 12, 3, 10, 0, 0);
      final now = DateTime(2026, 12, 3, 10, 2, 0);
      final remaining = SecurityPolicyEngine.timeUntilLock(
        timeout: AutoLockTimeout.fiveMinutes,
        lastActive: last,
        now: now,
      );
      expect(remaining, const Duration(minutes: 3));
    });

    test('5 دقائق + 6 دقائق مرت = Duration.zero', () {
      final last = DateTime(2026, 12, 3, 10, 0, 0);
      final now = DateTime(2026, 12, 3, 10, 6, 0);
      final remaining = SecurityPolicyEngine.timeUntilLock(
        timeout: AutoLockTimeout.fiveMinutes,
        lastActive: last,
        now: now,
      );
      expect(remaining, Duration.zero);
    });
  });

  group('SecurityPolicyEngine — securityScore', () {
    test('immediate = 1.0', () {
      expect(
        SecurityPolicyEngine.securityScore(AutoLockTimeout.immediate),
        1.0,
      );
    });

    test('never = 0.0', () {
      expect(SecurityPolicyEngine.securityScore(AutoLockTimeout.never), 0.0);
    });

    test('تصاعدي: immediate > one > five > fifteen > thirty > never', () {
      final scores = [
        SecurityPolicyEngine.securityScore(AutoLockTimeout.immediate),
        SecurityPolicyEngine.securityScore(AutoLockTimeout.oneMinute),
        SecurityPolicyEngine.securityScore(AutoLockTimeout.fiveMinutes),
        SecurityPolicyEngine.securityScore(AutoLockTimeout.fifteenMinutes),
        SecurityPolicyEngine.securityScore(AutoLockTimeout.thirtyMinutes),
        SecurityPolicyEngine.securityScore(AutoLockTimeout.never),
      ];
      for (var i = 1; i < scores.length; i++) {
        expect(
          scores[i - 1],
          greaterThan(scores[i]),
          reason: 'النتائج غير تنازلية عند $i',
        );
      }
    });
  });

  group('SecurityPolicyEngine — recommend', () {
    test('جهاز مشترك = immediate', () {
      expect(
        SecurityPolicyEngine.recommend(
          hasFinancialData: true,
          sharedDevice: true,
        ),
        AutoLockTimeout.immediate,
      );
    });

    test('بيانات مالية + جهاز شخصي = fiveMinutes', () {
      expect(
        SecurityPolicyEngine.recommend(
          hasFinancialData: true,
          sharedDevice: false,
        ),
        AutoLockTimeout.fiveMinutes,
      );
    });

    test('لا بيانات مالية + جهاز شخصي = fifteenMinutes', () {
      expect(
        SecurityPolicyEngine.recommend(
          hasFinancialData: false,
          sharedDevice: false,
        ),
        AutoLockTimeout.fifteenMinutes,
      );
    });

    test('جهاز مشترك يقدم على البيانات المالية', () {
      // sharedDevice=true يأخذ أولوية حتى لو hasFinancialData=false.
      expect(
        SecurityPolicyEngine.recommend(
          hasFinancialData: false,
          sharedDevice: true,
        ),
        AutoLockTimeout.immediate,
      );
    });
  });

  group('SecurityPolicyEngine — ثوابت', () {
    test('defaultMaxAttempts = 5', () {
      expect(SecurityPolicyEngine.defaultMaxAttempts, 5);
    });

    test('defaultClipboardClearDelay = 30 ثانية', () {
      expect(
        SecurityPolicyEngine.defaultClipboardClearDelay,
        const Duration(seconds: 30),
      );
    });

    test('escalatingDelays يحوي 4 مستويات', () {
      expect(SecurityPolicyEngine.escalatingDelays.length, 4);
      expect(SecurityPolicyEngine.escalatingDelays.containsKey(5), isTrue);
      expect(SecurityPolicyEngine.escalatingDelays.containsKey(7), isTrue);
      expect(SecurityPolicyEngine.escalatingDelays.containsKey(10), isTrue);
      expect(SecurityPolicyEngine.escalatingDelays.containsKey(15), isTrue);
    });
  });
}
