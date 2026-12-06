/// محرك الاستيراد الذكي (نقي دون Flutter) — v0.2.0.
///
/// يقرأ جداول البيانات من عدة صيغ (Excel عبر [XlsxReader]، CSV/TSV،
/// JSON، سطور نصية من PDF أو OCR) ثم:
/// 1. يكتشف ترويسة الأعمدة ويطابقها بأسماء الحقول عربية/إنجليزية.
/// 2. يوازن الأرقام المرنة (أرقام عربية، فواصل آلاف، عملات).
/// 3. يتحقق من كل سطر (اسم مطلوب، أرقام سالبة، تكرارات داخل الملف).
/// 4. يبني سجلات [CatalogItemRecord] أو [CustomerRecord] جاهزة للحفظ.
///
/// لا شيء من هذا يلمس الإنترنت — القراءة كلها محلية على الجهاز.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart' as arc;
import 'package:xml/xml.dart' as xml;

import '../models/catalog_item.dart';
import '../models/customer.dart';

/// مصدر بيانات الاستيراد.
enum ImportSource {
  /// ملف Excel (xlsx).
  xlsx,

  /// ملف CSV/TSV أو نص جدولي.
  csv,

  /// ملف JSON منظم.
  json,

  /// ملف PDF (استخراج نص تقريبي).
  pdf,

  /// ملف Word (docx) — جداول أو نص فقرات.
  word,

  /// صورة (تُقرأ عبر OCR على الجهاز قبل الوصول هنا).
  image,

  /// نص خام.
  text,
}

/// الاسم المعروض للمصدر.
String sourceLabel(ImportSource s) {
  switch (s) {
    case ImportSource.xlsx:
      return 'Excel (xlsx)';
    case ImportSource.csv:
      return 'CSV / TSV';
    case ImportSource.json:
      return 'JSON';
    case ImportSource.pdf:
      return 'PDF';
    case ImportSource.word:
      return 'Word (docx)';
    case ImportSource.image:
      return 'صورة (OCR)';
    case ImportSource.text:
      return 'نص';
  }
}

/// هدف الاستيراد في قاعدة البيانات.
enum ImportTarget { items, customers, invoice, auto }

/// جدول مستورد: ترويسة + صفوف نصية موحدة.
class ImportTable {
  ImportTable({required this.headers, required this.rows});

  /// الترويسة (قد تكون أسماء حقيقية من الملف أو 'عمود 1' افتراضية).
  final List<String> headers;

  /// الصفوف نصياً كما في الملف (بعد إزالة الفراغات الطرفية).
  final List<List<String>> rows;

  int get colCount => headers.isEmpty ? 0 : headers.length;

  /// عرض صف معين آمناً (الصفوف قد تقصر عن الترويسة).
  int rowWidth(int r) => r >= 0 && r < rows.length ? rows[r].length : 0;

  bool get isEmpty => rows.isEmpty;

  /// هل الترويسة مُكتشفة فعلاً من الملف (لا افتراضية)؟
  bool headerDetected = false;

  /// جدول من سطر واحد لكل عنصر (سطور نصية/PDF/OCR).
  factory ImportTable.fromLines(List<String> lines) {
    return ImportTable(
      headers: const ['النص'],
      rows: [
        for (final l in lines) [l],
      ],
    )..headerDetected = false;
  }
}

/// نتيجة تحليل ملف كامل قبل التحقق.
class ImportAnalysis {
  const ImportAnalysis({
    required this.source,
    required this.table,
    this.warning,
    this.notes = const [],
  });

  final ImportSource source;
  final ImportTable table;

  /// تحذير قابل للعرض للمستخدم (مثلاً: قراءة PDF تقريبية).
  final String? warning;

  /// ملاحظات تقنية إضافية.
  final List<String> notes;

  bool get hasRows => table.rows.isNotEmpty;
}

// ---------------------------------------------------------------------------
// ترميز Windows-1256 (CSV العربي القديم من Excel بحفظ ANSI).
// ---------------------------------------------------------------------------

const List<int> _cp1256 = [
  0,
  1,
  2,
  3,
  4,
  5,
  6,
  7,
  8,
  9,
  10,
  11,
  12,
  13,
  14,
  15,
  16,
  17,
  18,
  19,
  20,
  21,
  22,
  23,
  24,
  25,
  26,
  27,
  28,
  29,
  30,
  31,
  32,
  33,
  34,
  35,
  36,
  37,
  38,
  39,
  40,
  41,
  42,
  43,
  44,
  45,
  46,
  47,
  48,
  49,
  50,
  51,
  52,
  53,
  54,
  55,
  56,
  57,
  58,
  59,
  60,
  61,
  62,
  63,
  64,
  65,
  66,
  67,
  68,
  69,
  70,
  71,
  72,
  73,
  74,
  75,
  76,
  77,
  78,
  79,
  80,
  81,
  82,
  83,
  84,
  85,
  86,
  87,
  88,
  89,
  90,
  91,
  92,
  93,
  94,
  95,
  96,
  97,
  98,
  99,
  100,
  101,
  102,
  103,
  104,
  105,
  106,
  107,
  108,
  109,
  110,
  111,
  112,
  113,
  114,
  115,
  116,
  117,
  118,
  119,
  120,
  121,
  122,
  123,
  124,
  125,
  126,
  127,
  8364,
  1662,
  8218,
  402,
  8222,
  8230,
  8224,
  8225,
  710,
  8240,
  1657,
  8249,
  338,
  1670,
  1688,
  1672,
  1711,
  8216,
  8217,
  8220,
  8221,
  8226,
  8211,
  8212,
  1705,
  8482,
  1681,
  8250,
  339,
  8204,
  8205,
  1722,
  160,
  1548,
  162,
  163,
  164,
  165,
  166,
  167,
  168,
  169,
  1726,
  171,
  172,
  173,
  174,
  175,
  176,
  177,
  178,
  179,
  180,
  181,
  182,
  183,
  184,
  185,
  1563,
  187,
  188,
  189,
  190,
  1567,
  1729,
  1569,
  1570,
  1571,
  1572,
  1573,
  1574,
  1575,
  1576,
  1577,
  1578,
  1579,
  1580,
  1581,
  1582,
  1583,
  1584,
  1585,
  1586,
  1587,
  1588,
  1589,
  1590,
  215,
  1591,
  1592,
  1593,
  1594,
  1600,
  1601,
  1602,
  1603,
  224,
  1604,
  226,
  1605,
  1606,
  1607,
  1608,
  231,
  232,
  233,
  234,
  235,
  1609,
  1610,
  238,
  239,
  1611,
  1612,
  1613,
  1614,
  244,
  1615,
  1616,
  247,
  1617,
  249,
  1618,
  251,
  252,
  8206,
  8207,
  1746,
];

