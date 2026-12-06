/// المحلل العربي للأوامر التجارية: Arabic Invoice Parser (نقي قابل للاختبار).
///
/// يحوّل جملة مثل:
/// «أنشئ فاتورة لمحمد، 10 كراتين سكر، سعر الكرتون 120 ريال،
///  و5 باكت من الصنف الثاني، بدون ضريبة»
/// إلى نية منظمة: عميل + أسطر (صنف، كمية، وحدة، سعر) + ضريبة + إجمالي.
///
/// يدعم: الأرقام العربية/الهندية/الإنجليزية، الأرقام المكتوبة بالحروف
/// (عشرة، مئة، ألف...)، أسماء الوحدات ومع مرادفاتها، فواصل أصناف
/// متعددة، وأوامر التعديل والإجراءات.
library;

import 'text_utils.dart';

/// نوع الوجهة التي يفهمها المحلل.
enum IntentKind {
  createInvoice, // إنشاء فاتورة/عرض سعر
  addItems, // إضافة أصناف إلى الفاتورة الحالية
  repeatLast, // كرر آخر فاتورة
  repeatLastForClient, // كرر آخر فاتورة لهذا العميل
  addDiscount, // أضف خصم
  noVat, // بدون ضريبة
  setVat, // ضريبة 15٪
  recordPayment, // سجل دفعة
  showRemaining, // اعرض المتبقي
  showClientInvoices, // اعرض فواتير العميل
  makeStatement, // كشف حساب
  showSales, // اعرض المبيعات
  unknown,
}

/// سطر صنف محلول من الجملة.
class ParsedLine {
  const ParsedLine({
    required this.raw,
    required this.quantity,
    required this.unit,
    required this.itemName,
    this.price,
    this.priceUnit,
    this.confidence = 0.8,
  });

  final String raw;
  final double quantity;
  final String unit;
  final String itemName;
  final double? price;

  /// وحدة السعر إن ذُكرت (سعر الكرتون 120 → priceUnit = كرتون).
  final String? priceUnit;

  /// ثقة التحليل 0..1.
  final double confidence;

  bool get isLowConfidence => confidence < 0.5;
}

/// النية المحلولة بالكامل.
class ParsedIntent {
  const ParsedIntent({
    required this.kind,
    this.clientName = '',
    this.lines = const [],
    this.discount,
    this.vatRate,
    this.paymentAmount,
    this.paymentClient = '',
    this.raw = '',
    this.confidence = 1,
    this.issues = const [],
  });

  final IntentKind kind;
  final String clientName;
  final List<ParsedLine> lines;

  /// الخصم المطلوب (مبلغ).
  final double? discount;

  /// نسبة الضريبة المطلوبة (null = لا تغيير، 0 = بدون ضريبة).
  final double? vatRate;

  final double? paymentAmount;
  final String paymentClient;
  final String raw;
  final double confidence;
  final List<String> issues;

  bool get hasUncertain =>
      issues.isNotEmpty || lines.any((l) => l.isLowConfidence);
}

/// المحلل.
class ArabicInvoiceParser {
  ArabicInvoiceParser._();

