/// محرك المطابقة الذكية للدفعات الواردة (نقي دون Flutter) — دفعة v0.3.8.
///
/// المستخدم يستلم دفعة (تحويل بنكي غالباً) ولا يعرف فوراً أي مستند
/// مفتوح تقابلها. هذا المحرك يرتّب المستندات المفتوحة (المتبقي > 0)
/// حسب قوة المطابقة مع الدفعة الواردة: تطابق المبلغ مع المتبقي،
/// ذكر رقم المستند أو الفاتورة الأصلية في الملاحظة، ذكر اسم العميل،
/// وأقدم مستند غير مسدد بعملة الدفعة.
///
/// دفعة v0.3.9 تمتد لجهة المشتريات: نفس المحرك ونفس الدرجات حرفياً،
/// والفرق الوحيد صياغة الطرف («المورد» بدل «العميل») — لا مسار
/// ثانٍ للدرجات ولا معادلة موازية.
///
/// القواعد الثابتة كما في كل الدفعات:
/// - الاقتراح عرض فقط — التسجيل الفعلي للدفعة يتم من محرر المستند
///   نفسه عبر مسار الدفعات الأم، لا مسار حفظ ثانٍ ولا حفظ صامت.
/// - لا جمع عبر العملات: مستند بعملة أخرى لا يُرشّح أبداً.
/// - كل فشل أو غياب تطابق يتحول تحذيراً عربياً واضحاً بلا استثناءات
///   للمستخدم.
library;

import 'text_utils.dart';

/// اتجاه المطابقة: مبيعات (دفعة وردت من عميل) أو مشتريات (دفعة
/// دُفعت لمورد). يغيّر الصياغة العربية فقط — الدرجات واحدة.
enum MatchSide {
  /// دفعة وردت من عميل — المرشحون فواتير وإشعارات مدين.
  sales,

  /// دفعة دُفعت لمورد — المرشحون مستندات المشتريات المفتوحة.
  purchases,
}

/// امتدادات الصياغة العربية لكل اتجاه.
extension MatchSideWording on MatchSide {
  /// اسم الطرف على المستند («العميل» للمبيعات، «المورد» للمشتريات).
  String get partyLabel => this == MatchSide.purchases ? 'المورد' : 'العميل';

  /// وصف قصير للجهة يظهر في عنوان الورقة والقسم.
  String get sectionLabel =>
      this == MatchSide.purchases ? 'المشتريات والموردين' : 'المبيعات والعملاء';
}

/// مستند مفتوح مرشّح للمطابقة — لقطة خفيفة يبنيها المستدعي من
/// المستندات الأم (المتبقي يُحسب مسبقاً بطرح المدفوع من الإجمالي).
class OpenDocCandidate {
  const OpenDocCandidate({
    required this.id,
    required this.docNumber,
    required this.docTypeLabel,
    required this.clientName,
    required this.currency,
    required this.remaining,
    required this.dateIso,
    this.refNumber = '',
  });

  /// معرف المستند في قاعدة البيانات (يُستخدم لفتح المحرر لاحقاً).
  final int? id;

  /// رقم المستند (FTR-0001 وغيره).
  final String docNumber;

  /// اسم نوع المستند بالعربية («فاتورة»، «إشعار دائن»…).
  final String docTypeLabel;

  /// اسم العميل / المورد.
  final String clientName;

  /// العملة كما هي على المستند.
  final String currency;

  /// المبلغ المتبقي (غير المسدد) على المستند.
  final double remaining;

  /// تاريخ المستند بصيغة ISO (تُقارن نصياً بعد التحقق).
  final String dateIso;

  /// رقم الفاتورة الأصلية للإشعارات الدائنة/المدينة.
  final String refNumber;
}

/// الدفعة الواردة التي نبحث لها عن مستند مطابق.
class IncomingPaymentProbe {
  const IncomingPaymentProbe({
    required this.amount,
    required this.currency,
    required this.dateIso,
    this.note = '',
  });

  /// مبلغ الدفعة الواردة.
  final double amount;

  /// عملة الدفعة (فارغة = غير محددة تُفحص كل العملات بتحذير).
  final String currency;

