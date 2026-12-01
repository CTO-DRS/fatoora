/// محرك كلمة السحرية (Wake-word): بوابة تنصت ذكية للأوامر الصوتية —
/// Dart خالص بلا أي اعتماد خارجي (تُختبر وحدةً على Dart SDK دون Flutter).
///
/// الفكرة: في وضع الاستماع المستمر يمر عبر الميكروفون كل كلام محيط،
/// فتملأ حقل البحث بجلسات حديث متاجر لم يطلبها المستخدم. هذا المحرك
/// بوابة نصية نقية: لا يمر أمر إلا إذا بدأ بكلمة السحرية (مثل
/// «يا فاتورة…»)، والباقي يُتجاهل صامتاً — ومعلَم نصّي واحد يُقاس
/// بالاختبار لا بالإحساس.
///
/// القواعد المثبتة:
/// - المطابقة على مستوى **الكلمات المستقلة** بعد تطبيع عربي لكل كلمة
///   (نزع التشكيل، توحيد الألف والياء والتاء المربوطة) — كلمة سحرية
///   داخل كلمة أخرى (مثل «الفاتورة») لا تشعل البوابة.
/// - عبارة السحرية قد تكون من أكثر من كلمة («يا فاتورة») — تُطابَق
///   كمتتالية كلمات متتالية في النص، وأول ظهور هو المتحكم.
/// - النص بعد العبارة هو الأمر المسلَّم كما نطق به المستخدم (بدون
///   تطبيع — المحلل الأم يريد النص الأصلي).
/// - مهلة تهدئة بعد كل تفعيل: تكرار العبارة داخل مهلتها لا يشعل
///   البوابة ثانية (حماية من السجع المتكرر في جلسة واحدة).
/// - النص الفارغ لا يطابق أبداً.
library;

import '../intelligence/text_utils.dart';

/// نتيجة تقييم محرك كلمة السحرية.
class WakeWordMatch {
  /// هل شعلت البوابة؟ (true = مرّر [commandText] كأمر، false = تجاهل).
  final bool matched;

  /// الأمر بعد كلمة السحرية كما نُطق — قد يكون فارغاً إذا نطق المستخدم
  /// العبارة وحدها (عندها المستدعي يفتح حقل الإدخال فارغاً أو يستمع
  /// للأمر التالي حسب تصميمه).
  final String commandText;

  const WakeWordMatch({required this.matched, required this.commandText});

  /// لا مطابقة — ثابت موحد لتفادي بناء كائنات في كل رفض.
  static const WakeWordMatch none = WakeWordMatch(
    matched: false,
    commandText: '',
  );

  @override
  bool operator ==(Object other) =>
      other is WakeWordMatch &&
      other.matched == matched &&
      other.commandText == commandText;

  @override
  int get hashCode => Object.hash(matched, commandText);

  @override
  String toString() =>
      'WakeWordMatch(matched: $matched, commandText: "$commandText")';
}

/// محرك كلمة السحرية: بوابة نصية حتمية للأوامر الصوتية.
class WakeWordEngine {
  /// كلمة السحرية الافتراضية — قصيرة وسهلة النطق وقليلة الوقوع عفوًا
  /// في الكلام المحيط، وحرف «يا» في بدايتها يجعلها نداءً لا وصفاً.
  static const String defaultWakePhrase = 'يا فاتورة';

  /// أقصى طول مسموح لعبارة مخصصة (بعد إجتزاء الفراغات) — يمنع نصاً
  /// هائلاً لن يُنطق أصلاً ويحمي حقول الواجهة من التشوه.
  static const int maxPhraseLength = 40;

  /// أقصى عدد كلمات في عبارة مخصصة — عبارة أطول من ذلك لن تُنطق
  /// كاملةً غالباً فتبقى البوابة صامتة بلا خطأ يذكر.
  static const int maxPhraseWords = 6;

  /// تحقق نقدي من عبارة كلمة السحرية المخصصة (v0.3.16).
  ///
  /// يعيد `null` إذا صحت العبارة، أو رسالة خطأ عربية صريحة تُعرض
  /// في الواجهة عند رفضها:
  /// - فارغة أو فراغات فقط.
  /// - أطول من [maxPhraseLength] حرفًا.
  /// - أكثر من [maxPhraseWords] كلمة.
  /// - لا تنتج أي كلمة قابلة للمطابقة بعد التطبيع (رموز فقط مثل ««»»).
  /// لا تلمس هذه الدالة التفضيلات ولا أي حالة — نقية للاختبار.
  static String? validateCustomPhrase(String phrase) {
    final t = phrase.trim();
    if (t.isEmpty) {
      return 'أدخل عبارة كلمة السحرية — لا يمكن أن تكون فارغة.';
    }
    if (t.length > maxPhraseLength) {
      return 'العبارة أطول من الحد ($maxPhraseLength حرفًا) — '
          'اختر عبارة قصيرة سهلة النطق.';
    }
    final words = t.split(RegExp(r'\s+'));
    if (words.length > maxPhraseWords) {
      return 'العبارة أكثر من $maxPhraseWords كلمات — '
          'اختر عبارة أقصر كي تُنطق كاملة.';
    }
    if (_tokenize(t).isEmpty) {
      return 'العبارة لا تحتوي أي كلمة قابلة للمطابقة — '
          'استخدم حروفًا أو أرقامًا لا رموزًا فقط.';
    }
    return null;
  }

