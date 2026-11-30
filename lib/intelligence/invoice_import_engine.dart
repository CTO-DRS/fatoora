/// محرك استخراج الفاتورة الكاملة من ملف (نقي دون Flutter) — v0.3.7.
///
/// يأخذ جدول [ImportTable] المُستخرَج أصلاً من أي صيغة يدعمها مركز
/// الاستيراد الذكي (Excel xlsx، CSV/TSV، JSON، PDF نصي، Word docx،
/// صور OCR) ويحاول التعرف على فاتورة كاملة منها:
///
/// 1. ترويسة معلومات: عميل، تاريخ، رقم فاتورة، ضريبة، خصم، إجمالي
///    مذكور، عملة — تُقرأ من صفوف «مفتاح: قيمة» حول الجدول.
/// 2. أسطر أصناف: اسم، كمية، وحدة، سعر وحدة، إجمالي سطر — تُقرأ من
///    أعمدة الجدول بمرادفات عربية/إنجليزية.
/// 3. تحقق: كميات وأسعار موجبة، توازن الإجمالي المحسوب مع المذكور،
///    ونسبة ضريبة منطقية — كل انحراف يصبح تحذيراً عربياً واضحاً.
///
/// النتيجة [FileInvoiceDraft] جاهزة لحقن المحرر عبر `openEditor`
/// (نفس مسار المسح الضوئي: مسودة للمراجعة قبل الاعتماد) — القراءة
/// كلها محلية على الجهاز دون أي إنترنت ولا رفع.
library;

import 'text_utils.dart' show normalizeArabic;
import 'import_engine.dart'
    show ImportTable, parseFlexibleAmount, normalizeDigits;

/// سطر صنف مستخرج من جدول الملف.
class FileInvoiceLine {
  const FileInvoiceLine({
    required this.raw,
    required this.name,
    this.quantity,
    this.unitPrice,
    this.unit = '',
    this.lineTotal,
    this.warning,
  });

  /// السطر الخام كما ورد من الملف (للعرض في المراجعة).
  final String raw;

  /// اسم الصنف.
  final String name;

  /// الكمية (قد تُغيب — حينها السطر مرفوض بتحذير).
  final double? quantity;

  /// سعر الوحدة.
  final double? unitPrice;

  /// الوحدة إن وُجد عمود لها.
  final String unit;

  /// إجمالي السطر المذكور في الملف.
  final double? lineTotal;

  /// تحذير خاص بهذا السطر (مثلاً: الإجمالي لا يطابق الكمية×السعر).
  final String? warning;

  /// إجمالي السطر الفعلي: المذكور إن وُجد وإلا الكمية×السعر.
  double get effectiveTotal {
    if (lineTotal != null) return lineTotal!;
    final q = quantity, p = unitPrice;
    if (q != null && p != null) return _round2(q * p);
    return 0;
  }

  FileInvoiceLine clone() => FileInvoiceLine(
    raw: raw,
    name: name,
    quantity: quantity,
    unitPrice: unitPrice,
    unit: unit,
    lineTotal: lineTotal,
    warning: warning,
  );
}

/// مسودة فاتورة مستخرجة من ملف — جاهزة للمراجعة ثم حقن المحرر.
class FileInvoiceDraft {
  const FileInvoiceDraft({
    this.clientName = '',
    this.dateIso = '',
    this.docNumber = '',
    this.currency = '',
    this.vatRate,
    this.vatAmount,
    this.discount = 0,
    this.statedTotal,
    required this.lines,
    this.warnings = const [],
    this.notes = const [],
    this.confidence = 0,
  });

  /// اسم العميل من ترويسة الملف (قد يغيب — المستخدم يكمله).
  final String clientName;

  /// التاريخ بصيغة ISO (yyyy-MM-dd) أو فارغ.
  final String dateIso;

  /// رقم الفاتورة إن ذُكر.
  final String docNumber;

  /// العملة إن ذُكرت صراحة.
  final String currency;

  /// نسبة الضريبة 0..100 إن ذُكرت كنسبة.
  final double? vatRate;

  /// مبلغ الضريبة إن ذُكر كمبلغ ثابت.
  final double? vatAmount;

  /// الخصم كمبلغ مطلق (النسبة تُحوَّل لمبلغ إن عُرف المجموع).
  final double discount;

