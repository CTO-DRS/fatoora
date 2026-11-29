/// محلل نص OCR إلى بيانات فاتورة منظمة (نقي قابل للاختبار).
///
/// يقرأ: اسم العميل/المورد، رقم الفاتورة، التاريخ، وأسطر الأصناف
/// (الموديل، الكمية، الوحدة، السعر، الخصم، الضريبة، الإجمالي) —
/// مع قواعد تنظيف صارمة: حذف ترقيم الصفوف من الأسماء، تجاهل العناوين
/// المنسوخة، اكتشاف المكرر، معالجة الأرقام العربية والهندية، فصل
/// الكمية عن السعر، ومنع تحويل العناوين إلى أصناف.
library;

import '../intelligence/text_utils.dart';

/// بيانات فاتورة مستخرجة من نص OCR.
class OcrInvoiceData {
  const OcrInvoiceData({
    this.clientName = '',
    this.supplierName = '',
    this.invoiceNumber = '',
    this.dateIso = '',
    this.total = null,
    this.vatAmount = null,
    this.vatRate = null,
    this.discount = null,
    this.lines = const [],
    this.confidence = const {},
    this.warnings = const [],
  });

  final String clientName;
  final String supplierName;
  final String invoiceNumber;
  final String dateIso;
  final double? total;
  final double? vatAmount;
  final double? vatRate;
  final double? discount;
  final List<OcrLine> lines;

  /// ثقة كل حقل (اسم الحقل → 0..1).
  final Map<String, double> confidence;

  /// تحذيرات للمستخدم (حقول غير مؤكدة).
  final List<String> warnings;

  bool get hasHighConfidence =>
      confidence.values.every((c) => c >= 0.6);
}

/// سطر صنف مستخرج.
class OcrLine {
  const OcrLine({
    required this.raw,
    this.model = '',
    this.code = '',
    this.quantity,
    this.unit = '',
    this.price,
    this.total,
    this.rowConfidence = 0.6,
    this.suspect = false,
    this.suspectReason = '',
  });

  final String raw;
  final String model;
  final String code;
  final double? quantity;
  final String unit;
  final double? price;
  final double? total;
  final double rowConfidence;

  /// صف غير واضح يحتاج مراجعة يدوية.
  final bool suspect;
  final String suspectReason;

  double get lineTotal =>
      total ?? ((quantity ?? 0) * (price ?? 0));

  bool get isEmpty =>
      model.trim().isEmpty &&
      code.trim().isEmpty &&
      quantity == null &&
      price == null;
}

/// المحلل (دوال ثابتة).
class OcrInvoiceParser {
  OcrInvoiceParser._();

  /// كلمات عناوين لا تُعتبر أصنافاً أبداً.
  static const Set<String> _headerWords = {
    'الصنف', 'الاصناف', 'المنتج', 'الكمية', 'العدد', 'الوحدة', 'السعر',
    'الاجمالي', 'الإجمالي', 'المجموع', 'الملاحظات', 'الموديل', 'النوع',
    'الرقم', 'الكود', 'التاريخ', 'الفاتورة', 'اسم', 'اسم العميل',
    'المورد', 'العميل', 'الخصم', 'الضريبة', 'المتوسط', 'الطابع', 'م',
    'صف', 'الصف', 'الصفحة', 'الصلاة', 'الطلب', 'الخ', 'الشكر',
  };

