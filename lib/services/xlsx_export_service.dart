/// باني ملفات Excel (xlsx) — نقي بلا Flutter ولا ملفات.
///
/// يبني ملف xlsx صالحاً كأرشيف ZIP (OLE2/Sub-Storage) يحتوي على
/// الأجزاء المعياريّة:
/// - `[Content_Types].xml`: أنواع المحتوى لكل جزء.
/// - `_rels/.rels`: علاقات الجذر → workbook.
/// - `xl/workbook.xml`: تعريف المصنف وأوراقه.
/// - `xl/_rels/workbook.xml.rels`: ربط الورقة بملفها.
/// - `xl/worksheets/sheet1.xml`: بيانات الورقة الأولى.
/// - `xl/sharedStrings.xml`: جدول السلاسل المشتركة.
/// - `xl/styles.xml`: أنماط افتراضية صغيرة (خلية افتراضية واحدة).
///
/// القيم النصية تُخزَّن في جدول السلاسل المشتركة (sharedStrings)
/// وتُشار إليها بمؤشرها (`t="s"`)، والأرقام تُكتب مباشرة بلا
/// نوع. هذا يتوافق مع قارئ `XlsxReader` القائم فيُغلق دورة
/// «تصدير → استيراد» بأمان.
///
/// كل القيم النصية تُهرب XML تلقائياً (المحارف الخمسة)، والأرقام
/// تُنسق بترميز JSON لتفادي ضجيج الفواصل العشرية الإقليمية.
/// الناتج حتمي: نفس المدخلات تعطي نفس البايتات بالترتيب نفسه.
library;

import '../branding.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart' as arc;
import 'package:xml/xml.dart' as xml;

/// خلية xlsx: إما نص أو رقم أو فارغة (null).
typedef XlsxCell = Object?;

/// ورقة xlsx واحدة لخدمة التصدير.
class XlsxSheet {
  const XlsxSheet({
    required this.name,
    required this.headers,
    required this.rows,
  });

  /// اسم الورقة (يظهر في تبويب Excel). يُقصّ إلى 31 محرفاً وفق
  /// حد Excel، وتُمنع المحارف الممنوعة: `: \\ / ? * [ ]`.
  final String name;

  /// ترويسة الأعمدة (صف واحد أعلى الورقة).
  final List<String> headers;

  /// صفوف البيانات، كل صف قائمة خلايا بنفس طول الترويسة أو أقصر
  /// (الخلايا الناقصة تُعامل فارغة).
  final List<List<XlsxCell>> rows;
}

/// باني xlsx — دوال ثابتة بلا حالة، حتمية.
class XlsxExportService {
  XlsxExportService._();

  /// حد طول اسم الورقة في Excel.
  static const int maxSheetNameLength = 31;

  /// المحارف الممنوعة في أسماء الأوراق.
  static const List<String> _forbiddenSheetChars = [
    ':',
    '\\',
    '/',
    '?',
    '*',
    '[',
    ']',
  ];

