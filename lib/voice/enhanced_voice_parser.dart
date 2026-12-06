/// محرك تحليل الأوامر الصوتية المحسّن (البند 14 — ذكاء أعمق).
///
/// يكمّل [ArabicInvoiceParser] بتحليل أعمق للأوامر الصوتية:
/// - **كشف السياق التجاري**: يحدد نوع العملية (بيع/شراء/تحصيل/تقرير).
/// - **استخراج الكميات المكتوبة بالحروف**: «خمسة كراتين» → 5.
/// - **كشف العملات بالاسم**: «ريال/درهم/دولار» → رمز العملة.
/// - **كشف التواريخ النسبية**: «أمس/اليوم/الشهر الماضي» → تاريخ ISO.
/// - **كشف الأوامر المركبة**: «انشئ فاتوره لمحمد وخلصها» → إنشاء + خَلص.
///
/// نقي بلا Flutter — قابل للاختبار بمعزل.
library;

/// نوع العملية المكتشفة.
enum BusinessAction { sell, buy, collect, report, clearance, unknown }

extension BusinessActionX on BusinessAction {
  String get label => switch (this) {
    BusinessAction.sell => 'بيع',
    BusinessAction.buy => 'شراء',
    BusinessAction.collect => 'تحصيل',
    BusinessAction.report => 'تقرير',
    BusinessAction.clearance => 'خلص',
    BusinessAction.unknown => 'غير محدد',
  };
}

/// كشف العملة من النص.
enum DetectedCurrency {
  sar('ر.س'),
  usd('\$'),
  aed('درهم'),
  eur('يورو'),
  gbp('جنيه'),
  egp('جنيه مصري'),
  qar('ريال قطري'),
  kwd('دينار كويتي');

  final String symbol;
  const DetectedCurrency(this.symbol);
}

/// نتيجة تحليل أمر صوتي محسّن.
class EnhancedVoiceCommand {
  const EnhancedVoiceCommand({
    required this.action,
    required this.confidence,
    required this.extractedNumbers,
    required this.detectedCurrency,
    required this.relativeDate,
    required this.isCompound,
    required this.subActions,
    required this.clientName,
    required this.rawText,
  });

  final BusinessAction action;
  final double confidence;
  final List<double> extractedNumbers;
  final DetectedCurrency? detectedCurrency;
  final DateTime? relativeDate;
  final bool isCompound;
  final List<BusinessAction> subActions;
  final String clientName;
  final String rawText;
}

/// محرك تحليل الأوامر الصوتية المحسّن (نقي، قابل للاختبار).
class EnhancedVoiceParser {
  EnhancedVoiceParser._();

  /// الأرقام المكتوبة بالحروف العربية.
  static const Map<String, int> wordNumbers = {
    'صفر': 0,
    'واحد': 1,
    'واحدة': 1,
    'اثنان': 2,
    'اثنين': 2,
    'اثنتان': 2,
    'اثنتين': 2,
    'ثلاثة': 3,
    'ثلاث': 3,
    'أربعة': 4,
    'اربعة': 4,
    'أربع': 4,
    'اربع': 4,
    'خمسة': 5,
    'خمس': 5,
    'ستة': 6,
    'ست': 6,
    'سبعة': 7,
    'سبع': 7,
    'ثمانية': 8,
    'ثمان': 8,
    'تسعة': 9,
    'تسع': 9,
    'عشرة': 10,
    'عشر': 10,
    'عشرون': 20,
    'عشرين': 20,
    'ثلاثون': 30,
    'ثلاثين': 30,
    'أربعون': 40,
    'أربعين': 40,
    'خمسون': 50,
    'خمسين': 50,
    'مئة': 100,
    'مية': 100,
    'مائتان': 200,
    'مئتين': 200,
    'ألف': 1000,
    'الف': 1000,
  };

  /// كشف نوع العملية.
  static BusinessAction detectAction(String text) {
    final s = _normalize(text);
    if (_containsAny(s, ['خلص', 'خلصها', 'خلص الفاتوره'])) {
      return BusinessAction.clearance;
    }
    if (_containsAny(s, ['بلغ', 'ابلغ', 'أبلغ', 'ابلاغ', 'إبلاغ'])) {
      return BusinessAction.clearance;
    }
    if (_containsAny(s, ['حصّل', 'حصلي', 'استلم', 'دفعه', 'دفع'])) {
      return BusinessAction.collect;
    }
    if (_containsAny(s, ['تقرير', 'اعرض', 'كم', 'كميه', 'احصالية'])) {
      return BusinessAction.report;
    }
    if (_containsAny(s, ['اشتري', 'اشترى', 'مشتريات', 'شراء'])) {
      return BusinessAction.buy;
    }
    if (_containsAny(s, [
      'فاتوره',
      'بِع',
      'بع',
      'بيع',
      'انشئ',
      'انشئ',
      'اصنع',
    ])) {
      return BusinessAction.sell;
    }
    return BusinessAction.unknown;
  }

  /// استخراج الأرقام المكتوبة بالحروف.
  static List<double> extractWordNumbers(String text) {
    final s = _normalize(text);
    final numbers = <double>[];
    final words = s.split(' ');
    // بناء خريطة مُطبَّعة مرة واحدة.
    final normalizedMap = <String, int>{};
    for (final entry in wordNumbers.entries) {
      normalizedMap[_normalizeKey(entry.key)] = entry.value;
    }
    for (final w in words) {
      // إزالة حروف الجر والعطف من بداية الكلمة (و، ب، ل، ف، ك).
      var cleanWord = w;
      while (cleanWord.length > 1 && RegExp(r'^[وبلفك]').hasMatch(cleanWord)) {
        cleanWord = cleanWord.substring(1);
      }
      final n = normalizedMap[cleanWord] ?? wordNumbers[cleanWord];
      if (n != null) {
        numbers.add(n.toDouble());
      }
    }
    return numbers;
  }