  /// تاريخ استلام الدفعة بصيغة ISO.
  final String dateIso;

  /// ملاحظة حرة (تحويل بنكي، اسم عميل، رقم فاتورة…).
  final String note;
}

/// اقتراح مطابقة واحد: مستند مرشّح + ثقة + أسباب عربية.
class PaymentMatchSuggestion {
  const PaymentMatchSuggestion({
    required this.doc,
    required this.confidence,
    required this.reasons,
  });

  final OpenDocCandidate doc;

  /// الثقة من 0 إلى 1.
  final double confidence;

  /// أسباب الترشيح بالعربية، مرتبة.
  final List<String> reasons;
}

/// نتيجة المطابقة الكاملة: الاقتراحات المرتبة + التحذيرات + عدد
/// المستندات المفحوصة فعلاً.
class PaymentMatchingReport {
  const PaymentMatchingReport({
    required this.suggestions,
    required this.scannedCount,
    required this.warnings,
  });

  /// الاقتراحات مرتبة من الأقوى، بحد 5.
  final List<PaymentMatchSuggestion> suggestions;

  /// عدد المستندات التي دُخلت في الفحص فعلاً (بعد فلاتر العملة
  /// والتاريخ).
  final int scannedCount;

  /// تحذيرات عربية تشرح ما استُبعد أو ما نقص.
  final List<String> warnings;
}

/// محرك المطابقة — دوال ثابتة نقية بلا حالة.
class PaymentMatchingEngine {
  /// عتبة الثقة الدنيا لظهور اقتراح (0.30 من 1.0).
  static const double kSuggestionThreshold = 0.30;

  /// الحد الأعلى لعدد الاقتراحات المعروضة.
  static const int kMaxSuggestions = 5;

  /// تسامح «المبلغ يطابق المتبقي بالضبط»: سنت واحد + 0.05% من المبلغ
  /// (نفس اصطلاح التسامح النسبي الضيق في بقية المحركات).
  static double exactEpsilon(double amount) => 0.01 + amount * 0.0005;