/// فك بايتات Windows-1256 إلى نص.
String decodeCp1256(List<int> bytes) {
  final buffer = StringBuffer();
  for (final b in bytes) {
    buffer.writeCharCode(b >= 0 && b < _cp1256.length ? _cp1256[b] : b);
  }
  return buffer.toString();
}

/// عدد الأحرف العربية في النص.
int arabicCharCount(String s) {
  var count = 0;
  for (final rune in s.runes) {
    if (rune >= 0x0600 && rune <= 0x06FF) count++;
  }
  return count;
}

/// فك ذكي للترميز: يجرّب UTF-8 أولاً (ومع BOM)، وإلا Windows-1256.
String decodeSmart(List<int> bytes) {
  if (bytes.isEmpty) return '';
  // BOMs الصريحة.
  if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
    return decodeUtf16Le(bytes.sublist(2));
  }
  if (bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF) {
    return utf8.decode(bytes.sublist(3), allowMalformed: true);
  }
  // UTF-8 صالح؟ (دون تشويه).
  try {
    final s = utf8.decode(bytes); // يرمي عند البايتات غير الصالحة.
    return s;
  } on FormatException {
    // متابعة إلى cp1256.
  }
  final cp = decodeCp1256(bytes);
  // إن كان النص الناتج بلا أي عربية وكل الأحرف عادية، فهو غالباً لاتيني.
  return cp;
}

/// فك UTF-16 LE يدوياً (لملفات CSV المصدَّرة من أدوات عربية أحياناً).
String decodeUtf16Le(List<int> bytes) {
  final buffer = StringBuffer();
  var i = 0;
  while (i + 1 < bytes.length) {
    buffer.writeCharCode(bytes[i] | (bytes[i + 1] << 8));
    i += 2;
  }
  return buffer.toString();
}

// ---------------------------------------------------------------------------
// تطبيع عربي وأرقام مرنة.
// ---------------------------------------------------------------------------

