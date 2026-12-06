/// اختبارات انحدار محرك كلمة السحرية (Wake-word) — v0.3.15.
///
/// المحرك نقي Dart خالص: هذه الاختبارات تعمل تحت flutter_test كما هي
/// وتمرّر أيضاً بمرآة فحص دخاني على Dart SDK بلا Flutter.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:fatoora/voice/wake_word_engine.dart';

void main() {
  group('المطابقة الأساسية', () {
    test('عبارة متبوعة بأمر كامل — الأمر هو ما بعد العبارة', () {
      final engine = WakeWordEngine();
      final m = engine.evaluate('يا فاتورة أنشئ فاتورة لمحمد');
      expect(m.matched, isTrue);
      expect(m.commandText, 'أنشئ فاتورة لمحمد');
    });

    test('عبارة وحدها بلا أمر — تفعيل بأمر فارغ', () {
      final engine = WakeWordEngine();
      final m = engine.evaluate('يا فاتورة');
      expect(m.matched, isTrue);
      expect(m.commandText, isEmpty);
    });

    test('فراغات زائدة حول العبارة والأمر تُهمل', () {
      final engine = WakeWordEngine();
      final m = engine.evaluate('   يا   فاتورة    أنشئ فاتورة   لمحمد   ');
      expect(m.matched, isTrue);
      expect(m.commandText, 'أنشئ فاتورة لمحمد');
    });

    test('النص الفارغ لا يطابق أبداً', () {
      final engine = WakeWordEngine();
      expect(engine.evaluate('').matched, isFalse);
      expect(engine.evaluate('   ').matched, isFalse);
    });
  });

  group('التطبيع العربي', () {
    test('التشكيل لا يمنع المطابقة', () {
      final engine = WakeWordEngine();
      final m = engine.evaluate('يَا فَاتُورَة أنشئ فاتورة لمحمد');
      expect(m.matched, isTrue);
      expect(m.commandText, 'أنشئ فاتورة لمحمد');
    });

    test('التاء المربوطة مقابل الهاء تطابق واحد', () {
      final engine = WakeWordEngine();
      final m = engine.evaluate('يا فاتوره أنشئ فاتورة لمحمد');
      expect(m.matched, isTrue);
      expect(m.commandText, 'أنشئ فاتورة لمحمد');
    });

    test('تنويعات الألف (أ/إ/آ) تطابق الألف الساكنة', () {
      final engine = WakeWordEngine();
      final m = engine.evaluate('يأ فاتورة اعمِل فاتورة جديدة');
      expect(m.matched, isTrue);
      expect(m.commandText, 'اعمِل فاتورة جديدة');
    });
  });

  group('حدود الكلمات ومنع الإيجابيات الزائفة', () {
    test('العبارة داخل كلمة واحدة («يافاتورة») لا تشعل البوابة', () {
      final engine = WakeWordEngine();
      final m = engine.evaluate('يافاتورة أنشئ فاتورة');
      expect(m.matched, isFalse);
    });

    test('كلمة تحوي «فاتورة» وحدها («الفاتورة») لا تكفي — العبارة كلمتان', () {
      final engine = WakeWordEngine();
      final m = engine.evaluate('الفاتورة رقم خمسة');
      expect(m.matched, isFalse);
    });

    test('كلمة «فاتورة» وحدها بلا «يا» لا تشعل البوابة', () {
      final engine = WakeWordEngine();
      final m = engine.evaluate('فاتورة أنشئ فاتورة لمحمد');
      expect(m.matched, isFalse);
    });

    test('علامات الترقيم المحيطة بالعبارة لا تمنع المطابقة', () {
      final engine = WakeWordEngine();
      final m = engine.evaluate('يا فاتورة، أنشئ فاتورة لمحمد');
      expect(m.matched, isTrue);
      expect(m.commandText, 'أنشئ فاتورة لمحمد');
    });

    test('كلام محيط عادي لا يمرّ إطلاقاً', () {
      final engine = WakeWordEngine();
      for (final text in [
        'مؤسسة النور للتجارة',
        'سعر السكر كم',
        'أهلاً وسهلاً بالضيف',
        'سكر أرز زيت',
      ]) {
        expect(engine.evaluate(text).matched, isFalse, reason: text);
      }
    });
  });

  group('عبارة متعددة الظهور', () {
    test('أول ظهور هو المتحكم — الأمر بين الظهورين يُتجاهل', () {
      final engine = WakeWordEngine();
      final m = engine.evaluate('يا فاتورة يا فاتورة أنشئ فاتورة');
      expect(m.matched, isTrue);
      expect(m.commandText, 'يا فاتورة أنشئ فاتورة');
    });
  });

  group('التهدئة (cooldown)', () {
    test('تفعيل ثانٍ داخل المهلة لا يشعل البوابة', () {
      var t = DateTime(2026, 12, 1, 10);
      final engine = WakeWordEngine(now: () => t);

      // إصلاح v0.3.16: نص هذا السطر كان يفقد «لمحمد» في دفعة v0.3.15
      // فكان يفشل في CI (الأمر بعد العبارة = «أنشئ فاتورة» لا «…لمحمد»).
      final first = engine.evaluate('يا فاتورة أنشئ فاتورة لمحمد', now: t);
      expect(first.matched, isTrue);
      expect(first.commandText, 'أنشئ فاتورة لمحمد');

      t = t.add(const Duration(seconds: 5));
      final second = engine.evaluate('يا فاتورة ابحث عن سكر', now: t);
      expect(second.matched, isFalse);
    });

    test('بعد انتهاء المهلة تشعل البوابة من جديد', () {
      var t = DateTime(2026, 12, 1, 10);
      final engine = WakeWordEngine(
        now: () => t,
        cooldown: const Duration(seconds: 10),
      );

      expect(engine.evaluate('يا فاتورة أنشئ فاتورة', now: t).matched, isTrue);

      t = t.add(const Duration(seconds: 10, milliseconds: 1));
      final m = engine.evaluate('يا فاتورة ابحث عن سكر', now: t);
      expect(m.matched, isTrue);
      expect(m.commandText, 'ابحث عن سكر');
    });

    test('نص داخل التهدئة لا يستهلك ولا يُحدّث آخر تفعيل', () {
      var t = DateTime(2026, 12, 1, 10);
      final engine = WakeWordEngine(now: () => t);

      expect(engine.evaluate('يا فاتورة أمر أول', now: t).matched, isTrue);

      // داخل التهدئة: حتى النص الحاوي العبارة يُرفض.
      t = t.add(const Duration(seconds: 3));
      expect(engine.evaluate('يا فاتورة أمر ثانٍ', now: t).matched, isFalse);
      expect(engine.isCoolingDown(now: t), isTrue);

      // بعدها مباشرة (10 ثوانٍ من التفعيل الأول لا من المحاولة المرفوضة):
      t = t.add(const Duration(seconds: 7));
      final m = engine.evaluate('يا فاتورة أمر ثانٍ', now: t);
      expect(m.matched, isTrue);
      expect(m.commandText, 'أمر ثانٍ');
    });

    test('reset يعيد فتح البوابة فوراً', () {
      final t = DateTime(2026, 12, 1, 10);
      final engine = WakeWordEngine(now: () => t);

      expect(engine.evaluate('يا فاتورة أمر أول', now: t).matched, isTrue);
      expect(engine.evaluate('يا فاتورة أمر ثانٍ', now: t).matched, isFalse);
      engine.reset();
      final m = engine.evaluate('يا فاتورة أمر ثانٍ', now: t);
      expect(m.matched, isTrue);
      expect(m.commandText, 'أمر ثانٍ');
    });
  });

  group('إعدادات المحرك', () {
    test('عبارة سحرية مخصصة تُحترم', () {
      final engine = WakeWordEngine(wakePhrase: 'يا مساعد');
      expect(
        engine.evaluate('يا مساعد أنشئ فاتورة لمحمد').commandText,
        'أنشئ فاتورة لمحمد',
      );
      expect(engine.evaluate('يا فاتورة أنشئ فاتورة').matched, isFalse);
    });

    test('عبارة فارغة أو فراغات تُرفض عند البناء', () {
      expect(() => WakeWordEngine(wakePhrase: '   '), throwsArgumentError);
    });
  });

  group('تحقق العبارة المخصصة (v0.3.16)', () {
    test('العبارة الافتراضية والعبارات الصحية تُقبل (null)', () {
      expect(WakeWordEngine.validateCustomPhrase('يا فاتورة'), isNull);
      expect(WakeWordEngine.validateCustomPhrase('يا مساعد'), isNull);
      // فراغات زائدة لا تفسد.
      expect(WakeWordEngine.validateCustomPhrase('  يا  مساعد  '), isNull);
      // عبارة بحرف واحد مقبولة — قصيرة وتمر التطبيع.
      expect(WakeWordEngine.validateCustomPhrase('زَين'), isNull);
    });

    test('الفارغة أو الفراغات فقط تُرفض برسالة عربية', () {
      expect(WakeWordEngine.validateCustomPhrase(''), isNotNull);
      expect(WakeWordEngine.validateCustomPhrase('   '), isNotNull);
      expect(WakeWordEngine.validateCustomPhrase(''), contains('فارغة'));
    });

    test('العبارة الأطول من الحد تُرفض برسالة الطول', () {
      final long = 'أ' * (WakeWordEngine.maxPhraseLength + 1);
      final err = WakeWordEngine.validateCustomPhrase(long);
      expect(err, isNotNull);
      expect(err, contains('${WakeWordEngine.maxPhraseLength}'));
      // نفس الطول على الحد يُقبل.
      expect(
        WakeWordEngine.validateCustomPhrase(
          'أ' * WakeWordEngine.maxPhraseLength,
        ),
        isNull,
      );
    });

    test('العبارة الأكثر من عدد الكلمات تُرفض برسالة الكلمات', () {
      final words = List.filled(
        WakeWordEngine.maxPhraseWords + 1,
        'كلمة',
      ).join(' ');
      final err = WakeWordEngine.validateCustomPhrase(words);
      expect(err, isNotNull);
      expect(err, contains('${WakeWordEngine.maxPhraseWords}'));
      // نفس العدد على الحد يُقبل.
      expect(
        WakeWordEngine.validateCustomPhrase(
          List.filled(WakeWordEngine.maxPhraseWords, 'كلمة').join(' '),
        ),
        isNull,
      );
    });

    test('عبارة رموز فقط بلا كلمات قابلة للمطابقة تُرفض', () {
      final err = WakeWordEngine.validateCustomPhrase('«» !! ؟؟');
      expect(err, isNotNull);
      expect(err, contains('قابلة للمطابقة'));
    });

    test('عبارة مخصصة صالحة تُبني بها بوابة تعمل فعلاً', () {
      const custom = 'يا أعمال';
      expect(WakeWordEngine.validateCustomPhrase(custom), isNull);
      final engine = WakeWordEngine(wakePhrase: custom);
      final m = engine.evaluate('يا أعمال افتح المخزون');
      expect(m.matched, isTrue);
      expect(m.commandText, 'افتح المخزون');
      // الكلمة القديمة لا تشعل البوابة الجديدة.
      expect(engine.evaluate('يا فاتورة افتح المخزون').matched, isFalse);
    });
  });

  group('دمج الواجهة المفترض (نفس منطق مركز الأوامر)', () {
    test(
      'بوابة مفعّلة: أمر مسموع من محادثة عادية يُتجاهل، أمر بالعبارة يمرّ',
      () {
        final engine = WakeWordEngine();
        // محادثة عادية في المحل.
        expect(engine.evaluate('كم سعر الأرز اليوم عندك').matched, isFalse);
        // النداء الصحيح يمرّ بالأمر كاملاً كما نُطق.
        final m = engine.evaluate(
          'يا فاتورة أنشئ فاتورة لمؤسسة النور، 10 كراتين سكر بسعر 120',
        );
        expect(m.matched, isTrue);
        expect(
          m.commandText,
          'أنشئ فاتورة لمؤسسة النور، 10 كراتين سكر بسعر 120',
        );
      },
    );

    test('المساواة بين نتائج المطابقة نفسها', () {
      const a = WakeWordMatch(matched: true, commandText: 'أ');
      const b = WakeWordMatch(matched: true, commandText: 'أ');
      expect(a, equals(b));
      expect(WakeWordMatch.none.matched, isFalse);
    });
  });
}
