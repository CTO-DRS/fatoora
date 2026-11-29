/// خدمة الأوامر الصوتية: تحويل الكلام إلى نص عربي ثم تمريره للمحلل.
///
/// تعتمد speech_to_text (محرك النظام — يعمل دون إنترنت على معظم
/// الأجهزة الحديثة). النص الناتج يُمرر لـ ArabicInvoiceParser أو
/// مساعد «اسأل دفتر» حسب الصيغة — ولا شيء يُرسل للسحابة من هنا.
///
/// وضعان:
/// - أمر واحد: يستمع حتى انتهاء الكلام ثم يوقف (الافتراضي).
/// - وضع مستمر (جديد 2.1.1): يعيد بدء الاستماع تلقائياً بعد كل أمر
///   منجَز حتى يستدعي المستدعي [stop] — يُوقف عند أي خطأ أو فقد
///   صلاحية الميكروفون، ولا يعيد المحاولة بلا نهاية عند الفشل المتكرر.
library;

import 'dart:async';

import 'package:speech_to_text/speech_to_text.dart' as stt;

/// حالة خدمة الصوت.
enum VoiceState { idle, listening, processing, error }

/// خدمة الصوت (تغليف speech_to_text مع إدارة الحالة والوضع المستمر).
class VoiceCommandService {
  final stt.SpeechToText _speech = stt.SpeechToText();

  VoiceState _state = VoiceState.idle;
  VoiceState get state => _state;

  String? _lastError;
  String? get lastError => _lastError;

  /// هل الوضع المستمر مفعّل الآن؟
  bool _continuous = false;
  bool get isContinuous => _continuous;

  /// عدد الأخطاء المتتالية في الوضع المستمر — نوقف بعد 3 لتفادي
  /// حلقة إعادة تشغيل لا تنتهي على أجهزة بلا ميكروفون.
  int _consecutiveErrors = 0;

  Timer? _restartTimer;

  /// هل التعرّف الصوتي متاح على الجهاز؟
  Future<bool> isAvailable() async {
    try {
      return await _speech.initialize(
        onStatus: (status) {
          if (status == 'done' || status == 'notListening') {
            // في الوضع المستمر لا نعدّل الحالة هنا — إعادة البدء
            // تتولى من نهاية النتيجة أو مؤقت الأمان.
            if (!_continuous) _state = VoiceState.idle;
          }
        },
        onError: (error) {
          _state = VoiceState.error;
          _lastError = error.errorMsg;
          _continuous = false;
        },
      );
    } catch (e) {
      _state = VoiceState.error;
      _lastError = '$e';
      return false;
    }
  }

  /// بدء الاستماع: يتراكم النص ويعاود النتيجة عند التوقف.
  ///
  /// [onPartial] تحديثات نصية جزئية أثناء الكلام (للعرض الحي).
  /// [onDone] النص النهائي بعد انتهاء الكلام أو المهلة.
  Future<bool> startListening({
    required void Function(String text) onDone,
    void Function(String partial)? onPartial,
    String localeId = 'ar',
  }) async {
    final available = await isAvailable();
    if (!available) {
      _state = VoiceState.error;
      _lastError = 'التعرف الصوتي غير متاح على هذا الجهاز';
      return false;
    }
    _state = VoiceState.listening;
    try {
      await _speech.listen(
        onResult: (result) {
          if (result.finalResult) {
            _state = VoiceState.processing;
            onDone(result.recognizedWords.trim());
            _state = VoiceState.idle;
          } else {
            onPartial?.call(result.recognizedWords);
          }
        },
        localeId: localeId,
        listenOptions: stt.SpeechListenOptions(
          cancelOnError: true,
          partialResults: true,
          listenMode: stt.ListenMode.dictation,
        ),
      );
      return true;
    } catch (e) {
      _state = VoiceState.error;
      _lastError = '$e';
      return false;
    }
  }

  /// إيقاف الاستماع يدوياً (وإلغاء الوضع المستمر).
  Future<void> stop() async {
    _continuous = false;
    _restartTimer?.cancel();
    _restartTimer = null;
    try {
      await _speech.stop();
    } catch (_) {
      // تجاهل.
    }
    _state = VoiceState.idle;
  }

  // ---------- الوضع المستمر (جديد 2.1.1) ----------