  /// الإجمالي المذكور في الملف (للمقارنة).
  final double? statedTotal;

  /// أسطر الأصناف الصالحة.
  final List<FileInvoiceLine> lines;

  /// تحذيرات عربية للمستخدم.
  final List<String> warnings;

  /// ملاحظات تقنية.
  final List<String> notes;

  /// ثقة الاستخراج 0..1.
  final double confidence;

  bool get isValid => lines.isNotEmpty;

  /// المجموع الفرعي المحسوب من الأسطر.
  double get computedSubtotal =>
      _round2(lines.fold(0.0, (s, l) => s + l.effectiveTotal));

  /// مبلغ الضريبة المحسوب: المذكور إن وُجد وإلا النسبة×الصافي
  /// بعد الخصم — نفس اصطلاح `InvoiceDoc.vatAmount` (الضريبة على
  /// الصافي لا على المجموع الخام).
  double? get computedVat {
    if (vatAmount != null) return _round2(vatAmount!);
    final r = vatRate;
    if (r != null && r > 0) {
      return _round2((computedSubtotal - discount) * r / 100);
    }
    return null;
  }

  /// الإجمالي النهائي المحسوب: المجموع − الخصم + الضريبة.
  double get computedTotal =>
      _round2(computedSubtotal - discount + (computedVat ?? 0));
}

/// نتيجة محاولة الاستخراج: مسودة أو رفض مبرَّر بالعربية.
class FileInvoiceExtraction {
  const FileInvoiceExtraction({this.draft, this.rejection});

  final FileInvoiceDraft? draft;

  /// سبب الرفض العربي الواضح (null عند النجاح).
  final String? rejection;

  bool get ok => draft != null && draft!.isValid;
}

// ---------------------------------------------------------------------------
// مرادفات الأعمدة.
// ---------------------------------------------------------------------------

enum _InvCol { name, quantity, unit, price, lineTotal, code, none }

const Map<_InvCol, List<String>> _colSynonyms = {
  _InvCol.name: [
    'الصنف',
    'الاصناف',
    'اسم الصنف',
    'الاسم',
    'اسم',
    'المنتج',
    'السلعة',
    'المادة',
    'الوصف',
    'البيان',
    'البند',
    'item',
    'items',
    'description',
    'product',
    'name',
  ],
  _InvCol.quantity: [
    'الكمية',
    'كمية',
    'العدد',
    'عدد',
    'الكميات',
    'qty',
    'quantity',
    'count',
  ],
  _InvCol.unit: ['الوحدة', 'وحدة', 'وحدة القياس', 'unit'],
  _InvCol.price: [
    'السعر',
    'سعر',
    'سعر الوحدة',
    'السعر الفردي',
    'سعر البيع',
    'price',
    'unit price',
    'سعر القطعة',
  ],
  _InvCol.lineTotal: [
    'الاجمالي',
    'الإجمالي',
    'اجمالي السطر',
    'المجموع',
    'المبلغ',
    'القيمة',
    'قيمة السطر',
    'total',
    'amount',
    'line total',
  ],
  _InvCol.code: ['الكود', 'الرمز', 'باركود', 'code', 'sku', 'الباركود'],
};

/// مطابقة ترويسة عمود لأحد حقول الفاتورة.
_InvCol _matchColumn(String header) {
  final h = normalizeArabic(header);
  if (h.isEmpty) return _InvCol.none;
  for (final entry in _colSynonyms.entries) {
    for (final syn in entry.value) {
      final n = normalizeArabic(syn);
      if (h == n || (h.length > n.length + 2 && h.contains(n))) {
        return entry.key;
      }
    }
  }
  return _InvCol.none;
}

// ---------------------------------------------------------------------------
// مرادفات ترويسة المعلومات (صفوف مفتاح: قيمة).
// ---------------------------------------------------------------------------
enum _InfoKey { client, date, docNumber, vat, discount, total, currency }

