import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/voice/enhanced_voice_parser.dart';

void main() {
  group('EnhancedVoiceParser — detectAction', () {
    test('بيع', () {
      expect(
        EnhancedVoiceParser.detectAction('أنشئ فاتورة لمحمد'),
        BusinessAction.sell,
      );
    });
    test('خلص', () {
      expect(
        EnhancedVoiceParser.detectAction('خلص الفاتورة'),
        BusinessAction.clearance,
      );
    });
    test('تحصيل', () {
      expect(
        EnhancedVoiceParser.detectAction('حصّل 500 من أحمد'),
        BusinessAction.collect,
      );
    });
    test('تقرير', () {
      expect(
        EnhancedVoiceParser.detectAction('اعرض التقرير'),
        BusinessAction.report,
      );
    });
    test('شراء', () {
      expect(
        EnhancedVoiceParser.detectAction('اشتري 10 كراتين'),
        BusinessAction.buy,
      );
    });
    test('غير محدد', () {
      expect(EnhancedVoiceParser.detectAction('مرحبا'), BusinessAction.unknown);
    });
  });

  group('EnhancedVoiceParser — extractWordNumbers', () {
    test('أرقام بسيطة', () {
      expect(EnhancedVoiceParser.extractWordNumbers('خمسة كراتين'), [5.0]);
    });
    test('رقم + رقم', () {
      expect(EnhancedVoiceParser.extractWordNumbers('عشرة وثلاثة'), [
        10.0,
        3.0,
      ]);
    });
    test('مئة وألف', () {
      expect(EnhancedVoiceParser.extractWordNumbers('مئة وألف'), [
        100.0,
        1000.0,
      ]);
    });
    test('لا أرقام', () {
      expect(EnhancedVoiceParser.extractWordNumbers('فاتورة لمحمد'), isEmpty);
    });
    test('تطبيع الهمزات (اثنان)', () {
      expect(EnhancedVoiceParser.extractWordNumbers('اثنان'), [2.0]);
    });
  });

  group('EnhancedVoiceParser — detectCurrency', () {
    test('ريال سعودي', () {
      expect(
        EnhancedVoiceParser.detectCurrency('بسعر 50 ريال'),
        DetectedCurrency.sar,
      );
    });
    test('دولار', () {
      expect(
        EnhancedVoiceParser.detectCurrency('50 دولار'),
        DetectedCurrency.usd,
      );
    });
    test('درهم', () {
      expect(
        EnhancedVoiceParser.detectCurrency('50 درهم'),
        DetectedCurrency.aed,
      );
    });
    test('لا عملة', () {
      expect(EnhancedVoiceParser.detectCurrency('فاتورة'), isNull);
    });
  });

  group('EnhancedVoiceParser — detectRelativeDate', () {
    test('اليوم', () {
      final now = DateTime(2026, 12, 4);
      final d = EnhancedVoiceParser.detectRelativeDate('اليوم', now: now);
      expect(d, now);
    });
    test('أمس', () {
      final now = DateTime(2026, 12, 4);
      final d = EnhancedVoiceParser.detectRelativeDate('أمس', now: now);
      expect(d, now.subtract(const Duration(days: 1)));
    });
    test('الشهر الماضي', () {
      final now = DateTime(2026, 12, 4);
      final d = EnhancedVoiceParser.detectRelativeDate(
        'الشهر الماضي',
        now: now,
      );
      expect(d, DateTime(2026, 11, 4));
    });
    test('لا تاريخ', () {
      expect(EnhancedVoiceParser.detectRelativeDate('فاتورة'), isNull);
    });
  });

  group('EnhancedVoiceParser — isCompoundCommand', () {
    test('أمر مركب (إنشاء + خلص)', () {
      expect(
        EnhancedVoiceParser.isCompoundCommand('أنشئ فاتورة لمحمد وخلصها'),
        isTrue,
      );
    });
    test('أمر بسيط', () {
      expect(EnhancedVoiceParser.isCompoundCommand('فاتورة لمحمد'), isFalse);
    });
    test('أمر مركب (إنشاء + تحصيل)', () {
      expect(
        EnhancedVoiceParser.isCompoundCommand('فاتورة لمحمد وحصّل 500'),
        isTrue,
      );
    });
  });

  group('EnhancedVoiceParser — extractSubActions', () {
    test('إنشاء + خلص', () {
      final actions = EnhancedVoiceParser.extractSubActions(
        'أنشئ فاتورة وخلصها',
      );
      expect(actions, contains(BusinessAction.sell));
      expect(actions, contains(BusinessAction.clearance));
    });
    test('إنشاء + تحصيل', () {
      final actions = EnhancedVoiceParser.extractSubActions('فاتورة وحصّل');
      expect(actions, contains(BusinessAction.sell));
      expect(actions, contains(BusinessAction.collect));
    });
  });

  group('EnhancedVoiceParser — extractClientName', () {
    test('فاتورة لـمحمد', () {
      expect(EnhancedVoiceParser.extractClientName('فاتورة لـمحمد'), 'محمد');
    });
    test('فاتورة لمحمد', () {
      expect(EnhancedVoiceParser.extractClientName('فاتورة لمحمد'), 'محمد');
    });
    test('لا عميل', () {
      expect(EnhancedVoiceParser.extractClientName('مرحبا'), '');
    });
  });

  group('EnhancedVoiceParser — parse (شامل)', () {
    test('أمر كامل', () {
      final cmd = EnhancedVoiceParser.parse(
        'أنشئ فاتورة لـمحمد بخمسة كراتين بسعر 50 ريال',
      );
      expect(cmd.action, BusinessAction.sell);
      expect(cmd.extractedNumbers, contains(5.0));
      expect(cmd.detectedCurrency, DetectedCurrency.sar);
      expect(cmd.clientName, isNotEmpty);
      expect(cmd.confidence, greaterThan(0.5));
    });

    test('أمر مركب', () {
      final cmd = EnhancedVoiceParser.parse('أنشئ فاتورة لمحمد وخلصها');
      expect(cmd.isCompound, isTrue);
      expect(cmd.subActions.length, 2);
      expect(cmd.subActions, contains(BusinessAction.sell));
      expect(cmd.subActions, contains(BusinessAction.clearance));
    });

    test('تاريخ نسبي', () {
      final now = DateTime(2026, 12, 4);
      final cmd = EnhancedVoiceParser.parse('حصّل دفعة من أمس', now: now);
      expect(cmd.relativeDate, isNotNull);
      expect(cmd.action, BusinessAction.collect);
    });

    test('ثقة منخفضة لأمر غامض', () {
      final cmd = EnhancedVoiceParser.parse('مرحبا');
      expect(cmd.action, BusinessAction.unknown);
      expect(cmd.confidence, lessThan(0.3));
    });
  });

  group('BusinessAction — labels', () {
    test('كل إجراء له label', () {
      for (final a in BusinessAction.values) {
        expect(a.label, isNotEmpty);
      }
    });
  });

  group('DetectedCurrency — symbols', () {
    test('كل عملة لها symbol', () {
      for (final c in DetectedCurrency.values) {
        expect(c.symbol, isNotEmpty);
      }
    });
  });
}