  /// التطبيع القوي لسطر OCR.
  static String _clean(String s) {
    var t = s
        .replaceAll(RegExp('[|_«»"\'`]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return t;
  }

  /// حذف ترقيم الصفوف من بداية الاسم: «1. سكر» / «٣- سكر» / «01) سكر».
  static String stripRowNumber(String s) {
    return s.replaceFirst(
      RegExp(r'^\s*[0-9\u0660-\u0669]{1,4}\s*[.)\-–:]?\s+'),
      '',
    );
  }

  /// هل النص عنوان جدول (كلمة مفتاحية للرأس)؟
  static bool isHeaderText(String s) {
    final n = normalizeArabic(_clean(s));
    for (final h in _headerWords) {
      if (n == normalizeArabic(h)) return true;
    }
    // سطر يتكون كله من كلمات رأس معروفة.
    final words = n.split(' ').where((w) => w.isNotEmpty).toList();
    if (words.isNotEmpty && words.length <= 8) {
      var headerCount = 0;
      for (final w in words) {
        for (final h in _headerWords) {
          if (normalizeArabic(h) == w) {
            headerCount++;
            break;
          }
        }
      }
      if (headerCount >= (words.length / 2).ceil()) return true;
    }
    return false;
  }

  /// تحويل تاريخ عربي نصي إلى ISO (2026/05/01 أو 01-05-2026 أو 2026.05.01).
  static String parseDate(String s) {
    final m = RegExp(
      r'(\d{4})[\/\-.](\d{1,2})[\/\-.](\d{1,2})|'
      r'(\d{1,2})[\/\-.](\d{1,2})[\/\-.](\d{4})',
    ).firstMatch(s);
    if (m == null) return '';
    if (m.group(1) != null) {
      final y = m.group(1)!;
      final mo = m.group(2)!.padLeft(2, '0');
      final d = m.group(3)!.padLeft(2, '0');
      return '$y-$mo-$d';
    }
    final d = m.group(4)!;
    final mo = m.group(5)!.padLeft(2, '0');
    final y = m.group(6)!;
    // الترتيب الشائع يوم/شهر/سنة.
    return '$y-$mo-${d.padLeft(2, '0')}';
  }

  /// استخراج رقم الفاتورة من نص.
  static String extractInvoiceNumber(String text) {
    final patterns = [
      RegExp(r'(?:فاتورة\s*رقم|رقم\s*الفاتورة|فاتورة|رقم)[:\s#]*([A-Za-z0-9\u0660-\u0669\-\/]{2,20})'),
      RegExp(r'(?:invoice|no|number)[:\s#]*([A-Za-z0-9\-\/]{2,20})', caseSensitive: false),
    ];
    for (final p in patterns) {
      final m = p.firstMatch(text);
      if (m != null) {
        final v = normalizeDigits(m.group(1)!).trim();
        if (v.isNotEmpty) return v;
      }
    }
    return '';
  }

  /// استخراج أسماء (عميل/مورد) — سطراً-بسطر لمنع التقاط المورد من
  /// سطر العميل (كلمة «مؤسسة» قد تظهر في الاسمين معاً).
  static (String, String) extractNames(String text) {
    final rows = text
        .split('\n')
        .map(_clean)
        .where((s) => s.isNotEmpty)
        .toList();
    String client = '';
    String supplier = '';
    final clientRe = RegExp(
      r'(?:العميل|الزبون|حضرة|حضرات|السيد)\s*[:\-]?\s*(.+)'
    );
    final supplierRe = RegExp(
      r'(?:المورد|البائع)\s*[:\-]?\s*(.+)'
    );
    final genericRe = RegExp(
      r'(?:المؤسسة|الشركة|مؤسسة|شركة)\s*[:\-]?\s*(.+)'
    );
    for (final line in rows) {
      if (client.isEmpty) {
        final m = clientRe.firstMatch(line);
        if (m != null) client = m.group(1)!.trim();
      } else if (supplier.isEmpty) {
        final m = supplierRe.firstMatch(line);
        if (m != null) supplier = m.group(1)!.trim();
      }
      if (client.isNotEmpty && supplier.isNotEmpty) break;
    }
    // احتياط: مؤسسة/شركة في سطر لا يحوي اسم العميل.
    if (supplier.isEmpty) {
      for (final line in rows) {
        if (client.isNotEmpty && line.contains(client)) continue;
        final m = genericRe.firstMatch(line);
        if (m != null) {
          supplier = m.group(1)!.trim();
          break;
        }
      }
    }
    String clamp(String v) => v.length > 60 ? v.substring(0, 60).trim() : v;
    return (clamp(client), clamp(supplier));
  }

  /// استخراج الأرقام من نص سطر (مرتبة).
  static List<double> numbersIn(String s) {
    final matches = RegExp(
      r'[0-9\u0660-\u0669\u06F0-\u06F9]+(?:[.,][0-9\u0660-\u0669\u06F0-\u06F9]+)?',
    ).allMatches(s);
    return [
      for (final m in matches)
        double.tryParse(
          normalizeDigits(m.group(0)!).replaceAll(',', ''),
        ) ?? 0,
    ].where((v) => v >= 0).toList();
  }

  /// استخراج الوحدة من سطر.
  static String extractUnit(String s) {
    for (final u in [
      'كرتون', 'كراتين', 'باكت', 'علبة', 'علب', 'كيس', 'درزن', 'صندوق',
      'حبة', 'حبات', 'قطعة', 'قطع', 'متر', 'كيلو', 'كيلوجرام', 'كجم',
      'لتر', 'ليتر', 'طن', 'شنطة',
    ]) {
      if (s.contains(u)) {
        switch (u) {
          case 'كراتين': return 'كرتون';
          case 'علبة': case 'علب': return 'باكت';
          case 'حبات': return 'حبة';
          case 'قطع': return 'قطعة';
          case 'كيلوجرام': case 'كجم': return 'كيلو';
          case 'ليتر': return 'لتر';
          default: return u;
        }
      }
    }
    return '';
  }

  /// المحلل الرئيسي لنص فاتورة كامل.
  static OcrInvoiceData parse(String rawText) {
    final text = rawText.replaceAll('\r\n', '\n');
    final lines = text
        .split('\n')
        .map(_clean)
        .where((s) => s.isNotEmpty)
        .toList();

    // ترويسة: رقم الفاتورة، التاريخ، الأسماء، الإجماليات.
    final invoiceNumber = extractInvoiceNumber(text);
    String dateIso = '';
    for (final l in lines) {
      final d = parseDate(l);
      if (d.isNotEmpty) {
        dateIso = d;
        break;
      }
    }
    final (client, supplier) = extractNames(text);

    // الإجماليات: مطابقة سطراً-بسطر حتى لا تلتقط كلمة «الاجمالي»
    // في ترويسة الجدول وتقرأ رقم سطر الأصناف بعدها كإجمالي.
    double? total;
    double? vat;
    double? vatRate;
    double? discount;
    final confidence = <String, double>{};
    final warnings = <String>[];

    final totalRe = RegExp(
      r'(?:الإجمالي\s*النهائي|الاجمالي\s*النهائي|الإجمالي\s*الكلي|الاجمالي\s*الكلي|الإجمالي|الاجمالي|المجموع|النهائي)\s*[:\s]*([0-9\u0660-\u0669\u06F0-\u06F9]+(?:\.[0-9\u0660-\u0669]+)?)',
    );
    final vatRe = RegExp(
      r'(?:ضريبة\s*القيمة\s*المضافة|الضريبة|VAT)\s*(?:\(?([0-9\u0660-\u0669]+)\s*(?:٪|%)\)?)?\s*[:\s]*([0-9\u0660-\u0669\u06F0-\u06F9]+(?:\.[0-9]+)?)',
    );
    final discRe = RegExp(
      r'(?:الخصم|خصم)\s*[:\s]*([0-9\u0660-\u0669\u06F0-\u06F9]+(?:\.[0-9]+)?)',
    );
    // تخزين التظاهرات للفلترة لاحقاً في حلقة الأسطر.
    String? totalRaw;
    String? vatRaw;
    String? discRaw;
    for (final line in lines) {
      if (isHeaderText(line)) continue;
      if (total == null) {
        final m = totalRe.firstMatch(line);
        if (m != null) {
          final v = double.tryParse(normalizeDigits(m.group(1)!));
          if (v != null && v > 0) {
            total = v;
            totalRaw = m.group(0);
            confidence['total'] = 0.85;
          }
        }
      }
      if (vat == null) {
        final m = vatRe.firstMatch(line);
        if (m != null) {
          vat = double.tryParse(normalizeDigits(m.group(2) ?? m.group(1) ?? ''));
          final r = m.group(1);
          if (r != null) vatRate = double.tryParse(normalizeDigits(r));
          vatRaw = m.group(0);
          confidence['vat'] = 0.8;
        }
      }
      if (discount == null) {
        final m = discRe.firstMatch(line);
        if (m != null) {
          discount = double.tryParse(normalizeDigits(m.group(1)!));
          discRaw = m.group(0);
          confidence['discount'] = 0.8;
        }
      }
      if (total != null && vat != null && discount != null) break;
    }

    // أسطر الأصناف.
    final items = <OcrLine>[];
    for (final line in lines) {
      if (isHeaderText(line)) continue;
      // سطر تاريخ أو رقم فاتورة — ليس أصنفاً (التاريخ يولد أرقاماً).
      if (parseDate(line).isNotEmpty) continue;
      if (line.contains('التاريخ') || line.contains('فاتورة')) continue;
      // سطر خلاصة إجمالي — ليس أصنفاً.
      if (totalRaw != null && line.contains(totalRaw)) continue;
      if (vatRaw != null && line.contains(vatRaw)) continue;
      if (discRaw != null && line.contains(discRaw)) continue;
      // إزالة ترقيم الصف قبل استخراج الأرقام كي لا يختل العمود الأول.
      final workLine = stripRowNumber(line);
      final nums = numbersIn(workLine);
      final unit = extractUnit(line);
      final noRowNum = workLine;

      // سطر صنف يحتاج: اسم غير فارغ + رقمين على الأقل (كمية وسعر).
      if (nums.length >= 2 && noRowNum.length > 2) {
        // اصطلاح السطر: الاسم ثم الكمية ثم السعر ثم الإجمالي إن وجد.
        var qty = nums[0];
        double? price;
        double? lineTotal;
        if (nums.length >= 3) {
          price = nums[1];
          lineTotal = nums[2];
        } else {
          price = nums[1];
        }
        // تناسق: كمية × سعر = إجمالي؟
        var rowConf = 0.7;
        var suspect = false;
        var reason = '';
        if (lineTotal != null && (qty * price - lineTotal).abs() > 0.05) {
          rowConf = 0.45;
          suspect = true;
          reason = 'الكمية × السعر لا تساوي الإجمالي — تحقق من ترتيب الأعمدة';
          // محاولة تصحيح الترتيب: ربما السعر أولاً ثم الكمية.
          if ((price * qty - lineTotal).abs() <= 0.05) {
            final t = qty;
            qty = price;
            price = t;
            rowConf = 0.6;
            suspect = false;
            reason = '';
          }
        }
        var name = noRowNum;
        // إزالة الأرقام من الاسم.
        name = name.replaceAll(
          RegExp(r'[0-9\u0660-\u0669\u06F0-\u06F9]+(?:[.,][0-9]+)?'), ' ',
        ).replaceAll(RegExp(r'\s+'), ' ').trim();
        if (name.isEmpty || isHeaderText(name)) continue;

        // كشف التكرار: نفس الاسم والكمية والسعر.
        final dup = items.any((e) =>
            e.model == name && e.quantity == qty && e.price == price);
        if (dup) {
          rowConf = 0.4;
          suspect = true;
          reason = 'صف مكرر في النص الأصلي';
        }
        items.add(OcrLine(
          raw: line,
          model: name,
          quantity: qty,
          unit: unit,
          price: price,
          total: lineTotal,
          rowConfidence: rowConf,
          suspect: suspect,
          suspectReason: reason,
        ));
      } else if (nums.length == 1 && noRowNum.length > 3 && unit.isNotEmpty) {
        // سطر يحمل كمية ووحدة بلا سعر — غير مؤكد.
        items.add(OcrLine(
          raw: line,
          model: stripRowNumber(
            line.replaceAll(
              RegExp(r'[0-9\u0660-\u0669\u06F0-\u06F9]+(?:[.,][0-9]+)?'), ' ',
            ).replaceAll(RegExp(r'\s+'), ' ').trim(),
          ),
          quantity: nums[0],
          unit: unit,
          rowConfidence: 0.4,
          suspect: true,
          suspectReason: 'سطر ناقص — تعذر فصل السعر عن الكمية',
        ));
      }
    }

    if (client.isEmpty) {
      warnings.add('لم يُعثر على اسم العميل — أضفه يدوياً');
      confidence['clientName'] = 0.1;
    } else {
      confidence['clientName'] = 0.75;
    }
    if (invoiceNumber.isEmpty) {
      warnings.add('لم يُعثر على رقم الفاتورة — سيُولَّد رقماً تلقائياً');
      confidence['invoiceNumber'] = 0.1;
    } else {
      confidence['invoiceNumber'] = 0.85;
    }
    if (dateIso.isEmpty) {
      warnings.add('لم يُعثر على التاريخ — سيُستخدم تاريخ اليوم');
      confidence['date'] = 0.1;
    } else {
      confidence['date'] = 0.9;
    }
    for (final it in items) {
      if (it.suspect) {
        warnings.add('«${it.model}»: ${it.suspectReason}');
      }
    }

    return OcrInvoiceData(
      clientName: client,
      supplierName: supplier,
      invoiceNumber: invoiceNumber,
      dateIso: dateIso,
      total: total,
      vatAmount: vat,
      vatRate: vatRate,
      discount: discount,
      lines: items,
      confidence: confidence,
      warnings: warnings,
    );
  }
}

/// مطابقة نتائج OCR مع كتالوج المستخدم (نقي قابل للاختبار).
class CatalogMatchResult {
  const CatalogMatchResult({
    required this.matchedKey,
    required this.matchedName,
    required this.score,
    this.suggestedPrice,
    this.suggestedUnit = '',
  });

  final String matchedKey;
  final String matchedName;
  final double score;
  final double? suggestedPrice;
  final String suggestedUnit;

  bool get isConfident => score >= 0.75;
}

class CatalogMatcher {
  CatalogMatcher._();

  /// مطابقة اسم صنف OCR مع الكتالوج (تشابه تام > يحتوي > تحرير).
  static List<CatalogMatchResult> matchAll(
    String ocrName, {
    required List<Map<String, Object?>> catalog,
  }) {
    final n = normalizeArabic(ocrName.trim());
    if (n.isEmpty || catalog.isEmpty) return const [];
    final out = <MapEntry<double, Map<String, Object?>>>[];
    for (final c in catalog) {
      final name = normalizeArabic('${c['name'] ?? ''}'.trim());
      final code = normalizeDigits('${c['code'] ?? ''}'.trim());
      final barcode = normalizeDigits('${c['barcode'] ?? ''}'.trim());
      var score = 0.0;
      if (name == n) {
        score = 1;
      } else if (n.contains(name) && name.length >= 2) {
        score = 0.85;
      } else if (name.contains(n) && n.length >= 2) {
        score = 0.8;
      } else {
        // تحرير بسيط.
        score = _levenshteinSim(n, name);
      }
      if (barcode.isNotEmpty && barcode == normalizeDigits(ocrName)) {
        score = 1;
      } else if (code.isNotEmpty && code == normalizeDigits(ocrName)) {
        score = 0.95;
      }
      if (score >= 0.4) {
        out.add(MapEntry(score, c));
      }
    }
    out.sort((a, b) => b.key.compareTo(a.key));
    return [
      for (final e in out.take(3))
        CatalogMatchResult(
          matchedKey: '${e.value['key'] ?? ''}',
          matchedName: '${e.value['name'] ?? ''}',
          score: e.key,
          suggestedPrice: (e.value['default_price'] as num?)?.toDouble(),
          suggestedUnit: '${e.value['unit'] ?? ''}',
        ),
    ];
  }

  static double _levenshteinSim(String a, String b) {
    if (a.isEmpty || b.isEmpty) return 0;
    final maxLen = a.length > b.length ? a.length : b.length;
    var prev = List<int>.generate(b.length + 1, (i) => i);
    var cur = List<int>.filled(b.length + 1, 0);
    for (var i = 1; i <= a.length; i++) {
      cur[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        var v = prev[j - 1] + cost;
        if (prev[j] + 1 < v) v = prev[j] + 1;
        if (cur[j - 1] + 1 < v) v = cur[j - 1] + 1;
        cur[j] = v;
      }
      final t = prev;
      prev = cur;
      cur = t;
    }
    return 1 - (prev[b.length] / maxLen);
  }
}