const Map<_InfoKey, List<String>> _infoSynonyms = {
  _InfoKey.client: [
    'العميل',
    'اسم العميل',
    'المشتري',
    'الزبون',
    'زبون',
    'مقابل',
    'الجهة',
    'customer',
    'client',
  ],
  _InfoKey.date: ['التاريخ', 'تاريخ الفاتورة', 'date'],
  _InfoKey.docNumber: [
    'رقم الفاتورة',
    'فاتورة رقم',
    'رقم المستند',
    'رقم القائمة',
    'الفاتورة',
    'invoice no',
    'رقم',
  ],
  _InfoKey.vat: [
    'ضريبة القيمة المضافة',
    'الضريبة',
    'ضريبة',
    'vat',
    'الضريبة %',
  ],
  _InfoKey.discount: ['الخصم', 'خصم', 'discount'],
  _InfoKey.total: [
    'الاجمالي النهائي',
    'الإجمالي النهائي',
    'الاجمالي الكلي',
    'الإجمالي الكلي',
    'الاجمالي',
    'الإجمالي',
    'المجموع',
    'النهائي',
    'total',
  ],
  _InfoKey.currency: ['العملة', 'العمله', 'currency'],
};

_InfoKey? _matchInfoKey(String key) {
  final k = normalizeArabic(key).replaceAll(':', '').replaceAll('؟', '').trim();
  if (k.isEmpty) return null;
  for (final entry in _infoSynonyms.entries) {
    for (final syn in entry.value) {
      final n = normalizeArabic(syn);
      if (k == n) return entry.key;
    }
  }
  return null;
}

// ---------------------------------------------------------------------------
// محرك الاستخراج.
// ---------------------------------------------------------------------------