/// تنظيف نص عربي للمطابقة: إزالة التشكيل، توحيد الألف والهاء والياء،
/// وإزالة الفواصل والفراغات.
String normalizeArabic(String input) {
  var s = input.toLowerCase().trim();
  // إزالة التشكيل والمد.
  s = s.replaceAll(RegExp(r'[\u064B-\u0652\u0670\u0640]'), '');
  // توحيد الحروف.
  s = s
      .replaceAll('أ', 'ا')
      .replaceAll('إ', 'ا')
      .replaceAll('آ', 'ا')
      .replaceAll('ٱ', 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ي');
  // إزالة كل ما ليس حرفاً أو رقماً.
  s = s.replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
  return s;
}

/// تحويل الأرقام العربية/الفارسية إلى لاتينية.
String normalizeDigits(String input) {
  const map = {
    '٠': '0',
    '١': '1',
    '٢': '2',
    '٣': '3',
    '٤': '4',
    '٥': '5',
    '٦': '6',
    '٧': '7',
    '٨': '8',
    '٩': '9',
    '۰': '0',
    '۱': '1',
    '۲': '2',
    '۳': '3',
    '۴': '4',
    '۵': '5',
    '۶': '6',
    '۷': '7',
    '۸': '8',
    '۹': '9',
  };
  final buffer = StringBuffer();
  for (final ch in input.runes) {
    buffer.write(map[String.fromCharCode(ch)] ?? String.fromCharCode(ch));
  }
  return buffer.toString();
}

/// كلمات العملات والأرقام الزائدة التي تُشوّش قراءة المبالغ.
final RegExp _currencyNoise = RegExp(
  r'(ريال|ر\.?س|﷼|درهم|د\.?إ|جنيه|ج\.?م|دينار|د\.?ك|ليرة|ريال\s?عماني|'
  r'sar|sr|aed|usd|eur|egp|kwd|iqd|try|dzd|mad|tnd|qar|bhd|omr|jod|ils)',
  caseSensitive: false,
);

/// قراءة مبلغ مرن: يقبل «1,250.50» و«1.250,50» و«١٢٥٠» و«250 ريال».
/// يعيد null إن لم يوجد رقم صالح.
double? parseFlexibleAmount(String input) {
  var s = normalizeDigits(input);
  s = s.replaceAll(_currencyNoise, ' ');
  s = s.replaceAll('٫', '.').trim();
  // التقاط أول رقم في النص.
  final m = RegExp(r'-?\d[\d.,\u066B]*').firstMatch(s);
  if (m == null) return null;
  s = m.group(0) ?? '';
  if (s.isEmpty) return null;
  // تسوية الفواصل: آخر فاصل هو العشري.
  final lastComma = s.lastIndexOf(',');
  final lastDot = s.lastIndexOf('.');
  if (lastComma >= 0 && lastDot >= 0) {
    if (lastComma > lastDot) {
      // الصيغة الأوروبية 1.250,50
      s = s.replaceAll('.', '').replaceAll(',', '.');
    } else {
      // الصيغة الغربية 1,250.50
      s = s.replaceAll(',', '');
    }
  } else if (lastComma >= 0) {
    if (RegExp(r',\d{1,2}$').hasMatch(s)) {
      s = s.replaceFirst(',', '.');
    } else {
      s = s.replaceAll(',', '');
    }
  }
  while (s.endsWith(',') || s.endsWith('.')) {
    s = s.substring(0, s.length - 1);
  }
  if (s.isEmpty) return null;
  final v = double.tryParse(s);
  return v != null && v.isFinite ? v : null;
}

// ---------------------------------------------------------------------------
// محلل الجداول المحدودة (CSV/TSV).
// ---------------------------------------------------------------------------

class SmartTableParser {
  SmartTableParser._();

  /// الفواصل المرشحة.
  static const List<String> _delims = [',', ';', '\t', '|'];

  /// اختيار الفاصل الأنسب بأكثر ظهور خارج الاقتباسات.
  static String detectDelimiter(String raw) {
    final sample = raw.split('\n').take(5).join('\n');
    String best = ',';
    var bestCount = -1;
    for (final d in _delims) {
      final count = _countOutsideQuotes(sample, d);
      if (count > bestCount) {
        bestCount = count;
        best = d;
      }
    }
    return bestCount > 0 ? best : ',';
  }

  static int _countOutsideQuotes(String text, String delim) {
    var count = 0;
    var inQuotes = false;
    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (c == '"') {
        inQuotes = !inQuotes;
      } else if (!inQuotes && c == delim) {
        count++;
      }
    }
    return count;
  }

  /// تحليل نص CSV/TSV كامل إلى [ImportTable].
  static ImportTable parseDelimited(String raw, {String? delimiter}) {
    final clean = raw
        .replaceFirst('\uFEFF', '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    final delim = delimiter ?? detectDelimiter(clean);
    final grid = <List<String>>[];
    var cell = StringBuffer();
    var row = <String>[];
    var inQuotes = false;
    var i = 0;
    while (i < clean.length) {
      final c = clean[i];
      if (inQuotes) {
        if (c == '"') {
          if (i + 1 < clean.length && clean[i + 1] == '"') {
            cell.write('"');
            i += 2;
            continue;
          }
          inQuotes = false;
          i++;
          continue;
        }
        cell.write(c);
        i++;
        continue;
      }
      if (c == '"') {
        inQuotes = true;
        i++;
        continue;
      }
      if (c == delim) {
        row.add(cell.toString().trim());
        cell = StringBuffer();
        i++;
        continue;
      }
      if (c == '\n') {
        row.add(cell.toString().trim());
        cell = StringBuffer();
        grid.add(row);
        row = <String>[];
        i++;
        continue;
      }
      cell.write(c);
      i++;
    }
    row.add(cell.toString().trim());
    grid.add(row);
    // إزالة الصفوف الفارغة تماماً.
    final nonEmpty = grid.where((r) => r.any((c) => c.isNotEmpty)).toList();
    if (nonEmpty.isEmpty) {
      return ImportTable(headers: const [], rows: const []);
    }
    // تسوية عرض الأعمدة.
    var width = 0;
    for (final r in nonEmpty) {
      if (r.length > width) width = r.length;
    }
    final fixed = <List<String>>[
      for (final r in nonEmpty)
        [for (var c = 0; c < width; c++) c < r.length ? r[c] : ''],
    ];
    final detected = _looksLikeHeader(fixed.first, fixed);
    return ImportTable(
      headers: detected
          ? fixed.first
          : [for (var i = 0; i < fixed.first.length; i++) 'عمود ${i + 1}'],
      rows: detected ? fixed.sublist(1) : fixed,
    )..headerDetected = detected;
  }

  /// هل يبدو الصف الأول ترويسة؟ (نصوص بدون أرقام وتطابق مع قاموس الحقول).
  static bool _looksLikeHeader(List<String> first, List<List<String>> rows) {
    if (first.isEmpty || rows.isEmpty) return false;
    var textCells = 0;
    for (final c in first) {
      if (c.isEmpty) continue;
      if (parseFlexibleAmount(c) == null) textCells++;
    }
    if (textCells == 0) return false;
    final known = first.any((c) => mapHeaderToField(c) != ImportField.none);
    return known || textCells >= (first.length / 2).ceil();
  }

  /// فك بايتات ملف CSV إلى جدول (ترميز ذكي).
  static ImportTable parseCsvBytes(List<int> bytes) {
    final text = decodeSmart(bytes);
    return parseDelimited(text);
  }
}

// ---------------------------------------------------------------------------
// JSON.
// ---------------------------------------------------------------------------

class SmartJsonParser {
  SmartJsonParser._();

  /// تحليل JSON إلى جدول. يقبل:
  /// - قائمة كائنات: [{"name": "صنف", "price": 10}, ...]
  /// - كائن يحوي قائمة: {"items": [...]} أو {"customers": [...]} أو
  ///   {"data": [...]} أو {"rows": [[...]]}
  /// - جدول مباشر: {"headers": [...], "rows": [[...]]}
  static ImportTable parse(String raw) {
    dynamic data;
    try {
      data = jsonDecode(raw);
    } on FormatException {
      return ImportTable(headers: const [], rows: const []);
    }
    return fromData(data);
  }

  static ImportTable fromData(dynamic data) {
    // جدول مباشر.
    if (data is Map) {
      final h = data['headers'];
      final r = data['rows'];
      if (h is List && r is List) {
        return ImportTable(
          headers: [for (final x in h) '$x'],
          rows: [for (final row in r) _rowFrom(row)],
        )..headerDetected = true;
      }
      // البحث عن أول قائمة قيمة.
      for (final key in const [
        'items',
        'customers',
        'data',
        'records',
        'rows',
        'list',
        'result',
      ]) {
        final v = data[key];
        if (v is List && v.isNotEmpty) {
          return _fromList(v);
        }
      }
      // كائن واحد كصف.
      return _fromList([data]);
    }
    if (data is List) {
      return _fromList(data);
    }
    return ImportTable(headers: const [], rows: const []);
  }

  static List<String> _rowFrom(dynamic row) {
    if (row is List) return [for (final c in row) _cell(c)];
    if (row is Map) {
      // مفتاح/قيمة افتراضية (يُعاد بناؤها لاحقاً في _fromList).
      return [jsonEncode(row)];
    }
    return ['${row ?? ''}'];
  }

  static String _cell(dynamic v) {
    if (v == null) return '';
    return '$v';
  }

  static ImportTable _fromList(List<dynamic> list) {
    // قائمة كائنات → اتحاد المفاتيح كترويسة.
    final objectRows = list.whereType<Map>().toList();
    if (objectRows.isNotEmpty && objectRows.length == list.length) {
      final headers = <String>[];
      for (final m in objectRows) {
        for (final k in m.keys) {
          final ks = '$k';
          if (!headers.contains(ks)) headers.add(ks);
        }
      }
      final rows = <List<String>>[
        for (final m in objectRows) [for (final h in headers) _cell(m[h])],
      ];
      return ImportTable(headers: headers, rows: rows)..headerDetected = true;
    }
    // قائمة صفوف (قوائم أو قيم).
    if (list.isNotEmpty && list.first is List) {
      final rows = [for (final r in list) _rowFrom(r)];
      var width = 0;
      for (final r in rows) {
        if (r.length > width) width = r.length;
      }
      return ImportTable(
        headers: [for (var i = 0; i < width; i++) 'عمود ${i + 1}'],
        rows: [
          for (final r in rows)
            [for (var c = 0; c < width; c++) c < r.length ? r[c] : ''],
        ],
      );
    }
    // قيمة واحدة لكل عنصر → عمود نصي.
    return ImportTable(
      headers: const ['النص'],
      rows: [
        for (final v in list) [_cell(v)],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// تعيين الأعمدة الذكي.
// ---------------------------------------------------------------------------

/// الحقول القياسية المستهدفة.
enum ImportField {
  name,
  code,
  unit,
  price,
  cost,
  qty,
  minStock,
  note,
  phone,
  address,
  taxNumber,
  email,
  none,
}

/// الاسم المعروض للحقل.
String fieldLabel(ImportField f) {
  switch (f) {
    case ImportField.name:
      return 'الاسم/الوصف';
    case ImportField.code:
      return 'الكود';
    case ImportField.unit:
      return 'الوحدة';
    case ImportField.price:
      return 'السعر';
    case ImportField.cost:
      return 'التكلفة';
    case ImportField.qty:
      return 'الكمية';
    case ImportField.minStock:
      return 'الحد الأدنى';
    case ImportField.note:
      return 'ملاحظات';
    case ImportField.phone:
      return 'الهاتف';
    case ImportField.address:
      return 'العنوان';
    case ImportField.taxNumber:
      return 'الرقم الضريبي';
    case ImportField.email:
      return 'البريد';
    case ImportField.none:
      return 'غير مستخدم';
  }
}

/// كلمات مفتاحية لكل حقل (نصوص مطبعة بعد التطبيع العربي).
const Map<ImportField, List<String>> _fieldKeywords = {
  ImportField.name: [
    'اسمالصنف',
    'اسمالمنتج',
    'وصفالصنف',
    'اسمالبضاعة',
    'اسمالسلعة',
    'اسم الصنف',
    'الصنف',
    'الاسم',
    'الاسم/الوصف',
    'اسم',
    'الوصف',
    'المنتج',
    'منتج',
    'البضاعة',
    'السلعة',
    'item',
    'itemname',
    'name',
    'description',
    'product',
    'article',
    'designation',
    'label',
    'title',
    'اسمالعميل',
    'العميل',
    'عميل',
    'customer',
    'client',
    'customername',
    'clientname',
  ],
  ImportField.code: [
    'كودالصنف',
    'كودالمنتج',
    'رقمالصنف',
    'رقمالمنتج',
    'كودالباركود',
    'الكود',
    'كود',
    'رقمالصنف',
    'رقمالصنف',
    'الرقم',
    'رقم',
    'باركود',
    'code',
    'sku',
    'barcode',
    'ean',
    'id',
    'ref',
    'reference',
    'articlecode',
  ],
  ImportField.unit: ['الوحدة', 'وحدة', 'وحدةالقياس', 'unit', 'uom', 'measure'],
  ImportField.price: [
    'السعر',
    'سعر',
    'سعرالبيع',
    'السعرالافتراضي',
    'سعرالوحدة',
    'price',
    'unitprice',
    'saleprice',
    'sellingprice',
    'prix',
  ],
  ImportField.cost: [
    'سعرالشراء',
    'تكلفةالشراء',
    'التكلفةالشرائية',
    'سعرشراءالصنف',
    'التكلفة',
    'تكلفة',
    'التكلفةالشرائية',
    'سعرالشراء',
    'تكلفةالشراء',
    'cost',
    'purchaseprice',
    'buyprice',
    'costprice',
  ],
  ImportField.qty: [
    'الكمية',
    'كمية',
    'العدد',
    'عدد',
    'qty',
    'quantity',
    'stock',
    'instock',
    'amount',
  ],
  ImportField.minStock: [
    'الحدالادنى',
    'حدالادنى',
    'حداعادةالطلب',
    'الحدالادنىللطلب',
    'min',
    'minstock',
    'reorder',
    'reorderpoint',
    'minimum',
  ],
  ImportField.note: [
    'ملاحظة',
    'ملاحظات',
    'الملاحظات',
    'note',
    'notes',
    'remarks',
    'comment',
    'description2',
  ],
  ImportField.phone: [
    'رقمالهاتف',
    'رقمالجوال',
    'رقمالموبايل',
    'هاتفالعميل',
    'الهاتف',
    'هاتف',
    'الجوال',
    'جوال',
    'الموبايل',
    'موبايل',
    'واتساب',
    'phone',
    'mobile',
    'tel',
    'telephone',
    'whatsapp',
    'cell',
  ],
  ImportField.address: [
    'العنوان',
    'عنوان',
    'الموقع',
    'address',
    'location',
    'city',
    'المدينة',
  ],
  ImportField.taxNumber: [
    'الرقمالضريبي',
    'رقمالضريبي',
    'الضريبي',
    'الرقمالجبائي',
    'tax',
    'taxnumber',
    'vatnumber',
    'vat',
    'tin',
    'nif',
    'nip',
  ],
  ImportField.email: [
    'البريد',
    'الايميل',
    'الإيميل',
    'البريدالالكتروني',
    'email',
    'mail',
    'emailaddress',
  ],
};

/// مطابقة اسم عمود واحد إلى حقل (نقية قابلة للاختبار).
ImportField mapHeaderToField(String header) {
  final n = normalizeArabic(header);
  if (n.isEmpty) return ImportField.none;
  // تطابق تام أولاً.
  for (final entry in _fieldKeywords.entries) {
    for (final kw in entry.value) {
      if (normalizeArabic(kw) == n) return entry.key;
    }
  }
  // احتواء (الكلمة المفتاحية جزء من الاسم أو العكس).
  ImportField best = ImportField.none;
  var bestScore = 0;
  for (final entry in _fieldKeywords.entries) {
    for (final kw in entry.value) {
      final kn = normalizeArabic(kw);
      if (kn.length < 3) continue;
      if (n.contains(kn) || kn.contains(n)) {
        // أطول تطابق يحسم (سعرالشراء تكلفة لا سعر).
        if (kn.length > bestScore) {
          bestScore = kn.length;
          best = entry.key;
        }
      }
    }
  }
  return best;
}

/// نتيجة تعيين أعمدة الجدول إلى الحقول.
class ColumnMapping {
  const ColumnMapping({
    required this.fields,
    required this.hasHeader,
    this.nameIndex = -1,
    this.confidence = 0,
  });

  /// حقل لكل عمود (none = غير مستخدم).
  final List<ImportField> fields;

  /// هل الصف الأول ترويسة حقيقية؟
  final bool hasHeader;

  /// عمود الاسم (أساسي للاستيراد).
  final int nameIndex;

  /// ثقة التعيين 0..1.
  final double confidence;
}

/// محرك التعيين الذكي: يكتشف الترويسة ويعين الأعمدة، مع احتياط
/// ذكي عند غياب الترويسة (تحليل أنماط القيم).
ColumnMapping buildColumnMapping(ImportTable table, ImportTarget target) {
  final cols = table.colCount;
  if (cols == 0 || table.rows.isEmpty) {
    return const ColumnMapping(fields: [], hasHeader: false);
  }
  final headers = table.headers;
  var hasHeader = table.headerDetected;
  var fields = [for (var i = 0; i < cols; i++) ImportField.none];

  if (hasHeader) {
    fields = [for (final h in headers) mapHeaderToField(h)];
  }

  // اسم واحد على الأقل مطلوب.
  var nameIdx = fields.indexOf(ImportField.name);
  // اكتشاف بالأنماط عند غياب ترويسة واضحة.
  if (nameIdx < 0) {
    final guess = _guessByNamePattern(table);
    if (guess != null) {
      nameIdx = guess;
      if (!hasHeader) {
        fields[nameIdx] = ImportField.name;
        hasHeader = false;
      } else {
        fields[nameIdx] = ImportField.name;
      }
    }
  }

  // عند عدم اكتشاف ترويسة لكن وجود أعمدة رقمية: خصص سعر/كمية
  // بالنمط (أول عمود عشري كثير = سعر، الأعداد الصغيرة = كمية).
  if (!hasHeader) {
    _assignNumericRoles(table, fields);
  }

  // ثقة التعيين.
  var mapped = 0;
  for (final f in fields) {
    if (f != ImportField.none) mapped++;
  }
  final confidence = cols == 0 ? 0.0 : (mapped / cols).clamp(0.0, 1.0);

  return ColumnMapping(
    fields: fields,
    hasHeader: hasHeader,
    nameIndex: nameIdx,
    confidence: confidence,
  );
}

/// تخمين عمود الاسم: العمود النصي الأكثر امتلاءً في الصفوف.
int? _guessByNamePattern(ImportTable table) {
  final cols = table.colCount;
  var bestIdx = -1;
  var bestFilled = 0;
  for (var c = 0; c < cols; c++) {
    var filled = 0;
    var numeric = 0;
    for (final row in table.rows.take(30)) {
      final v = c < row.length ? row[c] : '';
      if (v.isEmpty) continue;
      if (parseFlexibleAmount(v) != null) {
        numeric++;
      } else {
        filled++;
      }
    }
    // عمود نصي صافٍ بامتلاء جيد.
    if (numeric == 0 && filled > bestFilled) {
      bestFilled = filled;
      bestIdx = c;
    }
  }
  return bestIdx >= 0 && bestFilled > 0 ? bestIdx : null;
}

/// تخصيص أدوار الأعمدة الرقمية عند غياب ترويسة:
/// أي عمود يحوي كسوراً = سعر، وأول عمود أعداد صحيحة صغيرة = كمية.
void _assignNumericRoles(ImportTable table, List<ImportField> fields) {
  final cols = fields.length;
  var qtyAssigned = false;
  // المرحلة 1: عمود فيه كسور عشرية = سعر.
  for (var c = 0; c < cols; c++) {
    if (fields[c] != ImportField.none) continue;
    var decimals = 0;
    var total = 0;
    for (final row in table.rows.take(30)) {
      final v = c < row.length ? row[c] : '';
      if (v.isEmpty) continue;
      final n = parseFlexibleAmount(v);
      if (n == null) continue;
      total++;
      if (n != n.roundToDouble()) decimals++;
    }
    if (total >= 2 && decimals > 0) {
      fields[c] = ImportField.price;
      break;
    }
  }
  // المرحلة 2: أول عمود أعداد صحيحة صغيرة = كمية.
  for (var c = 0; c < cols; c++) {
    if (fields[c] != ImportField.none) continue;
    var total = 0;
    var allInts = true;
    for (final row in table.rows.take(30)) {
      final v = c < row.length ? row[c] : '';
      if (v.isEmpty) continue;
      final n = parseFlexibleAmount(v);
      if (n == null) continue;
      total++;
      if (!(n == n.roundToDouble() && n.abs() < 10000)) {
        allInts = false;
      }
    }
    if (total >= 2 && allInts && !qtyAssigned) {
      fields[c] = ImportField.qty;
      qtyAssigned = true;
    }
  }
}

// ---------------------------------------------------------------------------
// التحقق من الصفوف وبناء السجلات.
// ---------------------------------------------------------------------------

/// خطورة مشكلة سطر.
enum RowSeverity { ok, warning, error }

/// مشكلة في سطر مستورد.
class RowIssue {
  const RowIssue(this.message, this.severity);

  final String message;
  final RowSeverity severity;
}

/// صف تم التحقق منه وجاهز للاستيراد.
class ValidatedRow {
  ValidatedRow({
    required this.index,
    required this.cells,
    required this.values,
    this.issues = const [],
    this.duplicateOf = '',
  });

  /// رقم الصف في الملف (0 = أول صف بعد الترويسة).
  final int index;

  final List<String> cells;

  /// القيم المحللة حسب الحقل.
  final Map<ImportField, Object?> values;

  final List<RowIssue> issues;

  /// اسم سجل موجود مطابق (فقط عند التكرار مع البيانات الحالية).
  final String duplicateOf;

  RowSeverity get severity {
    if (issues.any((i) => i.severity == RowSeverity.error)) {
      return RowSeverity.error;
    }
    if (issues.isNotEmpty || duplicateOf.isNotEmpty) {
      return RowSeverity.warning;
    }
    return RowSeverity.ok;
  }

  bool get isImportable => severity != RowSeverity.error;
}

/// خيارات الاستيراد.
class ImportOptions {
  const ImportOptions({
    this.skipDuplicates = true,
    this.updateExistingPrices = true,
    this.importDuplicatesToo = false,
  });

  /// تخطي المكرر مع بيانات موجودة.
  final bool skipDuplicates;

  /// تحديث الأسعار الموجودة بدل تجاهلها.
  final bool updateExistingPrices;

  /// استيراد المكرر داخل الملف أيضاً (لا يحبذا).
  final bool importDuplicatesToo;
}

/// نتيجة جاهزية الاستيراد لهدف معين.
class ImportPreparation {
  const ImportPreparation({
    required this.target,
    required this.rows,
    required this.mapping,
    required this.uniqueKeys,
  });

  final ImportTarget target;
  final List<ValidatedRow> rows;

  final ColumnMapping mapping;

  /// المفاتيح الفريدة الموجودة (لضبط تكرارات الملف الداخلي).
  final Set<String> uniqueKeys;

  int get okCount => rows.where((r) => r.isImportable).length;
  int get duplicateCount => rows.where((r) => r.duplicateOf.isNotEmpty).length;
  int get errorCount =>
      rows.where((r) => r.severity == RowSeverity.error).length;
}

/// تحضير الاستيراد: بناء الصفوف المتحقق منها لهدف معين.
ImportPreparation prepareImport({
  required ImportTable table,
  required ColumnMapping mapping,
  required ImportTarget target,
  required ImportOptions options,
  required Set<String> existingKeys,
}) {
  final effectiveTarget = resolveTarget(target, mapping);
  final rows = <ValidatedRow>[];
  final seenKeys = <String>{};
  for (var i = 0; i < table.rows.length; i++) {
    final cells = table.rows[i];
    final values = <ImportField, Object?>{};
    final issues = <RowIssue>[];

    for (var c = 0; c < mapping.fields.length && c < cells.length; c++) {
      final f = mapping.fields[c];
      final raw = cells[c];
      if (f == ImportField.none || raw.isEmpty) continue;
      switch (f) {
        case ImportField.price:
        case ImportField.cost:
        case ImportField.qty:
        case ImportField.minStock:
          final n = parseFlexibleAmount(raw);
          if (n == null) {
            issues.add(
              RowIssue(
                'قيمة غير رقمية في «${fieldLabel(f)}»: $raw',
                RowSeverity.warning,
              ),
            );
          } else if (n < 0) {
            issues.add(
              RowIssue(
                'قيمة سالبة في «${fieldLabel(f)}»: $raw',
                RowSeverity.warning,
              ),
            );
          } else {
            values[f] = n;
          }
          break;
        case ImportField.name:
          values[f] = raw;
          break;
        default:
          values[f] = raw;
      }
    }

    // الاسم إلزامي.
    final name = '${values[ImportField.name] ?? ''}'.trim();
    if (name.isEmpty) {
      issues.insert(0, RowIssue('اسم فارغ — الصف مُهمَل', RowSeverity.error));
    }

    // مفاتيح التكرار.
    var dupOf = '';
    if (name.isNotEmpty) {
      final key = normalizeArabic(name);
      final code = '${values[ImportField.code] ?? ''}'.trim();
      // تكرار داخل الملف.
      if (seenKeys.contains(key) ||
          (code.isNotEmpty && seenKeys.contains('c:$code'))) {
        if (!options.importDuplicatesToo) {
          dupOf = 'مكرر داخل الملف';
          issues.add(RowIssue('تكرار داخل الملف: $name', RowSeverity.warning));
        }
      }
      seenKeys.add(key);
      if (code.isNotEmpty) seenKeys.add('c:$code');
      // تكرار مع البيانات الحالية.
      if (dupOf.isEmpty && existingKeys.contains(key)) {
        dupOf = 'موجود في القاعدة';
        issues.add(RowIssue('موجود مسبقاً: $name', RowSeverity.warning));
      }
    }

    rows.add(
      ValidatedRow(
        index: i,
        cells: cells,
        values: values,
        issues: issues,
        duplicateOf: dupOf,
      ),
    );
  }
  return ImportPreparation(
    target: effectiveTarget,
    rows: rows,
    mapping: mapping,
    uniqueKeys: existingKeys,
  );
}

/// هدف فعلي: تفسير «تلقائي» من التعيين (حقول تواصل → عملاء).
ImportTarget resolveTarget(ImportTarget requested, ColumnMapping mapping) {
  if (requested != ImportTarget.auto) return requested;
  final contactFields = [
    ImportField.phone,
    ImportField.address,
    ImportField.taxNumber,
    ImportField.email,
  ];
  var hits = 0;
  for (final f in mapping.fields) {
    if (contactFields.contains(f)) hits++;
  }
  return hits >= 2 ? ImportTarget.customers : ImportTarget.items;
}

/// بناء سجل صنف من صف متحقق.
CatalogItemRecord buildCatalogItem(ValidatedRow row) {
  final v = row.values;
  return CatalogItemRecord(
    key: 't:${'${v[ImportField.name] ?? ''}'.toLowerCase()}',
    name: '${v[ImportField.name] ?? ''}',
    code: '${v[ImportField.code] ?? ''}',
    unit: '${v[ImportField.unit] ?? ''}',
    defaultPrice: v[ImportField.price] as double?,
    note: '${v[ImportField.note] ?? ''}',
    minStock: (v[ImportField.minStock] as double?) ?? 0,
    barcode: '',
  );
}

/// بناء سجل عميل من صف متحقق.
CustomerRecord buildCustomer(ValidatedRow row) {
  final v = row.values;
  return CustomerRecord(
    name: '${v[ImportField.name] ?? ''}',
    phone: '${v[ImportField.phone] ?? ''}',
    address: '${v[ImportField.address] ?? ''}',
    note: '${v[ImportField.note] ?? ''}',
    taxNumber: '${v[ImportField.taxNumber] ?? ''}',
  );
}

/// مفاتيح أصناف موجودة (لتقاطع التكرار).
Set<String> existingItemKeys(List<CatalogItemRecord> items) {
  return {
    for (final it in items)
      if (it.name.trim().isNotEmpty) normalizeArabic(it.name),
  };
}

/// مفاتيح عملاء موجودين.
Set<String> existingCustomerKeys(List<CustomerRecord> customers) {
  return {
    for (final c in customers)
      if (c.name.trim().isNotEmpty) normalizeArabic(c.name),
  };
}

// ---------------------------------------------------------------------------
// نقطة الدخول الموحدة.
// ---------------------------------------------------------------------------

/// كشف صيغة الملف من الاسم والمحتوى.
ImportSource detectSource(String fileName, Uint8List bytes) {
  final lower = fileName.toLowerCase();
  if (lower.endsWith('.xlsx')) return ImportSource.xlsx;
  if (lower.endsWith('.csv') ||
      lower.endsWith('.tsv') ||
      lower.endsWith('.txt')) {
    return ImportSource.csv;
  }
  if (lower.endsWith('.json')) return ImportSource.json;
  if (lower.endsWith('.pdf')) return ImportSource.pdf;
  if (lower.endsWith('.docx')) return ImportSource.word;
  if (lower.endsWith('.jpg') ||
      lower.endsWith('.jpeg') ||
      lower.endsWith('.png') ||
      lower.endsWith('.webp')) {
    return ImportSource.image;
  }
  // محاولة بالمحتوى.
  if (bytes.length >= 4 &&
      bytes[0] == 0x50 &&
      bytes[1] == 0x4B &&
      bytes[2] == 0x03 &&
      bytes[3] == 0x04) {
    // ZIP: xlsx أو docx — نميّز بوجود word/document.xml.
    try {
      final archive = arc.ZipDecoder().decodeBytes(bytes);
      for (final f in archive.files) {
        final n = f.name.toLowerCase();
        if (n.startsWith('word/')) return ImportSource.word;
        if (n.startsWith('xl/')) return ImportSource.xlsx;
      }
    } catch (_) {
      // أرشيف تالف: نُكمل بالافتراض xlsx لتظهر رسالة الخطأ الواضحة.
    }
    return ImportSource.xlsx;
  }
  if (bytes.length >= 4 &&
      bytes[0] == 0x25 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x44 &&
      bytes[3] == 0x46) {
    return ImportSource.pdf;
  }
  return ImportSource.csv;
}

// ---------------------------------------------------------------------------
// قارئ Excel (xlsx): ZIP يحوي XML — قراءة نقية عبر archive+xml.
// ---------------------------------------------------------------------------

/// قارئ xlsx نقي: يستخرج ورقة العمل الأولى إلى [ImportTable].
/// يدعم الخلايا المشتركة (sharedStrings) والنصوص المضمّنة والأرقام.
class XlsxReader {
  XlsxReader._();

  static ImportTable parse(Uint8List bytes) {
    final archive = arc.ZipDecoder().decodeBytes(bytes);
    // السلاسل المشتركة.
    final shared = <String>[];
    final sharedFile = _findFile(archive, 'xl/sharedStrings.xml');
    if (sharedFile != null) {
      final doc = xml.XmlDocument.parse(
        utf8.decode(sharedFile.content as List<int>, allowMalformed: true),
      );
      for (final si in doc.findAllElements('si')) {
        final parts = <String>[];
        for (final t in si.findAllElements('t')) {
          parts.add(t.innerText);
        }
        shared.add(parts.join());
      }
    }
    // ورقة العمل الأولى (ترتيب workbook ثم احتياط).
    final sheetFile = _firstSheetFile(archive);
    if (sheetFile == null) {
      throw const FormatException('لا ورقة عمل في ملف xlsx');
    }
    final doc = xml.XmlDocument.parse(
      utf8.decode(sheetFile.content as List<int>, allowMalformed: true),
    );
    final grid = <List<String>>[];
    for (final row in doc.findAllElements('row')) {
      final cells = <int, String>{};
      var maxCol = -1;
      for (final c in row.findAllElements('c')) {
        final ref = c.getAttribute('r') ?? '';
        final col = _columnIndexOf(ref);
        if (col < 0) continue;
        final t = c.getAttribute('t');
        String value = '';
        if (t == 's') {
          // مؤشر سلسلة مشتركة.
          final v = c.findElements('v').firstOrNull;
          final idx = int.tryParse(v?.innerText ?? '');
          if (idx != null && idx >= 0 && idx < shared.length) {
            value = shared[idx];
          }
        } else if (t == 'inlineStr') {
          final parts = <String>[];
          for (final el in c.findElements('is')) {
            for (final tt in el.findAllElements('t')) {
              parts.add(tt.innerText);
            }
          }
          value = parts.join();
        } else {
          final v = c.findElements('v').firstOrNull;
          value = v?.innerText ?? '';
        }
        cells[col] = value.trim();
        if (col > maxCol) maxCol = col;
      }
      if (maxCol < 0 || cells.values.every((v) => v.isEmpty)) continue;
      grid.add([for (var i = 0; i <= maxCol; i++) cells[i] ?? '']);
    }
    if (grid.isEmpty) {
      return ImportTable(headers: const [], rows: const []);
    }
    final detected = SmartTableParser._looksLikeHeader(grid.first, grid);
    return ImportTable(
      headers: detected
          ? grid.first
          : [for (var i = 0; i < grid.first.length; i++) 'عمود ${i + 1}'],
      rows: detected ? grid.sublist(1) : grid,
    )..headerDetected = detected;
  }

  static arc.ArchiveFile? _findFile(arc.Archive archive, String path) {
    for (final f in archive.files) {
      final name = f.name.toLowerCase();
      if (name == path.toLowerCase()) return f;
    }
    return null;
  }

  /// أول ورقة عمل وفق ترتيب workbook.xml، وإلا أول ملف sheetN.xml.
  static arc.ArchiveFile? _firstSheetFile(arc.Archive archive) {
    try {
      final wb = _findFile(archive, 'xl/workbook.xml');
      final rels = _findFile(archive, 'xl/_rels/workbook.xml.rels');
      if (wb != null && rels != null) {
        final wbDoc = xml.XmlDocument.parse(
          utf8.decode(wb.content as List<int>, allowMalformed: true),
        );
        final relsDoc = xml.XmlDocument.parse(
          utf8.decode(rels.content as List<int>, allowMalformed: true),
        );
        final relTargets = <String, String>{};
        for (final rel in relsDoc.findAllElements('Relationship')) {
          final id = rel.getAttribute('Id') ?? '';
          final target = rel.getAttribute('Target') ?? '';
          if (id.isNotEmpty && target.isNotEmpty) {
            relTargets[id] = target;
          }
        }
        for (final sheet in wbDoc.findAllElements('sheet')) {
          var rid = sheet.getAttribute('r:id') ?? '';
          if (rid.isEmpty) {
            for (final a in sheet.attributes) {
              if (a.name.local == 'id' &&
                  (a.name.namespaceUri ?? '').contains('relationships')) {
                rid = a.value;
                break;
              }
            }
          }
          final target = relTargets[rid];
          if (target == null) continue;
          var path = target.startsWith('/')
              ? target.substring(1)
              : 'xl/$target';
          final f = _findFile(archive, path);
          if (f != null) return f;
        }
      }
    } catch (_) {
      // احتياط بالترتيب الطبيعي.
    }
    for (final f in archive.files) {
      if (RegExp(
        r'^xl/worksheets/sheet\d+\.xml$',
        caseSensitive: false,
      ).hasMatch(f.name)) {
        return f;
      }
    }
    return null;
  }

  /// تحويل مرجع خلية «AB3» إلى فهرس عمود 0-الأساس.
  static int _columnIndexOf(String ref) {
    if (ref.isEmpty) return -1;
    var col = 0;
    for (var i = 0; i < ref.length; i++) {
      final c = ref.codeUnitAt(i);
      if (c >= 0x41 && c <= 0x5A) {
        col = col * 26 + (c - 0x40);
      } else if (c >= 0x61 && c <= 0x7A) {
        col = col * 26 + (c - 0x60);
      } else {
        return col > 0 ? col - 1 : -1;
      }
    }
    return col > 0 ? col - 1 : -1;
  }
}

/// قارئ Word (docx): ZIP يحوي word/document.xml — قراءة نقية عبر archive+xml.
///
/// الاستراتيجية:
/// 1. أول جدول في المستند (w:tbl) يُحوّل إلى [ImportTable] مباشرة.
/// 2. بلا جدول: فقرات المستند تُصبح أسطراً تمر على [ImportTable.fromLines]
///    (نفس مسار PDF النصي) فيلتقط الجداول النصية البسيطة.
/// 3. إذا كان المستند يحوي جداول بعد فقرات عنوان، تُعطى الأولوية للجدول
///    لأن بيانات الأصناف/العملاء جداولية بطبيعتها.
class DocxReader {
  DocxReader._();

  static ImportTable parse(Uint8List bytes) {
    final archive = arc.ZipDecoder().decodeBytes(bytes);
    final docFiles = archive.files.where(
      (f) => f.name.toLowerCase() == 'word/document.xml',
    );
    if (docFiles.isEmpty) {
      throw const FormatException('لا مستند Word في الملف (word/document.xml)');
    }
    final docFile = docFiles.first;
    final doc = xml.XmlDocument.parse(
      utf8.decode(docFile.content as List<int>, allowMalformed: true),
    );
    // عناصر docx تحمل بادئة w: — نطابق بالاسم المحلي بغض النظر عن البادئة.
    Iterable<xml.XmlElement> byLocal(xml.XmlNode node, String local) => node
        .descendants
        .whereType<xml.XmlElement>()
        .where((e) => e.name.local == local);
    // الجداول: tbl → tr → tc → t.
    for (final tbl in byLocal(doc, 'tbl')) {
      final grid = <List<String>>[];
      for (final tr in byLocal(tbl, 'tr')) {
        final cells = <String>[];
        for (final tc in byLocal(tr, 'tc')) {
          final parts = <String>[];
          for (final t in byLocal(tc, 't')) {
            parts.add(t.innerText);
          }
          cells.add(parts.join().trim());
        }
        if (cells.any((c) => c.isNotEmpty)) grid.add(cells);
      }
      // تجاهل الجداول الشاردة أو ذات عمود واحد فقط.
      if (grid.length >= 2 &&
          grid.first.where((c) => c.isNotEmpty).length >= 2) {
        // توحيد عرض الصفوف على أعرض صف حتى لا تُهمل أعمدة الأخيرة.
        final width = grid.fold<int>(0, (m, r) => r.length > m ? r.length : m);
        final normalized = [
          for (final r in grid)
            [for (var i = 0; i < width; i++) i < r.length ? r[i] : ''],
        ];
        final detected = SmartTableParser._looksLikeHeader(
          normalized.first,
          normalized,
        );
        return ImportTable(
          headers: detected
              ? normalized.first
              : [for (var i = 0; i < width; i++) 'عمود ${i + 1}'],
          rows: detected ? normalized.sublist(1) : normalized,
        )..headerDetected = detected;
      }
    }
    // احتياط: فقرات المستند كأسطر (مسار PDF النصي).
    final lines = <String>[];
    for (final p in byLocal(doc, 'p')) {
      final parts = <String>[];
      for (final t in byLocal(p, 't')) {
        parts.add(t.innerText);
      }
      final line = parts.join().trim();
      if (line.isNotEmpty) lines.add(line);
    }
    return ImportTable.fromLines(lines);
  }
}

/// تحليل ملف جدولي كامل (xlsx/csv/json/docx) إلى [ImportAnalysis].
/// مصادر PDF/الصور تُعالج في الشاشة (OCR ثم [ImportTable.fromLines]).
ImportAnalysis analyzeTableFile(String fileName, Uint8List bytes) {
  final source = detectSource(fileName, bytes);
  switch (source) {
    case ImportSource.xlsx:
      try {
        final table = XlsxReader.parse(bytes);
        return ImportAnalysis(
          source: source,
          table: table,
          notes: ['تم قراءة ملف Excel محلياً دون أي رفع للإنترنت'],
        );
      } catch (e) {
        return ImportAnalysis(
          source: source,
          table: ImportTable(headers: const [], rows: const []),
          warning:
              'تعذر قراءة ملف Excel: قد يكون تالفاً أو صيغة قديمة '
              '(xls القديمة غير مدعومة — احفظه بصيغة xlsx)',
        );
      }
    case ImportSource.csv:
      final table = SmartTableParser.parseCsvBytes(bytes);
      return ImportAnalysis(
        source: source,
        table: table,
        notes: ['تم فك ترميز الملف تلقائياً (UTF-8 أو Windows-1256)'],
      );
    case ImportSource.json:
      final table = SmartJsonParser.parse(decodeSmart(bytes));
      if (table.isEmpty) {
        return ImportAnalysis(
          source: source,
          table: table,
          warning:
              'ملف JSON غير متوافق — يجب أن يحوي قائمة سجلات '
              'أو {"items": [...]} أو {"headers": [...], "rows": [...]}',
        );
      }
      return ImportAnalysis(source: source, table: table);
    case ImportSource.word:
      try {
        final table = DocxReader.parse(bytes);
        if (table.isEmpty) {
          return ImportAnalysis(
            source: source,
            table: table,
            warning:
                'ملف Word بلا جدول أو بيانات قابلة للاستخراج — '
                'ضع الأصناف/العملاء في جدول داخل المستند ثم أعد المحاولة',
          );
        }
        return ImportAnalysis(
          source: source,
          table: table,
          notes: ['تم قراءة ملف Word محلياً دون أي رفع للإنترنت'],
        );
      } catch (e) {
        return ImportAnalysis(
          source: source,
          table: ImportTable(headers: const [], rows: const []),
          warning:
              'تعذر قراءة ملف Word: قد يكون تالفاً أو صيغة قديمة '
              '(doc القديمة غير مدعومة — احفظه بصيغة docx)',
        );
      }
    default:
      return ImportAnalysis(
        source: source,
        table: ImportTable(headers: const [], rows: const []),
        warning: 'صيغة غير جدولية — استخدم شاشة المسح الضوئي للصور',
      );
  }
}
