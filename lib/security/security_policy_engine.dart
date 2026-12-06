/// محرك سياسة القفل التلقائي الذكي ومسح الذاكرة (البند 14 — أمان إضافي).
///
/// يحسّن أمان التطبيق عبر:
/// - **سياسة قفل مرنة**: مهلة قابلة للضبط (فوري/1د/5د/15د/30د) بدل
///   الثابتة. كل مهلة لها وصف عربي وحالة استخدام.
/// - **قفل فوري عند تبديل التطبيق**: إن فُعّل، يقفل التطبيق فور
///   مغادرته (لا ينتظر المهلة) — للبيانات الحساسة.
/// - **مسح الحافظة**: إن نسخ المستخدم بيانات حساسة (رقم ضريبي، مبلغ)，
///   تُمسح الحافظة بعد مهلة قصيرة (30 ثانية افتراضياً).
/// - **تتبع محاولات PIN الفاشلة**: بعد عدد محاولات محدد (5 افتراضياً),
///   يُقترح تأخير تصاعدي (1د → 5د → 15د) لمنع التخمين.
///
/// نقي بلا Flutter — قابل للاختبار بمعزل عن الواجهة.
library;

/// مهلة القفل التلقائي.
enum AutoLockTimeout {
  /// قفل فوري عند مغادرة التطبيق.
  immediate,

  /// دقيقة واحدة.
  oneMinute,

  /// 5 دقائق (الافتراضي).
  fiveMinutes,

  /// 15 دقيقة.
  fifteenMinutes,

  /// 30 دقيقة.
  thirtyMinutes,

  /// لا قفل تلقائي (يدوي فقط).
  never,
}

extension AutoLockTimeoutX on AutoLockTimeout {
  /// المدة الفعلية (null = لا قفل تلقائي).
  Duration? get duration => switch (this) {
    AutoLockTimeout.immediate => Duration.zero,
    AutoLockTimeout.oneMinute => const Duration(minutes: 1),
    AutoLockTimeout.fiveMinutes => const Duration(minutes: 5),
    AutoLockTimeout.fifteenMinutes => const Duration(minutes: 15),
    AutoLockTimeout.thirtyMinutes => const Duration(minutes: 30),
    AutoLockTimeout.never => null,
  };

  /// الاسم العربي للعرض.
  String get label => switch (this) {
    AutoLockTimeout.immediate => 'فوري',
    AutoLockTimeout.oneMinute => 'دقيقة',
    AutoLockTimeout.fiveMinutes => '5 دقائق',
    AutoLockTimeout.fifteenMinutes => '15 دقيقة',
    AutoLockTimeout.thirtyMinutes => '30 دقيقة',
    AutoLockTimeout.never => 'يدوي فقط',
  };

  /// وصف عربي مختصر.
  String get description => switch (this) {
    AutoLockTimeout.immediate =>
      'يقفل فور مغادرة التطبيق — للبيانات شديدة الحساسية.',
    AutoLockTimeout.oneMinute => 'يقفل بعد دقيقة من الخمول.',
    AutoLockTimeout.fiveMinutes => 'موازنة بين الأمان والراحة — الافتراضي.',
    AutoLockTimeout.fifteenMinutes => 'للاستخدام المتقطع على جهاز شخصي.',
    AutoLockTimeout.thirtyMinutes => 'للجلسات الطويلة على جهاز موثوق.',
    AutoLockTimeout.never => 'لا قفل تلقائي — يتطلب قفل يدوي.',
  };

  /// هل يُقفل فوراً عند تبديل التطبيق؟
  bool get locksInstantly => this == AutoLockTimeout.immediate;

  /// هل هناك قفل تلقائي أصلاً؟
  bool get hasAutoLock => this != AutoLockTimeout.never;
}

/// نتيجة تقييم محاولات PIN الفاشلة.
class FailedPinPolicy {
  const FailedPinPolicy({
    required this.attempts,
    required this.requiredDelay,
    required this.shouldLockout,
  });

  /// عدد المحاولات الفاشلة الحالي.
  final int attempts;

  /// التأخير المطلوب قبل المحاولة التالية (Duration.zero = لا تأخير).
  final Duration requiredDelay;

  /// هل يجب منع المحاولة التالية (تجاوز حد التأخير)؟
  final bool shouldLockout;
}

/// محرك سياسة القفل ومسح الذاكرة (نقي، قابل للاختبار).
class SecurityPolicyEngine {
  SecurityPolicyEngine._();

  /// الحد الافتراضي لمحاولات PIN قبل التأخير.
  static const int defaultMaxAttempts = 5;

  /// مدة مسح الحافظة الافتراضية.
  static const Duration defaultClipboardClearDelay = Duration(seconds: 30);

  /// تأخيرات تصاعدية حسب عدد المحاولات الفاشلة.
  /// بعد 5 محاولات: 1د، بعد 7: 5د، بعد 10: 15د، بعد 15: 60د.
  static const Map<int, Duration> escalatingDelays = {
    5: Duration(minutes: 1),
    7: Duration(minutes: 5),
    10: Duration(minutes: 15),
    15: Duration(minutes: 60),
  };

  /// يقيّم محاولات PIN الفاشلة ويحدد التأخير المطلوب.
  ///
  /// [attempts] عدد المحاولات الفاشلة. [maxAttempts] الحد قبل التأخير
  /// (افتراضي 5). يعيد [FailedPinPolicy] بالتأخير المناسب.
  static FailedPinPolicy evaluateFailedAttempts(
    int attempts, {
    int maxAttempts = defaultMaxAttempts,
  }) {
    if (attempts < maxAttempts) {
      return FailedPinPolicy(
        attempts: attempts,
        requiredDelay: Duration.zero,
        shouldLockout: false,
      );
    }
    // ابحث عن أعلى تأخير منطبق.
    // عند تجاوز الحد، ابدأ بأدنى تأخير (1 دقيقة) ثم ابحث عن الأعلى.
    Duration delay = const Duration(minutes: 1);
    for (final entry in escalatingDelays.entries) {
      if (attempts >= entry.key && entry.value > delay) {
        delay = entry.value;
      }
    }
    return FailedPinPolicy(
      attempts: attempts,
      requiredDelay: delay,
      shouldLockout: delay > Duration.zero,
    );
  }