/// استخراج مسودة فاتورة كاملة من جدول ملف.
///
/// يعيد [FileInvoiceExtraction] بمسودة جاهزة أو رفض مبرر بالعربية.
FileInvoiceExtraction extractInvoiceFromTable(ImportTable table) {
  if (table.rows.isEmpty) {
    return const FileInvoiceExtraction(
      rejection: 'الجدول فارغ — لا شيء لاستخراجه.',
    );
  }

  // جدول بعمود واحد (سطور PDF/OCR) لا يمثل فاتورة بجدولية — المسح
  // الضوئي يقرأ هذه الحالة بأسلوبه الخاص.
  if (table.colCount <= 1) {
    return const FileInvoiceExtraction(
      rejection:
          'الجدول بعمود واحد لا يمثل فاتورة (الصنف + الكمية + السعر). '
          'استخدم شاشة المسح الضوئي لقراءة الفواتير الممسوحة، '
          'أو هدف الأصناف لقوائم بسيطة.',
    );
  }

  // 1) تعيين الأعمدة من الترويسة (المكتشفة أو أول صف يشبه ترويسة).
  var cols = [for (var i = 0; i < table.colCount; i++) _InvCol.none];
  var headerRowIndex = table.headerDetected ? -1 : -2;

  if (table.headerDetected) {
    for (var c = 0; c < table.colCount; c++) {
      cols[c] = _matchColumn(table.headers[c]);
    }
  } else {
    // ابحث عن أول صف يشبه ترويسة فاتورة: خليتان على الأقل تطابقان مرادفات.
    for (var r = 0; r < table.rows.length && r < 8; r++) {
      var hits = 0;
      final candidate = [
        for (var c = 0; c < table.rowWidth(r); c++)
          _matchColumn(_cell(table, r, c)),
      ];
      for (final f in candidate) {
        if (f != _InvCol.none) hits++;
      }
      if (hits >= 2) {
        cols = candidate;
        headerRowIndex = r;
        break;
      }
    }
  }

  final mappedCols = cols.where((f) => f != _InvCol.none).length;
  final hasName = cols.contains(_InvCol.name);
  final hasNumericRole =
      cols.contains(_InvCol.quantity) ||
      cols.contains(_InvCol.price) ||
      cols.contains(_InvCol.lineTotal);

  if (!hasName || !hasNumericRole) {
    return const FileInvoiceExtraction(
      rejection:
          'لم يُتعرف على جدول فاتورة — تحتاج الفاتورة أعمدة الصنف '
          'والكمية والسعر (أو الإجمالي). استخدم هدف «الأصناف» أو '
          '«العملاء» لقوائم الكتالوج البسيطة.',
    );
  }

  // 2) اجتياز الصفوف: ترويسة معلومات / أسطر أصناف / صفوف غريبة.
  final lines = <FileInvoiceLine>[];
  final warnings = <String>[];
  final notes = <String>[];
  final info = <_InfoKey, String>{};
  var skippedForeign = 0;

  for (var r = 0; r < table.rows.length; r++) {
    if (r == headerRowIndex) continue;

    // صف مفتاح: قيمة (معلومات الترويسة)؟
    final infoPair = _parseInfoRow(table, r);
    if (infoPair != null) {
      info[infoPair.$1] = infoPair.$2;
      continue;
    }

    final (line, skipWarn) = _parseLineRow(table, r, cols);
    if (line == null) {
      // سطر مرفوض بتحذير معلن أو صف غريب يُعدّ فقط.
      if (skipWarn != null) {
        warnings.add(skipWarn);
      } else {
        skippedForeign++;
      }
      continue;
    }
    if (line.warning != null) warnings.add(line.warning!);
    lines.add(line);
  }

  if (skippedForeign > 0) {
    notes.add(
      'تُجوهِلت $skippedForeign صفوفاً لا تشبه أصنافاً ولا ترويسة معلومات.',
    );
  }

  if (lines.isEmpty) {
    return FileInvoiceExtraction(
      rejection:
          'لم يُعثر على أسطر أصناف صالحة (اسم + كمية موجبة وسعر). '
          'راجع ترتيب الأعمدة في الملف.',
      draft: null,
    );
  }

  // 3) تفسير معلومات الترويسة.
  final clientName = info[_InfoKey.client] ?? '';
  final dateIso = info[_InfoKey.date] != null
      ? parseFlexibleDate(info[_InfoKey.date]!)
      : '';
  if (info[_InfoKey.date] != null && dateIso.isEmpty) {
    warnings.add('تاريخ غير مقروء: «${info[_InfoKey.date]}» — أدخله يدوياً.');
  }
  final docNumber = info[_InfoKey.docNumber] ?? '';
  final currency = info[_InfoKey.currency] ?? '';

  double? vatRate;
  double? vatAmount;
  double discount = 0;
  double? statedTotal;

  final subtotal = _round2(lines.fold(0.0, (s, l) => s + l.effectiveTotal));

  final vatRaw = info[_InfoKey.vat];
  if (vatRaw != null) {
    final v = parseFlexibleAmount(vatRaw);
    if (v == null) {
      warnings.add('قيمة الضريبة غير مقروءة: «$vatRaw».');
    } else if (vatRaw.contains('%') || vatRaw.contains('٪')) {
      vatRate = v;
    } else if (v <= 100) {
      vatRate = v;
    } else {
      vatAmount = _round2(v);
    }
    if (vatRate != null && (vatRate < 0 || vatRate > 100)) {
      warnings.add(
        'نسبة الضريبة $vatRate خارج النطاق المنطقي (0–100) — ستُتجاهل.',
      );
      vatRate = null;
    }
  }

  final discRaw = info[_InfoKey.discount];
  if (discRaw != null) {
    final v = parseFlexibleAmount(discRaw);
    if (v == null) {
      warnings.add('قيمة الخصم غير مقروءة: «$discRaw».');
    } else if (discRaw.contains('%') || discRaw.contains('٪')) {
      discount = _round2(subtotal * v / 100);
      notes.add('الخصم المئوي $v% حُوِّل إلى مبلغ على المجموع الفرعي.');
    } else {
      discount = _round2(v);
    }
    if (discount < 0) {
      warnings.add('الخصم سالب — ستُتجاهل قيمته.');
      discount = 0;
    }
  }

  final totalRaw = info[_InfoKey.total];
  if (totalRaw != null) statedTotal = parseFlexibleAmount(totalRaw);

  // 4) توازن الإجماليات — الضريبة على الصافي بعد الخصم (اصطلاح
  // InvoiceDoc في التطبيق: netTotal ثم vatAmount).
  final computedVat =
      vatAmount ??
      ((vatRate != null && vatRate > 0)
          ? _round2((subtotal - discount) * vatRate / 100)
          : null);
  final computedTotal = _round2(subtotal - discount + (computedVat ?? 0));
  if (vatAmount != null && vatRate == null && subtotal > 0) {
    final impliedRate = vatAmount / subtotal * 100;
    if (impliedRate > 100) {
      warnings.add('مبلغ الضريبة أكبر من المجموع الفرلي — تحقق من القيمة.');
    }
  }
  if (statedTotal != null) {
    final tol = [0.05, statedTotal * 0.005].reduce((a, b) => a > b ? a : b);
    if ((statedTotal - computedTotal).abs() > tol) {
      warnings.add(
        'الإجمالي المذكور ${_fmt(statedTotal)} لا يطابق المحسوب '
        '${_fmt(computedTotal)} — راجع الأسطر أو الضريبة/الخصم.',
      );
    }
  }

  // 5) الثقة: نسبة الأعمدة المعينة + غنى الترويسة.
  final mappedScore = mappedCols / 4;
  final infoScore = info.length / 6;
  final confidence = (mappedScore * 0.6 + infoScore * 0.4)
      .clamp(0.0, 1.0)
      .toDouble();

  return FileInvoiceExtraction(
    draft: FileInvoiceDraft(
      clientName: clientName,
      dateIso: dateIso,
      docNumber: docNumber,
      currency: currency,
      vatRate: vatRate,
      vatAmount: vatAmount,
      discount: discount,
      statedTotal: statedTotal,
      lines: lines,
      warnings: warnings,
      notes: notes,
      confidence: confidence,
    ),
  );
}