  // ---------- الأرقام المكتوبة بالحروف ----------
  //
  // تغطي صيغتي الرفع والنصب/الجر معاً (عشرون/عشرين، مئتان/مئتين...)،
  // والمئات المركبة ككلمة واحدة (ثلاثمئة، خمسمئة...). يُجرّد الباحث
  // واو العطف المسبقة (وخمسين → خمسين) قبل المطابقة.
  static const Map<String, int> _numberWords = {
    'صفر': 0, 'واحد': 1, 'واحدة': 1, 'اثنين': 2, 'اثنان': 2, 'إثنان': 2,
    'ثلاث': 3, 'ثلاثة': 3, 'أربع': 4, 'اربع': 4, 'أربعة': 4, 'اربعة': 4,
    'خمس': 5, 'خمسة': 5, 'ست': 6, 'ستة': 6, 'سبع': 7, 'سبعة': 7,
    'ثمان': 8, 'ثمانية': 8, 'تسع': 9, 'تسعة': 9, 'عشر': 10, 'عشرة': 10,
    // صيغة النصب/الجر (مضافة) — خمسين، عشرين...
    'عشرين': 20, 'ثلاثين': 30, 'أربعين': 40, 'اربعين': 40, 'خمسين': 50,
    'ستين': 60, 'سبعين': 70, 'ثمانين': 80, 'تسعين': 90,
    // صيغة الرفع (مضافة) — عشرون، خمسون...
    'عشرون': 20, 'ثلاثون': 30, 'أربعون': 40, 'اربعون': 40, 'خمسون': 50,
    'ستون': 60, 'سبعون': 70, 'ثمانون': 80, 'تسعون': 90,
    // المئات — المفرد والمعتل (مئة/مائة)، المثنى رفعاً ونصباً.
    'مئة': 100, 'مائة': 100, 'ميه': 100, 'مئتان': 200, 'مئتين': 200,
    'ميتين': 200,
    // المئات المركبة ككلمة واحدة (ثلاثمئة = 300، خمسمئة = 500...).
    'ثلاثمئة': 300, 'ثلثمئة': 300, 'ثلاثمائه': 300, 'اربعمئة': 400,
    'اربعمائه': 400, 'خمسمئة': 500, 'خمسمائه': 500, 'ستمئة': 600,
    'ستماه': 600, 'سبعمئة': 700, 'سبعماة': 700, 'سبعمائه': 700,
    'ثمانمئة': 800, 'ثمانمائه': 800, 'تسعمئة': 900, 'تسعماة': 900,
    'تسعمائه': 900,
    // الآلاف — المفرد والمثنى والجمع، رفعاً ونصباً.
    'ألف': 1000, 'الف': 1000, 'ألفان': 2000, 'الفين': 2000, 'ألفين': 2000,
    'آلاف': 1000, 'الاف': 1000, 'تسعين ألف': 90000,
    'عشرين ألف': 20000,
  };

  /// قيمة كلمة رقمية مع تجريد واو العطف المسبقة (وخمسين → خمسين).
  /// يعيد null إن لم تكن الكلمة رقمية.
  static int? _wordValue(String word) {
    final clean = normalizeArabic(word);
    final v = _numberWords[clean] ?? _numberWords[word];
    if (v != null) return v;
    // تجريب الصيغة الخام والمطبّعة بعد تجريد واو العطف المسبقة:
    // «وخمسة» → «خمسة»، «وأربعين» → «أربعين».
    if (word.length > 2 && word.startsWith('و')) {
      final rawStripped = word.substring(1);
      final v2 = _numberWords[rawStripped];
      if (v2 != null) return v2;
    }
    if (clean.length > 2 && clean.startsWith('و')) {
      final cleanStripped = clean.substring(1);
      final v3 = _numberWords[cleanStripped];
      if (v3 != null) return v3;
    }
    return null;
  }

  /// هل الكلمة رقمية (مع واو العطف)؟ — لتمييز تسلسل الأرقام في firstNumber.
  static bool _isNumberWord(String word) => _wordValue(word) != null;

  /// تطبيع اسم العميل للمقارنة (تجريد تشكيل وألف وتاء مربوطة + تقليم).
  /// عمومي ليُستخدم في تطابق «نفس فاتورة العميل» خارج المحلل.
  static String normalizeClient(String name) => normalizeArabic(name).trim();

  /// تحويل نص رقمي مختلط إلى قيمة: «١٢», '12', 'عشرة', 'خمسة عشر',
  /// 'مئة وخمسين' (150), 'خمسة وعشرون' (25), 'ثلاثة آلاف' (3000)...
  static double? parseNumber(String token) {
    final t = token.trim();
    if (t.isEmpty) return null;
    // أرقام رمزية.
    final normalized = normalizeDigits(t).replaceAll(',', '');
    final direct = double.tryParse(normalized);
    if (direct != null) return direct;
    // بالحروف: خوارزمية تجمع الوحدات وتضرب المئات/الآلاف بالوحدة السابقة.
    final words = t.split(RegExp(r'\s+'));
    var result = 0.0;
    var pending = 0.0; // وحدة 1-9 تنتظر المضاعف (مئة/ألف).
    var found = false;
    for (final w in words) {
      final v = _wordValue(w);
      if (v == null) continue;
      found = true;
      final d = v.toDouble();
      if (d >= 1000) {
        // آلاف: تُضرب بالوحدة المعلّقة (ثلاثة آلاف = 3000)، أو 1.
        result += (pending > 0 ? pending : 1) * d;
        pending = 0;
      } else if (d >= 100) {
        // مئات: تُضرب بالوحدة المعلّقة (خمس مئة = 500)، أو 1.
        result += (pending > 0 ? pending : 1) * d;
        pending = 0;
      } else if (d >= 10) {
        // العشرات والـ10: تجمع الوحدة المعلّقة وتُضاف (خمسة وعشرون = 25).
        result += pending + d;
        pending = 0;
      } else {
        // وحدة 1-9: تُعلّق كمضاعف محتمل، وتُفرّغ السابقة إن وُجدت.
        if (pending > 0) result += pending;
        pending = d;
      }
    }
    result += pending;
    return found ? result : null;
  }