  /// بدء وضع الاستماع المستمر: بعد كل أمر منجَز يعاد فتح الميكروفون
  /// تلقائياً حتى استدعاء [stop] أو خطأ متكرر.
  ///
  /// [onCommand] يُستدعى بكل نص نهائي منجز (يُعالَج كأمر مستقل).
  /// [onPartial] تحديثات نصية جزئية أثناء الكلام.
  /// [onStateChange] إشعار بتغير حالة الخدمة (لتحديث الواجهة).
  /// [onStopped] يُستدعى مرة واحدة عند توقف الوضع المستمر نهائياً
  /// (بطلب يدوي أو خطأ متكرر) لإطفاء مؤشر الواجهة.
  Future<bool> startContinuous({
    required void Function(String text) onCommand,
    void Function(String partial)? onPartial,
    void Function(VoiceState state)? onStateChange,
    VoidCallback0? onStopped,
    String localeId = 'ar',
  }) async {
    if (_continuous) return true; // مفعّل بالفعل.
    _continuous = true;
    _consecutiveErrors = 0;
    onStateChange?.call(VoiceState.listening);
    final ok = await _listenOnce(
      onCommand: onCommand,
      onPartial: onPartial,
      onStateChange: onStateChange,
      onStopped: onStopped,
      localeId: localeId,
    );
    if (!ok) {
      _continuous = false;
      onStateChange?.call(VoiceState.error);
      onStopped?.call();
    }
    return ok;
  }

  /// جلسة استماع واحدة داخل الوضع المستمر، ثم إعادة الجدولة.
  Future<bool> _listenOnce({
    required void Function(String text) onCommand,
    void Function(String partial)? onPartial,
    void Function(VoiceState state)? onStateChange,
    VoidCallback0? onStopped,
    required String localeId,
  }) async {
    final available = await isAvailable();
    if (!available) {
      _state = VoiceState.error;
      _lastError = 'التعرف الصوتي غير متاح على هذا الجهاز';
      return false;
    }
    _state = VoiceState.listening;
    onStateChange?.call(_state);
    try {
      await _speech.listen(
        onResult: (result) {
          if (result.finalResult) {
            final text = result.recognizedWords.trim();
            _state = VoiceState.processing;
            onStateChange?.call(_state);
            _consecutiveErrors = 0; // نجاح — نصفّر العداد.
            if (text.isNotEmpty) onCommand(text);
            _scheduleRestart(
              onCommand: onCommand,
              onPartial: onPartial,
              onStateChange: onStateChange,
              onStopped: onStopped,
              localeId: localeId,
            );
          } else {
            onPartial?.call(result.recognizedWords);
          }
        },
        localeId: localeId,
        listenOptions: stt.SpeechListenOptions(
          cancelOnError: false, // ندير الأخطاء بأنفسنا لنعيد الجدولة.
          partialResults: true,
          listenMode: stt.ListenMode.dictation,
        ),
      );
      return true;
    } catch (e) {
      _state = VoiceState.error;
      _lastError = '$e';
      _consecutiveErrors++;
      if (_continuous && _consecutiveErrors < 3) {
        _scheduleRestart(
          onCommand: onCommand,
          onPartial: onPartial,
          onStateChange: onStateChange,
          onStopped: onStopped,
          localeId: localeId,
        );
        return true;
      }
      return false;
    }
  }

  /// إعادة فتح الميكروفون بعد مهلة قصيرة بين الأوامر — وتوقف نهائياً
  /// عند الفشل المتكرر (تفادي حلقة لا تنتهي على أجهزة بلا ميكروفون).
  void _scheduleRestart({
    required void Function(String text) onCommand,
    void Function(String partial)? onPartial,
    void Function(VoiceState state)? onStateChange,
    VoidCallback0? onStopped,
    required String localeId,
  }) {
    if (!_continuous) {
      onStateChange?.call(VoiceState.idle);
      onStopped?.call();
      return;
    }
    _restartTimer?.cancel();
    _restartTimer = Timer(const Duration(milliseconds: 350), () async {
      if (!_continuous) return;
      final ok = await _listenOnce(
        onCommand: onCommand,
        onPartial: onPartial,
        onStateChange: onStateChange,
        onStopped: onStopped,
        localeId: localeId,
      );
      if (!ok && _continuous) {
        _continuous = false;
        _state = VoiceState.error;
        onStateChange?.call(_state);
        onStopped?.call();
      }
    });
  }
}

/// توقيع بسيط لدالة بلا معاملات — يُستخدم لاستدعاءات إشعار التوقف.
typedef VoidCallback0 = void Function();