  /// هل يجب مسح الحافظة بعد المهلة المحددة؟
  static bool shouldClearClipboard({
    required DateTime copiedAt,
    required DateTime now,
    Duration delay = defaultClipboardClearDelay,
  }) {
    return now.difference(copiedAt) >= delay;
  }

  /// هل يجب القفل بناءً على مهلة وسياق؟
  ///
  /// [timeout] المهلة المختارة. [lastActive] آخر نشاط. [now] الوقت الحالي.
  /// [appSwitched] هل غادر المستخدم التطبيق؟ (للقفل الفوري).
  static bool shouldLock({
    required AutoLockTimeout timeout,
    required DateTime lastActive,
    required DateTime now,
    bool appSwitched = false,
  }) {
    // القفل الفوري عند تبديل التطبيق إن كانت السياسة فورية.
    if (appSwitched && timeout.locksInstantly) return true;
    // لا قفل تلقائي.
    if (!timeout.hasAutoLock) return false;
    final duration = timeout.duration;
    if (duration == null) return false;
    return now.difference(lastActive) >= duration;
  }

  /// يحسب الوقت المتبقي قبل القفل التلقائي.
  ///
  /// يعود Duration.zero إن يجب القفل الآن، null إن لا قفل تلقائي.
  static Duration? timeUntilLock({
    required AutoLockTimeout timeout,
    required DateTime lastActive,
    required DateTime now,
  }) {
    if (!timeout.hasAutoLock) return null;
    final duration = timeout.duration;
    if (duration == null) return null;
    final elapsed = now.difference(lastActive);
    final remaining = duration - elapsed;
    return remaining.isNegative ? Duration.zero : remaining;
  }

  /// يحسب نسبة الأمان لسياسة معينة (0..1).
  ///
  /// فوري = 1.0 (أعلى أمان)، never = 0.0 (لا أمان).
  static double securityScore(AutoLockTimeout timeout) {
    return switch (timeout) {
      AutoLockTimeout.immediate => 1.0,
      AutoLockTimeout.oneMinute => 0.9,
      AutoLockTimeout.fiveMinutes => 0.7,
      AutoLockTimeout.fifteenMinutes => 0.5,
      AutoLockTimeout.thirtyMinutes => 0.3,
      AutoLockTimeout.never => 0.0,
    };
  }

  /// توصية ذكية بناءً على نمط الاستخدام.
  ///
  /// إن كان التطبيق يحوي فواتير (بيانات مالية) يوصي بـ 5 دقائق على الأقل.
  /// إن كان الجهاز مشتركاً يوصي بفوري.
  static AutoLockTimeout recommend({
    required bool hasFinancialData,
    required bool sharedDevice,
  }) {
    if (sharedDevice) return AutoLockTimeout.immediate;
    if (hasFinancialData) return AutoLockTimeout.fiveMinutes;
    return AutoLockTimeout.fifteenMinutes;
  }
}

/// عازل محاولات PIN (المرحلة 1 — توصيل R5).
///
/// يلف [SecurityPolicyEngine.evaluateFailedAttempts] بحالة قابلة للاختبار:
/// عدّاد محاولات فاشلة + نافذة قفل زمنية تصاعدية تمنع أي محاولة تحقق
/// جديدة قبل انتهائها — فعلاً لا تلمس PBKDF2 إطلاقاً خلال القفل،
/// فلا يمكن استخدام التحقق نفسه كقناة تخمين.
///
/// نقي بلا Flutter — الساعة قابلة للحقن للاختبارات.
class PinThrottle {
  PinThrottle({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;

  int _attempts = 0;
  DateTime? _lockoutUntil;

  /// عدد المحاولات الفاشلة الحالي (منذ آخر نجاح).
  int get attempts => _attempts;

  /// هل نافذة القفل التصاعدي نشطة الآن؟
  bool get isLockoutActive => remainingLockout > Duration.zero;

  /// الوقت المتبقي في نافذة القفل (صفر = لا قفل).
  Duration get remainingLockout {
    final until = _lockoutUntil;
    if (until == null) return Duration.zero;
    final remaining = until.difference(_now());
    return remaining.isNegative ? Duration.zero : remaining;
  }

  /// سياسة المحاولة التالية وفق المحرك النقي (للعرض والقرارات).
  FailedPinPolicy get policy =>
      SecurityPolicyEngine.evaluateFailedAttempts(_attempts);

  /// هل يُسمح بمحاولة تحقق الآن؟
  bool get canAttemptNow => !isLockoutActive;

  /// تسجيل محاولة فاشلة: يزيد العدّاد ويفتح نافذة القفل التصاعدي
  /// عند تجاوز الحد ([SecurityPolicyEngine.defaultMaxAttempts]).
  void recordFailure() {
    _attempts++;
    final policy = SecurityPolicyEngine.evaluateFailedAttempts(_attempts);
    if (policy.shouldLockout) {
      _lockoutUntil = _now().add(policy.requiredDelay);
    }
  }

  /// تسجيل نجاح: تصفير كامل للعدّاد ونافذة القفل.
  void recordSuccess() {
    _attempts = 0;
    _lockoutUntil = null;
  }
}