// ---------------------------------------------------------------------------
// أدوات داخلية.
// ---------------------------------------------------------------------------

String _cell(ImportTable t, int r, int c) {
  if (c < 0 || c >= t.rows[r].length) return '';
  return t.rows[r][c];
}

double _round2(double v) => (v * 100).roundToDouble() / 100;

String _fmt(double v) {
  final s = v.toStringAsFixed(2);
  return s.endsWith('.00') ? s.substring(0, s.length - 3) : s;
}

/// فك صف «مفتاح: قيمة» من صفوف المعلومات حول الجدول.
///
/// صف المعلومات: خلية تحمل «المفتاح: القيمة»، أو مفتاح في عمود
/// والقيمة في أول عمود غير فارغ بعده. يُقبل فقط حين يطابق المفتاح
/// مرادفات معلومة — أسماء الأصناف لا تطابقها عملياً.
(_InfoKey, String)? _parseInfoRow(ImportTable table, int r) {
  // المرحلة أ: خلية «المفتاح: القيمة» — القيمة قد تحوي أرقاماً
  // (الضريبة: 15%) فلا يُستبعد المصفوف الرقمي هنا.
  for (var c = 0; c < table.rowWidth(r); c++) {
    final cell = _cell(table, r, c).trim();
    if (cell.isEmpty) continue;
    final colon = cell.indexOf(':');
    if (colon <= 0) continue;
    final k = _matchInfoKey(cell.substring(0, colon).trim());
    if (k == null) continue;
    final value = cell.substring(colon + 1).trim();
    if (value.isEmpty) continue;
    return (k, value);
  }
  // المرحلة ب: مفتاح نصي صافٍ (بلا أرقام وبلا نقطتين) والقيمة في
  // أول خلية غير فارغة بعده — القيمة قد تكون رقمية.
  for (var c = 0; c < table.rowWidth(r); c++) {
    final cell = _cell(table, r, c).trim();
    if (cell.isEmpty) continue;
    if (cell.contains(':')) continue; // غطّتها المرحلة أ ولم تطابق.
    if (parseFlexibleAmount(cell) != null) continue;
    final k = _matchInfoKey(cell);
    if (k == null) continue;
    for (var c2 = c + 1; c2 < table.rowWidth(r); c2++) {
      final v2 = _cell(table, r, c2).trim();
      if (v2.isNotEmpty) return (k, v2);
    }
  }
  return null;
}