  /// استخراج أول رقم في نص (رقمي أو حروف).
  static double? firstNumber(String text) {
    // رقم رمزي أولاً.
    final m = RegExp(
      r'[0-9\u0660-\u0669\u06F0-\u06F9]+(?:[.,][0-9\u0660-\u0669]+)?',
    ).firstMatch(text);
    if (m != null) return parseNumber(m.group(0)!);
    // بالحروف: أكبر تسلسل كلمات رقمية متتالية (مع واو العطف بينها).
    final words = text.split(RegExp(r'\s+'));
    var best = <String>[];
    var current = <String>[];
    for (final w in words) {
      if (_isNumberWord(w)) {
        current.add(w);
      } else {
        if (current.length > best.length) best = List.of(current);
        current = [];
      }
    }
    if (current.length > best.length) best = List.of(current);
    if (best.isEmpty) return null;
    return parseNumber(best.join(' '));
  }

  // ---------- الوحدات ----------
  static const List<String> _unitNames = [
    'كرتون',
    'كراتين',
    'باكت',
    'علبة',
    'علب',
    'كيس',
    'أكياس',
    'اكياس',
    'درزن',
    'دزينة',
    'صندوق',
    'صناديق',
    'حبة',
    'حبات',
    'قطعة',
    'قطع',
    'متر',
    'أمتار',
    'امطار',
    'كيلو',
    'كيلوجرام',
    'كجم',
    'لتر',
    'ليتر',
    'طن',
    'شنطة',
    'شوال',
    'جركن',
    'طبق',
    'مكعب',
  ];

  /// استخراج وحدة من نص سطر.
  static String extractUnit(String text) {
    for (final u in _unitNames) {
      if (text.contains(u)) {
        // توحيد المرادفات إلى الاسم الأساسي.
        switch (u) {
          case 'كراتين':
            return 'كرتون';
          case 'علبة':
          case 'علب':
            return 'باكت';
          case 'أكياس':
          case 'اكياس':
            return 'كيس';
          case 'دزينة':
            return 'درزن';
          case 'صناديق':
            return 'صندوق';
          case 'حبات':
            return 'حبة';
          case 'قطع':
            return 'قطعة';
          case 'أمتار':
          case 'امطار':
            return 'متر';
          case 'كيلوجرام':
          case 'كجم':
            return 'كيلو';
          case 'ليتر':
            return 'لتر';
          default:
            return u;
        }
      }
    }
    return '';
  }

  // ---------- المحلل الرئيسي ----------