  /// تطبيع مفتاح الخريطة (ة→ه، أ→ا).
  static String _normalizeKey(String s) {
    return s
        .replaceAll('ة', 'ه')
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا');
  }

  /// كشف العملة من النص.
  static DetectedCurrency? detectCurrency(String text) {
    final s = _normalize(text);
    if (_containsAny(s, ['ريال سعودي', 'ر.س', 'ريال']))
      return DetectedCurrency.sar;
    if (_containsAny(s, ['دولار', '\$'])) return DetectedCurrency.usd;
    if (_containsAny(s, ['درهم'])) return DetectedCurrency.aed;
    if (_containsAny(s, ['يورو'])) return DetectedCurrency.eur;
    if (_containsAny(s, ['جنيه مصري'])) return DetectedCurrency.egp;
    if (_containsAny(s, ['جنيه'])) return DetectedCurrency.gbp;
    if (_containsAny(s, ['ريال قطري'])) return DetectedCurrency.qar;
    if (_containsAny(s, ['دينار كويتي'])) return DetectedCurrency.kwd;
    return null;
  }

  /// كشف التواريخ النسبية.
  static DateTime? detectRelativeDate(String text, {DateTime? now}) {
    final s = _normalize(text);
    final at = now ?? DateTime.now();
    if (s.contains('اليوم') || s.contains('الان') || s.contains('آلاَن')) {
      return at;
    }
    if (s.contains('امس') || s.contains('البارحه')) {
      return at.subtract(const Duration(days: 1));
    }
    if (s.contains('اول امس') || s.contains('اول امس')) {
      return at.subtract(const Duration(days: 2));
    }
    if (s.contains('الاسبوع الماضي') || s.contains('الاسبوع الفائت')) {
      return at.subtract(const Duration(days: 7));
    }
    if (s.contains('الشهر الماضي') || s.contains('الشهر الفائت')) {
      return DateTime(at.year, at.month - 1, at.day);
    }
    return null;
  }

  /// كشف الأوامر المركبة (تحتوي على إجراءات متعددة).
  static bool isCompoundCommand(String text) {
    final s = _normalize(text);
    var actionCount = 0;
    if (_containsAny(s, ['فاتوره', 'بع', 'انشئ', 'انشئ'])) actionCount++;
    if (_containsAny(s, ['خلص', 'بلغ', 'ابلغ'])) actionCount++;
    if (_containsAny(s, ['حصّل', 'دفعه', 'دفع'])) actionCount++;
    if (_containsAny(s, ['تقرير', 'اعرض'])) actionCount++;
    return actionCount >= 2;
  }

  /// استخراج الإجراءات الفرعية من أمر مركب.
  static List<BusinessAction> extractSubActions(String text) {
    final s = _normalize(text);
    final actions = <BusinessAction>[];
    if (_containsAny(s, ['فاتوره', 'بع', 'انشئ', 'انشئ'])) {
      actions.add(BusinessAction.sell);
    }
    if (_containsAny(s, ['خلص', 'بلغ', 'ابلغ'])) {
      actions.add(BusinessAction.clearance);
    }
    if (_containsAny(s, ['حصّل', 'دفعه', 'دفع'])) {
      actions.add(BusinessAction.collect);
    }
    if (_containsAny(s, ['تقرير', 'اعرض'])) {
      actions.add(BusinessAction.report);
    }
    return actions;
  }

  /// استخراج اسم العميل من الأمر.
  static String extractClientName(String text) {
    final s = text.trim();
    // «فاتوره لـ[محمد]» أو «فاتوره لـ [محمد]»
    final match = RegExp(r'لـ?\s*([^\s,،]+)').firstMatch(s);
    if (match != null) {
      return match.group(1)!.trim();
    }
    return '';
  }

  /// تحليل شامل للأمر الصوتي.
  static EnhancedVoiceCommand parse(String text, {DateTime? now}) {
    final action = detectAction(text);
    final numbers = extractWordNumbers(text);
    final currency = detectCurrency(text);
    final date = detectRelativeDate(text, now: now);
    final compound = isCompoundCommand(text);
    final subActions = compound
        ? extractSubActions(text)
        : const <BusinessAction>[];
    final client = extractClientName(text);

    final confidence = _calculateConfidence(
      action: action,
      hasNumbers: numbers.isNotEmpty,
      hasClient: client.isNotEmpty,
      isCompound: compound,
    );

    return EnhancedVoiceCommand(
      action: action,
      confidence: confidence,
      extractedNumbers: numbers,
      detectedCurrency: currency,
      relativeDate: date,
      isCompound: compound,
      subActions: subActions,
      clientName: client,
      rawText: text,
    );
  }

  /// حساب ثقة التحليل.
  static double _calculateConfidence({
    required BusinessAction action,
    required bool hasNumbers,
    required bool hasClient,
    required bool isCompound,
  }) {
    var conf = 0.0;
    if (action != BusinessAction.unknown) conf += 0.4;
    if (hasNumbers) conf += 0.2;
    if (hasClient) conf += 0.2;
    if (isCompound) conf += 0.1;
    return conf.clamp(0.0, 1.0);
  }

  // ---------- أدوات مساعدة ----------

  static String _normalize(String s) {
    return s
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toLowerCase();
  }

  static bool _containsAny(String s, List<String> patterns) {
    for (final p in patterns) {
      if (s.contains(p)) return true;
    }
    return false;
  }
}