/// فك سطر صنف من صف الجدول.
///
/// يعيد (السطر أو null، تحذير الرفض إن رُفض بسببه المعروف).
(FileInvoiceLine?, String?) _parseLineRow(
  ImportTable table,
  int r,
  List<_InvCol> cols,
) {
  final nameIdx = cols.indexOf(_InvCol.name);
  final name = _cell(table, r, nameIdx).trim();
  if (name.isEmpty) return (null, null);

  final raw = table.rows[r].map((e) => e.trim()).join(' | ');

  // قراءة الأعمدة الرقمية.
  final qtyIdx = cols.indexOf(_InvCol.quantity);
  final priceIdx = cols.indexOf(_InvCol.price);
  final totalIdx = cols.indexOf(_InvCol.lineTotal);
  final unitIdx = cols.indexOf(_InvCol.unit);
  final codeIdx = cols.indexOf(_InvCol.code);

  final qtyRaw = qtyIdx >= 0
      ? parseFlexibleAmount(_cell(table, r, qtyIdx))
      : null;
  final priceRaw = priceIdx >= 0
      ? parseFlexibleAmount(_cell(table, r, priceIdx))
      : null;
  final totalRaw = totalIdx >= 0
      ? parseFlexibleAmount(_cell(table, r, totalIdx))
      : null;
  final unit = unitIdx >= 0 ? _cell(table, r, unitIdx).trim() : '';
  final code = codeIdx >= 0 ? _cell(table, r, codeIdx).trim() : '';

  // الكود وحده بلا كمية ولا سعر ولا إجمالي: ليس سطر فاتورة.
  if (qtyRaw == null && priceRaw == null && totalRaw == null) {
    return (null, null);
  }

  double? qty = qtyRaw;
  String? warning;

  // اشتقاق الكمية من السعر والإجمالي (جدول «الصنف | السعر | الإجمالي»).
  if (qty == null && priceRaw != null && priceRaw > 0 && totalRaw != null) {
    qty = _round2(totalRaw / priceRaw);
    if ((qty - qty.roundToDouble()).abs() > 0.01) {
      warning =
          'السطر «$name»: الكمية اشتُقت من الإجمالي÷السعر '
          'وجاءت غير صحيحة (${_fmt(qty)}) — تحقق منها.';
    }
  }

  // الكمية إلزامية موجبة.
  if (qty == null || qty <= 0) {
    return (
      null,
      'السطر «$name»: كمية غير صالحة '
          '${qtyIdx >= 0 && _cell(table, r, qtyIdx).trim().isNotEmpty ? '«${_cell(table, r, qtyIdx).trim()}»' : 'مفقودة ولا تُشتق من السعر والإجمالي'} '
          '— تُجوهِل السطر.',
    );
  }

  // السعر: المذكور، وإلا الإجمالي÷الكمية.
  double? price = priceRaw;
  if (price == null && totalRaw != null) {
    price = _round2(totalRaw / qty);
  }
  // إجمالي السطر: المذكور، وإلا الكمية×السعر.
  double? lineTotal = totalRaw;
  if (lineTotal == null && price != null) lineTotal = _round2(qty * price);

  // توافق إجمالي السطر مع الكمية×السعر.
  if (totalRaw != null && price != null) {
    final expected = _round2(qty * price);
    final tol = [0.05, expected * 0.005].reduce((a, b) => a > b ? a : b);
    if ((totalRaw - expected).abs() > tol) {
      warning =
          'السطر «$name»: الإجمالي ${_fmt(totalRaw)} لا يطابق '
          'الكمية×السعر ${_fmt(expected)} — اعتُمد المذكور.';
    }
  }
  if (price != null && price < 0) {
    return (null, 'السطر «$name»: سعر سالب ${_fmt(price)} — تُجوهِل السطر.');
  }

  final displayName = code.isNotEmpty ? '$name ($code)' : name;

  return (
    FileInvoiceLine(
      raw: raw,
      name: displayName,
      quantity: qty,
      unitPrice: price,
      unit: unit,
      lineTotal: lineTotal,
      warning: warning,
    ),
    null,
  );
}

/// قراءة تاريخ مرن إلى ISO (yyyy-MM-dd): يدعم 2026-05-01 و01/05/2026
/// و2026.05.01 والأرقام العربية-الهندية.
String parseFlexibleDate(String input) {
  final s = normalizeDigits(input).trim();
  final m = RegExp(
    r'(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})|(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})',
  ).firstMatch(s);
  if (m == null) return '';
  if (m.group(1) != null) {
    return _iso(
      int.parse(m.group(1)!),
      int.parse(m.group(2)!),
      int.parse(m.group(3)!),
    );
  }
  return _iso(
    int.parse(m.group(6)!),
    int.parse(m.group(5)!),
    int.parse(m.group(4)!),
  );
}

String _iso(int y, int mo, int d) {
  if (y < 1990 || y > 2100) return '';
  if (mo < 1 || mo > 12) return '';
  if (d < 1 || d > 31) return '';
  final mm = mo.toString().padLeft(2, '0');
  final dd = d.toString().padLeft(2, '0');
  return '$y-$mm-$dd';
}