  /// تحليل جملة كاملة.
  static ParsedIntent parse(String input) {
    final raw = input.trim();
    if (raw.isEmpty) {
      return const ParsedIntent(kind: IntentKind.unknown);
    }
    final issues = <String>[];

    // 1. كرر آخر فاتورة — لعميل محدد أولاً ثم العام.
    final repeatFor = RegExp(
      r'(?:كرر|اعيد|أعد|نفس)\s+(?:ال)?(?:آخر\s*)?فاتورة\s+(?:لـ|ل)?\s*(.+)',
    );
    final rf = repeatFor.firstMatch(raw);
    if (rf != null) {
      final name = _cleanName(rf.group(1)!);
      if (name.isNotEmpty &&
          firstNumber(name) == null &&
          !_hasAny(name, ['فاتورة', 'عرض', 'السابقة', 'السابق'])) {
        return ParsedIntent(
          kind: IntentKind.repeatLastForClient,
          clientName: name,
          raw: raw,
        );
      }
    }
    if (_hasAny(raw, [
      'كرر آخر فاتورة',
      'اعيد آخر فاتورة',
      'أعد آخر فاتورة',
      'نفس الفاتورة السابقة',
      'نفس فاتورة سابقة',
      'نفس آخر فاتورة',
      'كرر الفاتورة السابقة',
    ])) {
      return ParsedIntent(kind: IntentKind.repeatLast, raw: raw);
    }

    // 2. أوامر سريعة.
    final createsDoc = _hasAny(raw, ['أنشئ', 'انشئ', 'فاتورة', 'عرض سعر']);
    if (!createsDoc &&
        _hasAny(raw, ['بدون ضريبة', 'بلا ضريبة', 'بدون فاتورة ضريبية'])) {
      return ParsedIntent(kind: IntentKind.noVat, raw: raw);
    }
    final vatM = RegExp(
      r'ضريبة\s*([0-9\u0660-\u0669]+)\s*(?:٪|%)?',
    ).firstMatch(raw);
    if (vatM != null && !_hasAny(raw, ['بدون'])) {
      return ParsedIntent(
        kind: IntentKind.setVat,
        vatRate: parseNumber(vatM.group(1)!),
        raw: raw,
      );
    }
    if (_hasAny(raw, ['اعرض المتبقي', 'أعرض المتبقي', 'المتبقي'])) {
      return ParsedIntent(kind: IntentKind.showRemaining, raw: raw);
    }
    if (_hasAny(raw, [
      'المبيعات هذا الشهر',
      'مبيعات هذا الشهر',
      'المبيعات الشهرية',
    ])) {
      return ParsedIntent(kind: IntentKind.showSales, raw: raw);
    }

    // 3. سجل دفعة.
    if (_hasAny(raw, ['سجل دفعة', 'سجل دفعه', 'تسجيل دفعة', 'دفعة من'])) {
      final amount = firstNumber(raw);
      final client = _extractAfter(raw, ['من', 'لـ', 'ل']);
      return ParsedIntent(
        kind: IntentKind.recordPayment,
        paymentAmount: amount,
        paymentClient: client,
        raw: raw,
        confidence: amount != null ? 0.9 : 0.5,
        issues: amount == null ? ['لم أجد المبلغ في الجملة'] : const [],
      );
    }

    // 4. كشف حساب.
    if (_hasAny(raw, ['كشف حساب', 'كشف حساب العميل'])) {
      final client = _extractStatementClient(raw);
      return ParsedIntent(
        kind: IntentKind.makeStatement,
        clientName: client,
        raw: raw,
        confidence: client.isEmpty ? 0.4 : 0.9,
        issues: client.isEmpty ? ['اكتب اسم العميل بعد «كشف حساب»'] : const [],
      );
    }

    // 5. اعرض فواتير العميل.
    final clientInvoices = RegExp(
      r'فواتير\s+(?:العميل\s+)?(.+)',
    ).firstMatch(raw);
    if (clientInvoices != null && _hasAny(raw, ['اعرض', 'أعرض', 'شو'])) {
      return ParsedIntent(
        kind: IntentKind.showClientInvoices,
        clientName: _cleanName(clientInvoices.group(1)!),
        raw: raw,
      );
    }

    // 6. خصم مستقل — لا يعترض أوامر الإنشاء (يُستخرج داخلها).
    if (!createsDoc && _hasAny(raw, ['أضف خصم', 'اضف خصم', 'خصم'])) {
      final amount = firstNumber(raw);
      return ParsedIntent(
        kind: IntentKind.addDiscount,
        discount: amount,
        raw: raw,
        confidence: amount != null ? 0.9 : 0.5,
        issues: amount == null ? ['لم أجد قيمة الخصم'] : const [],
      );
    }

    // 7. إنشاء فاتورة/عرض سعر مع أسطر.
    final isQuotation = _hasAny(raw, ['عرض سعر', 'عرض أسعار']);
    if (_hasAny(raw, [
          'أنشئ',
          'انشئ',
          'افتح فاتورة',
          'فاتورة',
          'فاتورة جديدة',
          'عرض سعر',
        ]) ||
        _looksLikeItems(raw)) {
      final client = _extractClient(raw);
      final lines = parseLines(_stripCommandWords(raw));
      if (lines.isEmpty) {
        issues.add('لم أجد أصنافاً في الجملة — اكتب مثلاً: 10 كراتين سكر');
      }
      // الضريبة: بدون/بلا ضريبة داخل الجملة.
      double? vat;
      if (_hasAny(raw, ['بدون ضريبة', 'بلا ضريبة'])) {
        vat = 0;
      } else {
        final v = RegExp(r'ضريبة\s*([0-9\u0660-\u0669]+)').firstMatch(raw);
        if (v != null) vat = parseNumber(v.group(1)!);
      }
      // الخصم داخل الجملة: الرقم بعد كلمة «خصم» تحديداً كي لا
      // يلتقط كمية أول صنف في الجملة.
      double? disc;
      if (_hasAny(raw, ['خصم'])) {
        final dm = RegExp(
          r'خصم\s*(?:بقيمة\s*)?([0-9\u0660-\u0669]+(?:\.[0-9]+)?)',
        ).firstMatch(raw);
        if (dm != null) {
          disc = parseNumber(dm.group(1)!);
        }
      }
      return ParsedIntent(
        kind: isQuotation ? IntentKind.createInvoice : IntentKind.createInvoice,
        clientName: client,
        lines: lines,
        discount: disc,
        vatRate: vat,
        raw: raw,
        confidence: client.isEmpty || lines.isEmpty ? 0.5 : 0.9,
        issues: issues,
      );
    }

    // 8. إضافة أصناف للفاتورة الحالية.
    if (_hasAny(raw, ['أضف', 'اضف']) && _looksLikeItems(raw)) {
      return ParsedIntent(
        kind: IntentKind.addItems,
        lines: parseLines(_stripCommandWords(raw)),
        raw: raw,
        confidence: 0.8,
      );
    }

    return ParsedIntent(
      kind: IntentKind.unknown,
      raw: raw,
      issues: const [
        'لم أفهم الأمر — جرّب: أنشئ فاتورة لمحمد، 10 كراتين سكر بسعر 120',
      ],
    );
  }