  /// تشغيل المطابقة على قائمة مرشحين. لا استثناءات — كل خلل يتحول
  /// تحذيراً عربياً والنتيجة تُعاد كما هي. [side] يحدد صياغة الطرف
  /// في الأسباب العربية (عميل/مورد) دون أي أثر على الدرجات.
  static PaymentMatchingReport match(
    IncomingPaymentProbe probe,
    List<OpenDocCandidate> candidates, {
    MatchSide side = MatchSide.sales,
  }) {
    final party = side.partyLabel;
    final warnings = <String>[];

    // 1) صحة مبلغ الدفعة أولاً.
    if (!probe.amount.isFinite || probe.amount <= 0) {
      return PaymentMatchingReport(
        suggestions: const [],
        scannedCount: 0,
        warnings: ['مبلغ الدفعة غير صالح — أدخل مبلغاً موجباً صحيحاً.'],
      );
    }

    // 2) فلتر العملة: لا جمع عبر العملات أبداً. عملة الدفعة الفارغة
    //    تُفحص كل العملات بتحذير صريح.
    final probeCurrency = probe.currency.trim();
    final probeCurNorm = probeCurrency.isEmpty
        ? ''
        : normalizeArabic(probeCurrency);
    var pool = <OpenDocCandidate>[];
    var otherCurrencyOpen = 0;
    for (final c in candidates) {
      if (c.remaining <= exactEpsilon(c.remaining)) continue; // ليس مفتوحاً
      final cCurNorm = normalizeArabic(c.currency);
      if (probeCurNorm.isEmpty) {
        pool.add(c);
        continue;
      }
      if (cCurNorm == probeCurNorm) {
        pool.add(c);
      } else {
        otherCurrencyOpen++;
      }
    }
    if (probeCurNorm.isEmpty && candidates.isNotEmpty) {
      warnings.add(
        'لم تُحدَّد عملة الدفعة — فُحصت المستندات المفتوحة بكل العملات.',
      );
    }
    if (pool.isEmpty) {
      if (otherCurrencyOpen > 0) {
        warnings.add(
          'لا توجد مستندات غير مسددة بعملة الدفعة ($probeCurrency) — '
          'المستندات المفتوحة بغيرها: $otherCurrencyOpen. '
          'لا تُجمع العملات تلقائياً.',
        );
      } else {
        warnings.add('لا توجد مستندات غير مسددة أصلاً — كل ما هو مفتوح مسدد.');
      }
      return PaymentMatchingReport(
        suggestions: const [],
        scannedCount: 0,
        warnings: warnings,
      );
    }

    // 3) فلتر التاريخ: مستند بتاريخ لاحق لتاريخ الدفعة لا يمكن أن
    //    تكون الدفعة عليه — يُستبعد ويُذكر عدده.
    final probeDate = normalizeArabic(probe.dateIso);
    final datesValid = _validIso(probe.dateIso);
    var futureDocs = 0;
    final kept = <OpenDocCandidate>[];
    for (final c in pool) {
      if (datesValid &&
          _validIso(c.dateIso) &&
          normalizeArabic(c.dateIso).compareTo(probeDate) > 0) {
        futureDocs++;
        continue;
      }
      kept.add(c);
    }
    pool = kept;
    if (pool.isEmpty) {
      warnings.add(
        futureDocs > 0
            ? 'كل المستندات المفتوحة بعملة الدفعة بتاريخ لاحق لتاريخ '
                  'الدفعة (عددها: $futureDocs) — لا تُرشّح تلقائياً.'
            : 'لا توجد مستندات مرشحة بعملة الدفعة.',
      );
      return PaymentMatchingReport(
        suggestions: const [],
        scannedCount: 0,
        warnings: warnings,
      );
    }
    if (futureDocs > 0) {
      warnings.add(
        'استُبعد $futureDocs مستند بتاريخ لاحق لتاريخ الدفعة — '
        'لا تُرشّح مستندات ما بعد تاريخ الاستلام.',
      );
    }

    // 4) تجهيز نص الملاحظة المطبَّع مرة واحدة.
    final noteNorm = normalizeArabic(probe.note);
    final oldestDate = pool
        .map((c) => normalizeArabic(c.dateIso))
        .reduce((a, b) => a.compareTo(b) <= 0 ? a : b);

    // 5) الترشيح: درجة لكل مستند ثم الفرز والاقتطاع.
    final suggestions = <PaymentMatchSuggestion>[];
    for (final c in pool) {
      final reasons = <String>[];
      var score = 0.0;

      // تطابق المبلغ مع المتبقي.
      final eps = exactEpsilon(probe.amount);
      final diff = (probe.amount - c.remaining).abs();
      if (diff <= eps) {
        score += 0.55;
        reasons.add(
          'المبلغ يطابق المتبقي بالضبط '
          '(${fmtMoneyEngine(c.remaining)}${_curSuffix(c.currency)}).',
        );
      } else if (probe.amount < c.remaining) {
        score += 0.15;
        reasons.add(
          'المبلغ أقل من المتبقي '
          '(${fmtMoneyEngine(c.remaining)}${_curSuffix(c.currency)}) — '
          'دفعة جزئية محتملة.',
        );
      } else {
        score += 0.05;
        reasons.add(
          'المبلغ يتجاوز المتبقي '
          '(${fmtMoneyEngine(c.remaining)}${_curSuffix(c.currency)}) — '
          'راجع الحالة قبل التسجيل.',
        );
      }

      // ذكر رقم المستند في الملاحظة.
      final numNorm = normalizeArabic(c.docNumber);
      if (numNorm.length >= 3 && _mentionsWord(noteNorm, numNorm)) {
        score += 0.25;
        reasons.add('الملاحظة تذكر رقم المستند (${c.docNumber}).');
      }

      // ذكر رقم الفاتورة الأصلية (للإشعارات الدائنة/المدينة).
      final refNorm = normalizeArabic(c.refNumber);
      if (refNorm.length >= 3 && _mentionsWord(noteNorm, refNorm)) {
        score += 0.20;
        reasons.add('الملاحظة تذكر الفاتورة الأصلية (${c.refNumber}).');
      }

      // ذكر اسم الطرف (عميل/مورد) في الملاحظة:
      // - اسم ≥ 3 أحرف مطبَّعة: احتواء مباشر كما كان — بلا انحدار.
      // - اسم بحرفين مطبّعَين: كلمة مستقلة كاملة فقط بدرجة منخفضة
      //   (0.10) — الاحتواء في الاسم القصير يصطاد كلمات شائعة
      //   مثل «في/من/عن» فيجب حدّه بحدود الكلمة وتخفيف الدرجات.
      // - اسم بحرف واحد: لا مطابقة أبداً.
      final nameNorm = normalizeArabic(c.clientName);
      if (nameNorm.length >= 3 && noteNorm.contains(nameNorm)) {
        score += 0.20;
        reasons.add('الملاحظة تذكر اسم $party (${c.clientName}).');
      } else if (nameNorm.length == 2 &&
          _isStandaloneWord(noteNorm, nameNorm)) {
        score += 0.10;
        reasons.add(
          'الملاحظة تذكر اسم $party (${c.clientName}) ككلمة مستقلة '
          '— اسم قصير فدرجة مطابقته منخفضة.',
        );
      }

      // الأقدم أولاً عند تساوي الباقي.
      if (normalizeArabic(c.dateIso) == oldestDate) {
        score += 0.05;
        reasons.add('أقدم مستند غير مسدد بعملة الدفعة.');
      }

      final conf = score.clamp(0.0, 1.0).toDouble();
      if (conf >= kSuggestionThreshold) {
        suggestions.add(
          PaymentMatchSuggestion(doc: c, confidence: conf, reasons: reasons),
        );
      }
    }

    // 6) الفرز: الثقة أولاً، ثم الأقدم، ثم رقم المستند.
    suggestions.sort((a, b) {
      final byConf = b.confidence.compareTo(a.confidence);
      if (byConf != 0) return byConf;
      final byDate = normalizeArabic(
        a.doc.dateIso,
      ).compareTo(normalizeArabic(b.doc.dateIso));
      if (byDate != 0) return byDate;
      return a.doc.docNumber.compareTo(b.doc.docNumber);
    });
    final limited = suggestions.length > kMaxSuggestions
        ? suggestions.sublist(0, kMaxSuggestions)
        : suggestions;

    if (limited.isEmpty) {
      warnings.add(
        'لا يوجد تطابق قوي بين الدفعة والمستندات المفتوحة '
        '(عددها: ${pool.length}) — راجعها يدوياً أو تأكد من العملة '
        'والمبلغ والملاحظة.',
      );
    }

    return PaymentMatchingReport(
      suggestions: limited,
      scannedCount: pool.length,
      warnings: warnings,
    );
  }