  /// المهلة الافتراضية للتهدئة بعد تفعيل ناجح.
  static const Duration defaultCooldown = Duration(seconds: 10);

  /// دالة الوقت القابلة للحقن — للاختبار دون انتظار حقيقي.
  final DateTime Function() _now;

  /// عبارة السحرية (نص خام كما ستُعرض في الواجهة).
  final String wakePhrase;

  /// مهلة التهدئة بين تفعيلين متتاليين.
  final Duration cooldown;

  /// كلمات العبارة مطبَّعة (مرجع للمقارنة لكل تقييم).
  final List<String> _phraseTokens;

  /// آخر تفعيل ناجح — لحساب التهدئة (null = لم يُفعَّل بعد).
  DateTime? _lastActivation;

  WakeWordEngine({
    this.wakePhrase = defaultWakePhrase,
    this.cooldown = defaultCooldown,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now,
       _phraseTokens = _tokenize(wakePhrase) {
    if (_phraseTokens.isEmpty) {
      throw ArgumentError.value(
        wakePhrase,
        'wakePhrase',
        'عبارة كلمة السحرية لا تنتج أي كلمة قابلة للمطابقة',
      );
    }
  }

  /// تقييم نص التعرف الصوتي: هل يشعل البوابة الآن؟ وما الأمر بعدها؟
  ///
  /// القواعد:
  /// 1) نص فارغ → لا مطابقة.
  /// 2) تهدئة نشطة (منذ آخر تفعيل أقل من [cooldown]) → لا مطابقة حتى
  ///    لو احتوى النص العبارة — لا يُستهلك التفعيل.
  /// 3) العبارة ككلمات مستقلة متتالية في أي موضع → تفعيل، والأمر هو
  ///    النص الخام بعد آخر كلمة من العبارة (مُجتزأ الفراغات).
  WakeWordMatch evaluate(String recognizedText, {DateTime? now}) {
    final t = now ?? _now();
    if (recognizedText.trim().isEmpty) return WakeWordMatch.none;

    // تهدئة نشطة: نرفض بلا استهلاك التفعيل ولا تحديث الوقت.
    final last = _lastActivation;
    if (last != null && t.difference(last) < cooldown) {
      return WakeWordMatch.none;
    }

    final rawTokens = recognizedText.trim().split(RegExp(r'\s+'));
    final normTokens = [
      for (final raw in rawTokens) _tokenizeWord(raw),
    ];
    // كل كلمة خام قد تنتج أكثر من كلمة مطبَّعة (نادر: كلمة بترقيمين
    // مثلاً) — نطابق على المتتالية المسطحة مع حفظ حدودها الخام.
    final flat = <String>[];
    final rawIndex = <int>[]; // فهرس الكلمة الخام الأصلية لكل كلمة مطبَّعة.
    for (var i = 0; i < normTokens.length; i++) {
      for (final n in normTokens[i]) {
        flat.add(n);
        rawIndex.add(i);
      }
    }

    final phraseLen = _phraseTokens.length;
    for (var start = 0; start + phraseLen <= flat.length; start++) {
      var ok = true;
      for (var j = 0; j < phraseLen; j++) {
        if (flat[start + j] != _phraseTokens[j]) {
          ok = false;
          break;
        }
      }
      if (!ok) continue;

      // أول ظهور هو المتحكم.
      final lastPhraseRaw = rawIndex[start + phraseLen - 1];
      if (lastPhraseRaw + 1 >= rawTokens.length) {
        // العبارة آخر النص: تفعيل بأمر فارغ.
        _lastActivation = t;
        return const WakeWordMatch(matched: true, commandText: '');
      }
      final commandText = rawTokens.sublist(lastPhraseRaw + 1).join(' ');
      _lastActivation = t;
      return WakeWordMatch(matched: true, commandText: commandText);
    }

    return WakeWordMatch.none;
  }

  /// إعادة ضبط التهدئة يدوياً (عند إيقاف/بدء جلسة استماع جديدة).
  void reset() => _lastActivation = null;

  /// هل البوابة في تهدئة الآن؟ (لعرض حالة الواجهة).
  bool isCoolingDown({DateTime? now}) {
    final t = now ?? _now();
    final last = _lastActivation;
    return last != null && t.difference(last) < cooldown;
  }

  /// تطبيع كلمة خام إلى كلمات مطبَّعة — نزع علامات الترقيم المحيطة
  /// (حروف وغير حروف: الفاصلة العربية «،» والفاصلة المنقوطة «؛»
  /// وعلامة الاستفهام «؟» والنقاط والاقتباسات) قبل التطبيع حتى لا
  /// تفشل المطابقة بسبب علامة لصقت نهاية العبارة.
  static List<String> _tokenizeWord(String raw) {
    final cleaned = raw.replaceAll(
      RegExp(r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$', unicode: true),
      '',
    );
    if (cleaned.isEmpty) return const [];
    final norm = normalizeArabic(cleaned);
    if (norm.isEmpty) return const [];
    return norm.split(' ');
  }

  /// تطبيع العبارة كاملة إلى كلمات مرجعية.
  static List<String> _tokenize(String phrase) {
    final tokens = <String>[];
    for (final raw in phrase.trim().split(RegExp(r'\s+'))) {
      tokens.addAll(_tokenizeWord(raw));
    }
    return tokens;
  }
}