  /// هل النص يشبه أسطر أصناف؟ (رقم + كلمة)
  static bool _looksLikeItems(String text) {
    final words = text.split(RegExp(r'\s+'));
    for (final w in words) {
      if (parseNumber(w) != null && w != text.trim()) return true;
    }
    return false;
  }

  static bool _hasAny(String text, List<String> keys) {
    for (final k in keys) {
      if (normalizeArabic(text).contains(normalizeArabic(k))) return true;
    }
    return false;
  }

  /// إزالة كلمات الأمر لترك محتوى الأسطر.
  static String _stripCommandWords(String text) {
    var t = text;
    for (final w in [
      'أنشئ فاتورة',
      'انشئ فاتورة',
      'أنشئ عرض سعر',
      'انشئ عرض سعر',
      'أنشئ',
      'انشئ',
      'افتح فاتورة',
      'فاتورة جديدة',
      'فاتورة',
      'عرض سعر',
      'أضف',
      'اضف',
      'بدون ضريبة',
      'بلا ضريبة',
      'من فضلك',
      'لو سمحت',
    ]) {
      t = t.replaceAll(w, '،');
    }
    // حذف عبارة الضريبة الرقمية.
    t = t.replaceAll(RegExp(r'ضريبة\s*[0-9\u0660-\u0669]+\s*(?:٪|%)?'), '،');
    return t;
  }

  /// استخراج اسم العميل بعد «لمـ/لـ».
  static String _extractClient(String text) {
    final m = RegExp(
      r'(?:فاتورة|عرض\s*سعر)\s*(?:جديدة\s*)?(?:لـ|ل)?\s*([^،,]+)',
    ).firstMatch(text);
    if (m != null) {
      final name = _cleanName(m.group(1)!);
      // تجاهل الالتقاط الذي يبدأ برقم (أسطر الأصناف وليس اسماً).
      if (name.isNotEmpty && firstNumber(name) == null) return name;
    }
    return '';
  }

  /// استخراج عميل كشف الحساب.
  static String _extractStatementClient(String text) {
    final m = RegExp(r'كشف\s*حساب\s*(?:لـ|ل)?\s*([^،,]+)').firstMatch(text);
    return m == null ? '' : _cleanName(m.group(1)!);
  }

  /// استخراج ما بعد أحد المفاتيح.
  static String _extractAfter(String text, List<String> keys) {
    final n = normalizeArabic(text);
    for (final k in keys) {
      final idx = n.indexOf(normalizeArabic(k));
      if (idx >= 0) {
        final rest = text.substring((idx + k.length).clamp(0, text.length));
        return _cleanName(rest);
      }
    }
    return '';
  }

  static String _cleanName(String s) {
    var t = s.trim();
    t = t.replaceAll(RegExp(r'^[لـ]\s+'), '');
    t = t.replaceAll(RegExp(r'[.،,!؟?]+$'), '');
    return t.trim();
  }