  /// تنقيح اسم الورقة: قصّ إلى 31 محرفاً واستبدال الممنوع بمسافة.
  static String sanitizeSheetName(String name) {
    var clean = name;
    for (final ch in _forbiddenSheetChars) {
      clean = clean.replaceAll(ch, ' ');
    }
    clean = clean.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.isEmpty) clean = 'Sheet1';
    if (clean.length > maxSheetNameLength) {
      clean = clean.substring(0, maxSheetNameLength).trim();
      if (clean.isEmpty) clean = 'Sheet1';
    }
    return clean;
  }

  /// بناء ملف xlsx من ورقة واحدة.
  ///
  /// [sheetName] اسم الورقة، [headers] ترويسة الأعمدة، [rows] صفوف
  /// البيانات. القيم النصية في [rows] تُخزَّن كسلاسل مشتركة، والأرقام
  /// (`int`/`double`) تُكتب مباشرة. القيمة `null` تعني خلية فارغة.
  static Uint8List buildSheet({
    String sheetName = 'البيانات',
    required List<String> headers,
    required List<List<XlsxCell>> rows,
  }) => buildSheets([XlsxSheet(name: sheetName, headers: headers, rows: rows)]);

  /// بناء ملف xlsx من عدة أوراق. كل ورقة بترتيبها في القائمة.
  static Uint8List buildSheets(List<XlsxSheet> inSheets) {
    // توقيع العلامة الثابت: ورقة أخيرة في كل ملف (لا تمس بيانات الورقة الأولى).
    final sheets = [
      ...inSheets,
      const XlsxSheet(
        name: 'Fatoorah',
        headers: [kInvoiceSignatureLine1],
        rows: [
          [kInvoiceSignatureLine2],
        ],
      ),
    ];
    // 1) بناء جدول السلاسل المشتركة موحَّداً لكل الأوراق (أكفأ).
    final sharedStrings = <String>[];
    final sharedIndex = <String, int>{};
    int intern(String s) {
      final existing = sharedIndex[s];
      if (existing != null) return existing;
      final idx = sharedStrings.length;
      sharedStrings.add(s);
      sharedIndex[s] = idx;
      return idx;
    }

    // 2) بناء XML كل ورقة.
    final sheetXmls = <String, String>{}; // path -> xml content
    final sheetMeta = <_SheetMeta>[];
    for (var i = 0; i < sheets.length; i++) {
      final sheet = sheets[i];
      final path = 'xl/worksheets/sheet${i + 1}.xml';
      final (xmlStr, dimRef, rowCount, colCount) = _buildSheetXml(
        sheet,
        intern,
      );
      sheetXmls[path] = xmlStr;
      sheetMeta.add(
        _SheetMeta(
          path: path,
          name: sanitizeSheetName(sheet.name),
          dimension: dimRef,
          rowCount: rowCount,
          colCount: colCount,
        ),
      );
    }

    // 3) تجميع الأجزاء الثابتة.
    final parts = <String, List<int>>{};

    parts['[Content_Types].xml'] = utf8.encode(
      _buildContentTypesXml(sheets.length),
    );
    parts['_rels/.rels'] = utf8.encode(_rootRelsXml);
    parts['xl/workbook.xml'] = utf8.encode(_buildWorkbookXml(sheetMeta));
    parts['xl/_rels/workbook.xml.rels'] = utf8.encode(
      _buildWorkbookRelsXml(sheetMeta),
    );
    parts['xl/sharedStrings.xml'] = utf8.encode(
      _buildSharedStringsXml(sharedStrings),
    );
    parts['xl/styles.xml'] = utf8.encode(_stylesXml);

    for (final entry in sheetXmls.entries) {
      parts[entry.key] = utf8.encode(entry.value);
    }

    // 4) تجميع ZIP.
    final archive = arc.Archive();
    // ترتيب ثابت حتمي: الأجزاء أبجدياً (المعيار لا يفرض ترتيباً، لكن
    // الحتمية تساعد الاختبارات والمقارنات).
    final sortedKeys = parts.keys.toList()..sort();
    for (final key in sortedKeys) {
      final bytes = parts[key]!;
      archive.addFile(arc.ArchiveFile.bytes(key, bytes));
    }
    final encoder = arc.ZipEncoder();
    final out = encoder.encode(archive);
    return Uint8List.fromList(out);
  }

  /// بناء XML ورقة واحدة. يعيد (xml, dimensionRef, rowCount, colCount).
  static (String, String, int, int) _buildSheetXml(
    XlsxSheet sheet,
    int Function(String) intern,
  ) {
    final b = StringBuffer();
    final totalRows = sheet.rows.length + (sheet.headers.isNotEmpty ? 1 : 0);
    var maxCols = sheet.headers.length;
    for (final row in sheet.rows) {
      if (row.length > maxCols) maxCols = row.length;
    }
    final dimRef = totalRows == 0
        ? 'A1'
        : 'A1:${_columnLetter(maxCols)}$totalRows';

    b.write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n');
    b.write(
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">',
    );
    b.write('<dimension ref="$dimRef"/>');
    b.write('<sheetData>');

    var rowIndex = 1;
    // صف الترويسة.
    if (sheet.headers.isNotEmpty) {
      b.write('<row r="$rowIndex">');
      for (var c = 0; c < sheet.headers.length; c++) {
        final ref = '${_columnLetter(c + 1)}$rowIndex';
        final idx = intern(sheet.headers[c]);
        b.write('<c r="$ref" t="s"><v>$idx</v></c>');
      }
      b.write('</row>');
      rowIndex++;
    }
    // صفوف البيانات.
    for (final row in sheet.rows) {
      b.write('<row r="$rowIndex">');
      for (var c = 0; c < row.length; c++) {
        final cell = row[c];
        if (cell == null) continue;
        final ref = '${_columnLetter(c + 1)}$rowIndex';
        if (cell is num) {
          // الأرقام تُكتب مباشرة بلا نوع.
          if (cell.isNaN || cell.isInfinite) continue;
          b.write('<c r="$ref"><v>${_formatNumber(cell)}</v></c>');
        } else if (cell is bool) {
          // Boolean: t="b" with 0/1 value.
          b.write('<c r="$ref" t="b"><v>${cell ? 1 : 0}</v></c>');
        } else {
          // نصي: مؤشر في جدول السلاسل المشتركة.
          final s = cell.toString();
          if (s.isEmpty) continue;
          final idx = intern(s);
          b.write('<c r="$ref" t="s"><v>$idx</v></c>');
        }
      }
      b.write('</row>');
      rowIndex++;
    }
    b.write('</sheetData></worksheet>');
    return (b.toString(), dimRef, totalRows, maxCols);
  }

  /// تنسيق رقمي آمن دولياً (نقطة عشرية، بلا فواصل آلاف).
  /// الأعداد الصحيحة المزدوجة (مثل 5.0) تُكتب كأعداد صحيحة (5) لإخراج
  /// أنظف وملفات أصغر، ولأن Excel لا يفرّق بينهما.
  static String _formatNumber(num n) {
    if (n is int) return n.toString();
    if (n == n.truncateToDouble()) return n.truncate().toString();
    // double كسري: استخدم ترميز JSON لضمان النقطة العشرية ودقة الإخراج.
    return jsonEncode(n); // ينتج 42.5 لا 42,5
  }

  /// تحويل رقم عمود (1-based) إلى حرفه: 1→A، 27→AA، إلخ.
  static String _columnLetter(int n) {
    var result = '';
    var v = n;
    while (v > 0) {
      final rem = (v - 1) % 26;
      result = String.fromCharCode(0x41 + rem) + result;
      v = (v - 1) ~/ 26;
    }
    return result;
  }

  /// `[Content_Types].xml`: أنواع المحتوى لكل جزء.
  static String _buildContentTypesXml(int sheetCount) {
    final b = StringBuffer();
    b.write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n');
    b.write(
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">',
    );
    b.write(
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>',
    );
    b.write('<Default Extension="xml" ContentType="application/xml"/>');
    b.write(
      '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>',
    );
    for (var i = 1; i <= sheetCount; i++) {
      b.write(
        '<Override PartName="/xl/worksheets/sheet$i.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>',
      );
    }
    b.write(
      '<Override PartName="/xl/sharedStrings.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml"/>',
    );
    b.write(
      '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>',
    );
    b.write('</Types>');
    return b.toString();
  }

  /// علاقات الجذر: ربط الحزمة بـ workbook.xml.
  static const String _rootRelsXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" '
      'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" '
      'Target="xl/workbook.xml"/>'
      '</Relationships>';

  /// `xl/workbook.xml`: تعريف المصنف وأوراقه.
  static String _buildWorkbookXml(List<_SheetMeta> sheets) {
    final b = StringBuffer();
    b.write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n');
    b.write(
      '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">',
    );
    b.write('<sheets>');
    for (var i = 0; i < sheets.length; i++) {
      final s = sheets[i];
      b.write(
        '<sheet name="${_escapeAttr(s.name)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>',
      );
    }
    b.write('</sheets></workbook>');
    return b.toString();
  }

  /// `xl/_rels/workbook.xml.rels`: ربط الورقة بملفها.
  static String _buildWorkbookRelsXml(List<_SheetMeta> sheets) {
    final b = StringBuffer();
    b.write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n');
    b.write(
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">',
    );
    for (var i = 0; i < sheets.length; i++) {
      final s = sheets[i];
      // Target نسبية من مجلد xl/.
      final target = s.path.startsWith('xl/') ? s.path.substring(3) : s.path;
      b.write(
        '<Relationship Id="rId${i + 1}" '
        'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" '
        'Target="$target"/>',
      );
    }
    b.write(
      '<Relationship Id="rId${sheets.length + 1}" '
      'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" '
      'Target="styles.xml"/>',
    );
    b.write(
      '<Relationship Id="rId${sheets.length + 2}" '
      'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings" '
      'Target="sharedStrings.xml"/>',
    );
    b.write('</Relationships>');
    return b.toString();
  }

  /// `xl/sharedStrings.xml`: جدول السلاسل المشتركة.
  static String _buildSharedStringsXml(List<String> strings) {
    final b = StringBuffer();
    b.write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n');
    b.write(
      '<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'count="${strings.length}" uniqueCount="${strings.length}">',
    );
    for (final s in strings) {
      b.write('<si><t xml:space="preserve">${_escapeText(s)}</t></si>');
    }
    b.write('</sst>');
    return b.toString();
  }

  /// `xl/styles.xml`: أنماط افتراضية صغيرة (خلية افتراضية واحدة).
  /// ضرورية لأن Excel يطلب وجود هذا الملف ضمن علاقات workbook.
  static const String _stylesXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
      '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<fonts count="1"><font><sz val="11"/><name val="Calibri"/></font></fonts>'
      '<fills count="1"><fill><patternFill patternType="none"/></fill></fills>'
      '<borders count="1"><border/></borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/></cellXfs>'
      '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
      '</styleSheet>';

  /// تهريب محارف XML في النص العادي: & < >.
  static String _escapeText(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  /// تهريب محارف XML في قيم السمات: & < > " '.
  static String _escapeAttr(String s) =>
      _escapeText(s).replaceAll('"', '&quot;').replaceAll("'", '&apos;');

  /// تحليل ملف xlsx عبر مكتبة xml للتأكد من الصحة (للاختبارات).
  ///
  /// يعيد الخلايا كـ `List<List<String>>` بنفس منطق XlsxReader القائم
  /// لكن عبر واجهة مبسَّطة هنا — مفيد للتحقق الداخلي في الاختبارات.
  static List<List<String>> parseForTest(Uint8List bytes) {
    final archive = arc.ZipDecoder().decodeBytes(bytes);
    // السلاسل المشتركة.
    final shared = <String>[];
    for (final f in archive.files) {
      if (f.name.toLowerCase() == 'xl/sharedstrings.xml') {
        final doc = xml.XmlDocument.parse(
          utf8.decode(f.content as List<int>, allowMalformed: true),
        );
        for (final si in doc.findAllElements('si')) {
          final parts = <String>[];
          for (final t in si.findAllElements('t')) {
            parts.add(t.innerText);
          }
          shared.add(parts.join());
        }
        break;
      }
    }
    // ورقة العمل الأولى.
    arc.ArchiveFile? sheetFile;
    for (final f in archive.files) {
      if (RegExp(
        r'^xl/worksheets/sheet1\.xml$',
        caseSensitive: false,
      ).hasMatch(f.name)) {
        sheetFile = f;
        break;
      }
    }
    if (sheetFile == null) return const [];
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
        cells[col] = value;
        if (col > maxCol) maxCol = col;
      }
      if (maxCol < 0) continue;
      grid.add([for (var i = 0; i <= maxCol; i++) cells[i] ?? '']);
    }
    return grid;
  }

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

/// بيانات وصفية داخلية لورقة أثناء بناء xlsx.
class _SheetMeta {
  const _SheetMeta({
    required this.path,
    required this.name,
    required this.dimension,
    required this.rowCount,
    required this.colCount,
  });
  final String path;
  final String name;
  final String dimension;
  final int rowCount;
  final int colCount;
}