  /// هل يذكر النص المطبَّع المقطع المطلوب ككلمة شبه مستقلة؟
  /// أرقام المستندات (FTR-0001) تُقارن احتواءً مباشراً لأنها مميزة
  /// بطبيعتها، والأسماء بطول ≥ 3 تُقارن احتواءً في المستدعي —
  /// الأسماء بحرفين تُقارن كلمة مستقلة عبر `_isStandaloneWord`.
  static bool _mentionsWord(String haystack, String needle) {
    if (haystack.isEmpty || needle.isEmpty) return false;
    return haystack.contains(needle);
  }

  /// هل يظهر المقطع كلمة مستقلة كاملة في النص (محاطاً بفواصل
  /// ومسافات لا بحروف أخرى)؟ للمطابقة المحافظة للأسماء القصيرة
  /// (حرفان مطبَّعان) — كلمة داخل كلمة أطول لا تُطابق أبداً.
  static bool _isStandaloneWord(String note, String word) {
    if (note.isEmpty || word.isEmpty) return false;
    final tokens = note.split(RegExp(r'[^0-9a-z\u0621-\u0673]+'));
    return tokens.contains(word);
  }

  /// صحة صيغة ISO للتاريخ (سنة-شهر-يوم على الأقل) قبل المقارنة النصية.
  static bool _validIso(String iso) {
    final s = iso.trim();
    if (s.length < 10) return false;
    return DateTime.tryParse(s) != null;
  }

  static String _curSuffix(String currency) =>
      currency.trim().isEmpty ? '' : ' ${currency.trim()}';
}