  /// تحليل أسطر الأصناف: «10 كراتين سكر، سعر الكرتون 120، و5 باكت أرز».
  static List<ParsedLine> parseLines(String body) {
    // الفواصل: ، ؛ «و» قبل رقم جديد.
    // ' و ' بمسافة قبلية فقط حتى لا تنكسر كلمات مثل «كيلو»،
    // مع إزالة «و» العطف الملتصقة برقم في المقاطع.
    final segments = body
        .replaceAll(' و ', '، ')
        .split(RegExp(r'[،;؛\n]'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .map((s) {
          // إزالة «و» العطف الملتصقة برقم: «و5 باكت» → «5 باكت».
          final m = RegExp(r'^و\s*[0-9\u0660-\u0669]').firstMatch(s);
          return m == null ? s : s.substring(1).trim();
        })
        .where((s) => s.isNotEmpty)
        .toList();

    final out = <ParsedLine>[];
    var lastPrice = 0.0;
    var lastPriceUnit = '';
    for (final seg in segments) {
      // سعر؟
      // ملاحظة: \w في Dart ASCII فقط ولا يطابق العربية — نستخدم
      // نفي الأرقام والمسافات لالتقاط اسم وحدة السعر العربي.
      final priceMatch = RegExp(
        r'(?:سعر|سعره|سعرها|بسعر|بـ|ب)\s*(?:ال)?([^0-9\u0660-\u0669\s،؛,]+)\s*([0-9\u0660-\u0669]+(?:\.[0-9]+)?)',
      ).firstMatch(seg);
      final priceOnly = RegExp(
        r'سعر\s*(?:ال)?([^0-9\u0660-\u0669\s،؛,]+)\s*([0-9\u0660-\u0669]+(?:\.[0-9]+)?)',
      ).firstMatch(seg);
      if (priceOnly != null) {
        lastPrice = parseNumber(priceOnly.group(2)!) ?? 0;
        lastPriceUnit = extractUnit(priceOnly.group(1) ?? '');
        // الترقيع الخلفي هنا أيضاً: «10 كراتين سكر، سعر الكرتون 120».
        if (lastPrice > 0 && out.isNotEmpty && out.last.price == null) {
          out[out.length - 1] = ParsedLine(
            raw: out.last.raw,
            quantity: out.last.quantity,
            unit: out.last.unit,
            itemName: out.last.itemName,
            price: lastPrice,
            priceUnit: lastPriceUnit,
            confidence: out.last.confidence,
          );
        }
        continue;
      }
      if (priceMatch != null && priceOnly == null) {
        lastPrice = parseNumber(priceMatch.group(2)!) ?? 0;
        lastPriceUnit = extractUnit(priceMatch.group(1) ?? '');
        // الترقيع الخلفي: «10 كراتين سكر، سعر الكرتون 120» يربط السعر
        // بآخر سطر صنف سبق عبارة السعر.
        if (lastPrice > 0 && out.isNotEmpty && out.last.price == null) {
          out[out.length - 1] = ParsedLine(
            raw: out.last.raw,
            quantity: out.last.quantity,
            unit: out.last.unit,
            itemName: out.last.itemName,
            price: lastPrice,
            priceUnit: lastPriceUnit,
            confidence: out.last.confidence,
          );
        }
        continue;
      }

      // كمية + صنف: «10 كراتين سكر».
      final qty = firstNumber(seg);
      if (qty == null) continue;
      final unit = extractUnit(seg);
      var name = seg
          .replaceAll(
            RegExp(r'[0-9\u0660-\u0669\u06F0-\u06F9]+(?:[.,][0-9]+)?'),
            ' ',
          )
          .trim();
      for (final u in _unitNames) {
        name = name.replaceAll(u, ' ');
      }
      name = name
          .replaceAll(RegExp(r'\bسعر\b'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (name.isEmpty) {
        // «الصنف الثاني» أو «الصنف 2» — إشارة ترتيبية.
        final ord = RegExp(
          r'(?:الصنف|المنتج)\s*(?:ال)?([^0-9\u0660-\u0669\s،؛,]+|[0-9\u0660-\u0669]+)',
        ).firstMatch(seg);
        if (ord != null) {
          final idx = parseNumber(ord.group(1)!);
          if (idx != null) {
            out.add(
              ParsedLine(
                raw: seg,
                quantity: qty,
                unit: unit,
                itemName: 'الصنف ${idx.toInt()}',
                price: lastPrice > 0 ? lastPrice : null,
                priceUnit: lastPriceUnit,
                confidence: 0.45,
              ),
            );
            continue;
          }
        }
        continue;
      }
      out.add(
        ParsedLine(
          raw: seg,
          quantity: qty,
          unit: unit,
          itemName: name,
          price: lastPrice > 0 ? lastPrice : null,
          priceUnit: lastPriceUnit,
          confidence: unit.isEmpty ? 0.6 : 0.85,
        ),
      );
    }
    return out;
  }
}
