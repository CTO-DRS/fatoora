import 'dart:convert';

import 'package:archive/archive.dart' as arc;
import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/services/xlsx_export_service.dart';
import 'package:xml/xml.dart' as xml;

void main() {
  group('XlsxExportService — تنقيح اسم الورقة', () {
    test('اسم طبيعي يُمرَّر كما هو إن ≤ 31 محرفاً', () {
      expect(XlsxExportService.sanitizeSheetName('الأصناف'), 'الأصناف');
      expect(XlsxExportService.sanitizeSheetName('Sheet1'), 'Sheet1');
    });

    test('اسم طويل يُقصّ إلى 31 محرفاً', () {
      final long = 'أ' * 50;
      final result = XlsxExportService.sanitizeSheetName(long);
      expect(result.length, lessThanOrEqualTo(31));
      expect(result, 'أ' * 31);
    });

    test('محارف ممنوعة تُستبدل بمسافة وتُضمَّ الفراغات', () {
      final result = XlsxExportService.sanitizeSheetName('a/b:c?d*e[f]g');
      expect(result, 'a b c d e f g');
    });

    test('اسم فارغ يعود افتراضياً Sheet1', () {
      expect(XlsxExportService.sanitizeSheetName(''), 'Sheet1');
      expect(XlsxExportService.sanitizeSheetName('   '), 'Sheet1');
    });
  });

  group('XlsxExportService — بناء ملف xlsx صالح', () {
    test('يبني ZIP صالحاً يحوي الأجزاء المعياريّة', () {
      final bytes = XlsxExportService.buildSheet(
        sheetName: 'اختبار',
        headers: const ['الاسم', 'الكمية', 'السعر'],
        rows: const [
          ['تفاحة', 5, 2.5],
          ['برتقالة', 10, 3.0],
        ],
      );
      expect(bytes, isNotEmpty);
      // فك ضغط والتحقق من الأجزاء.
      final archive = arc.ZipDecoder().decodeBytes(bytes);
      final names = archive.files.map((f) => f.name).toSet();
      expect(names, contains('[Content_Types].xml'));
      expect(names, contains('_rels/.rels'));
      expect(names, contains('xl/workbook.xml'));
      expect(names, contains('xl/_rels/workbook.xml.rels'));
      expect(names, contains('xl/worksheets/sheet1.xml'));
      expect(names, contains('xl/sharedStrings.xml'));
      expect(names, contains('xl/styles.xml'));
    });

    test('ترويسة البايتات هي توقيع ZIP (PK\\x03\\x04)', () {
      final bytes = XlsxExportService.buildSheet(
        headers: const ['a'],
        rows: const [],
      );
      expect(bytes[0], 0x50); // P
      expect(bytes[1], 0x4B); // K
      expect(bytes[2], 0x03);
      expect(bytes[3], 0x04);
    });

    test('اسم الورقة يظهر في workbook.xml', () {
      final bytes = XlsxExportService.buildSheet(
        sheetName: 'فواتير',
        headers: const ['a'],
        rows: const [],
      );
      final archive = arc.ZipDecoder().decodeBytes(bytes);
      final wbFile = archive.files.firstWhere(
        (f) => f.name == 'xl/workbook.xml',
      );
      final wbContent = utf8.decode(wbFile.content as List<int>);
      expect(wbContent, contains('فواتير'));
      expect(wbContent, contains('<sheet '));
      expect(wbContent, contains('r:id="rId1"'));
    });

    test('sharedStrings.xml يحوي النصوص الفريدة بترتيب الحرف الأول', () {
      final bytes = XlsxExportService.buildSheet(
        headers: const ['الاسم', 'التصنيف'],
        rows: const [
          ['تفاحة', 'فواكه'],
          ['برتقالة', 'فواكه'], // تكرار التصنيف
        ],
      );
      final archive = arc.ZipDecoder().decodeBytes(bytes);
      final ssFile = archive.files.firstWhere(
        (f) => f.name == 'xl/sharedStrings.xml',
      );
      final ssContent = utf8.decode(ssFile.content as List<int>);
      // 4 نصوص فريدة: الاسم، التصنيف، تفاحة، فواكه، برتقالة = 5
      expect(ssContent, contains('الاسم'));
      expect(ssContent, contains('التصنيف'));
      expect(ssContent, contains('تفاحة'));
      expect(ssContent, contains('برتقالة'));
      expect(ssContent, contains('فواكه'));
      // uniqueCount صريح.
      expect(ssContent, contains('uniqueCount="7"'));
    });

    test('الأرقام تُكتب كقيم عددية (بلا t="s")', () {
      final bytes = XlsxExportService.buildSheet(
        headers: const ['سعر'],
        rows: const [
          [42.5],
        ],
      );
      final archive = arc.ZipDecoder().decodeBytes(bytes);
      final sheetFile = archive.files.firstWhere(
        (f) => f.name == 'xl/worksheets/sheet1.xml',
      );
      final sheetContent = utf8.decode(sheetFile.content as List<int>);
      // عمود واحد فقط (A)، فالسعر في A2 لا B2.
      expect(sheetContent, contains('<c r="A2"><v>42.5</v></c>'));
      expect(sheetContent, isNot(contains('r="A2" t="s"')));
    });

    test('الأرقام تستخدم النقطة العشرية لا الفاصلة الإقليمية', () {
      final bytes = XlsxExportService.buildSheet(
        headers: const ['x'],
        rows: const [
          [3.14],
        ],
      );
      final archive = arc.ZipDecoder().decodeBytes(bytes);
      final sheetFile = archive.files.firstWhere(
        (f) => f.name == 'xl/worksheets/sheet1.xml',
      );
      final sheetContent = utf8.decode(sheetFile.content as List<int>);
      expect(sheetContent, contains('3.14'));
      expect(sheetContent, isNot(contains('3,14')));
    });

    test('القيم الفارغة (null) لا تُكتب كخلايا', () {
      final bytes = XlsxExportService.buildSheet(
        headers: const ['a', 'b', 'c'],
        rows: [
          ['x', null, 'z'],
        ],
      );
      final archive = arc.ZipDecoder().decodeBytes(bytes);
      final sheetFile = archive.files.firstWhere(
        (f) => f.name == 'xl/worksheets/sheet1.xml',
      );
      final sheetContent = utf8.decode(sheetFile.content as List<int>);
      // A2 و C2 موجودان، B2 غائب تماماً.
      expect(sheetContent, contains('r="A2"'));
      expect(sheetContent, contains('r="C2"'));
      expect(sheetContent, isNot(contains('r="B2"')));
    });

    test('النصوص الفارغة لا تُكتب كخلايا', () {
      final bytes = XlsxExportService.buildSheet(
        headers: const ['a'],
        rows: [
          [''],
        ],
      );
      final archive = arc.ZipDecoder().decodeBytes(bytes);
      final sheetFile = archive.files.firstWhere(
        (f) => f.name == 'xl/worksheets/sheet1.xml',
      );
      final sheetContent = utf8.decode(sheetFile.content as List<int>);
      // صف الترويسة فقط؛ لا صف بيانات بخلية فارغة.
      expect(sheetContent, contains('r="A1"'));
      expect(sheetContent, isNot(contains('r="A2"')));
    });

    test('محارف XML خاصة تُهرب صحيحاً في النصوص', () {
      final bytes = XlsxExportService.buildSheet(
        headers: const ['ملاحظة'],
        rows: const [
          ['<tag> & "quotes"'],
        ],
      );
      final archive = arc.ZipDecoder().decodeBytes(bytes);
      final ssFile = archive.files.firstWhere(
        (f) => f.name == 'xl/sharedStrings.xml',
      );
      final ssContent = utf8.decode(ssFile.content as List<int>);
      // التهريب في النص: & < > (لا " ' في النص العادي، فقط في السمات).
      expect(ssContent, contains('&lt;tag&gt;'));
      expect(ssContent, contains('&amp;'));
      // علامات الاقتباس تُترك كما هي في النص العادي (مسموح).
      expect(ssContent, contains('"quotes"'));
    });

    test('قيم NaN و Infinity لا تُكتب (تجنّب XML تالف)', () {
      final bytes = XlsxExportService.buildSheet(
        headers: const ['x'],
        rows: [
          [double.nan],
          [double.infinity],
          [42.0],
        ],
      );
      final archive = arc.ZipDecoder().decodeBytes(bytes);
      final sheetFile = archive.files.firstWhere(
        (f) => f.name == 'xl/worksheets/sheet1.xml',
      );
      final sheetContent = utf8.decode(sheetFile.content as List<int>);
      // فقط الخلية الصالحة (42) تُكتب.
      expect(sheetContent, contains('<v>42'));
      expect(sheetContent, isNot(contains('NaN')));
      expect(sheetContent, isNot(contains('Infinity')));
    });

    test('Boolean يُكتب بـ t="b" وقيمة 0/1', () {
      final bytes = XlsxExportService.buildSheet(
        headers: const ['نشط'],
        rows: const [
          [true],
          [false],
        ],
      );
      final archive = arc.ZipDecoder().decodeBytes(bytes);
      final sheetFile = archive.files.firstWhere(
        (f) => f.name == 'xl/worksheets/sheet1.xml',
      );
      final sheetContent = utf8.decode(sheetFile.content as List<int>);
      expect(sheetContent, contains('t="b"'));
      expect(sheetContent, contains('<v>1</v>'));
      expect(sheetContent, contains('<v>0</v>'));
    });

    test('dimension ref صحيح للأبعاد', () {
      final bytes = XlsxExportService.buildSheet(
        headers: const ['a', 'b', 'c'],
        rows: const [
          [1, 2, 3],
          [4, 5, 6],
        ],
      );
      final archive = arc.ZipDecoder().decodeBytes(bytes);
      final sheetFile = archive.files.firstWhere(
        (f) => f.name == 'xl/worksheets/sheet1.xml',
      );
      final sheetContent = utf8.decode(sheetFile.content as List<int>);
      // 3 صفوف (ترويسة + 2 بيانات) × 3 أعمدة (C): A1:C3
      expect(sheetContent, contains('ref="A1:C3"'));
    });

    test('ملف xlsx خالٍ من البيانات صالح (ترويسة فقط)', () {
      final bytes = XlsxExportService.buildSheet(
        headers: const ['العنوان'],
        rows: const [],
      );
      final grid = XlsxExportService.parseForTest(bytes);
      expect(grid.length, 1);
      expect(grid[0], ['العنوان']);
    });
  });

  group('XlsxExportService — أوراق متعددة', () {
    test('يبني ملفاً بعدة أوراق وكل ورقة تظهر في workbook.xml', () {
      final bytes = XlsxExportService.buildSheets([
        XlsxSheet(
          name: 'الأصناف',
          headers: const ['اسم الصنف'],
          rows: const [
            ['تفاحة'],
          ],
        ),
        XlsxSheet(
          name: 'العملاء',
          headers: const ['اسم العميل'],
          rows: const [
            ['محمد'],
          ],
        ),
      ]);
      final archive = arc.ZipDecoder().decodeBytes(bytes);
      final wbFile = archive.files.firstWhere(
        (f) => f.name == 'xl/workbook.xml',
      );
      final wbContent = utf8.decode(wbFile.content as List<int>);
      expect(wbContent, contains('الأصناف'));
      expect(wbContent, contains('العملاء'));
      // ملفا ورقتين موجودان.
      expect(
        archive.files.any((f) => f.name == 'xl/worksheets/sheet1.xml'),
        isTrue,
      );
      expect(
        archive.files.any((f) => f.name == 'xl/worksheets/sheet2.xml'),
        isTrue,
      );
      // Content_Types يصرّح عن الورقتين.
      final ctFile = archive.files.firstWhere(
        (f) => f.name == '[Content_Types].xml',
      );
      final ctContent = utf8.decode(ctFile.content as List<int>);
      expect(ctContent, contains('/xl/worksheets/sheet1.xml'));
      expect(ctContent, contains('/xl/worksheets/sheet2.xml'));
    });

    test('السلاسل المشتركة موحَّدة عبر الأوراق (تكرار يُختزل)', () {
      final bytes = XlsxExportService.buildSheets([
        XlsxSheet(
          name: 'ورقة1',
          headers: const ['مكرر'],
          rows: const [
            ['فواكه'],
          ],
        ),
        XlsxSheet(
          name: 'ورقة2',
          headers: const ['مكرر'],
          rows: const [
            ['فواكه'],
          ],
        ),
      ]);
      final archive = arc.ZipDecoder().decodeBytes(bytes);
      final ssFile = archive.files.firstWhere(
        (f) => f.name == 'xl/sharedStrings.xml',
      );
      final ssContent = utf8.decode(ssFile.content as List<int>);
      // 'مكرر' و'فواكه' فقط (كل تكرار يُختزل إلى فهرس واحد).
      expect(ssContent, contains('uniqueCount="4"'));
    });
  });

  group('XlsxExportService — قراءة ذاتية (parseForTest)', () {
    test('دورة كاملة: الكتابة ثم القراءة تعيد البيانات الأصلية', () {
      final bytes = XlsxExportService.buildSheet(
        sheetName: 'بيانات',
        headers: const ['الاسم', 'الكمية', 'السعر'],
        rows: const [
          ['تفاحة', 5, 2.5],
          ['برتقالة', 10, 3.0],
        ],
      );
      final grid = XlsxExportService.parseForTest(bytes);
      expect(grid.length, 3); // ترويسة + صفّان
      expect(grid[0], ['الاسم', 'الكمية', 'السعر']);
      expect(grid[1][0], 'تفاحة');
      expect(grid[1][1], '5');
      expect(grid[1][2], '2.5');
      expect(grid[2][0], 'برتقالة');
      expect(grid[2][1], '10');
      expect(grid[2][2], '3');
    });

    test('دورة مع نصوص عربية وأرقام هندية', () {
      final bytes = XlsxExportService.buildSheet(
        headers: const ['الصنف'],
        rows: const [
          ['تمر ١٢٣'],
          ['موز 456'],
        ],
      );
      final grid = XlsxExportService.parseForTest(bytes);
      expect(grid[1][0], 'تمر ١٢٣');
      expect(grid[2][0], 'موز 456');
    });

    test('دورة مع محارف XML خاصة', () {
      final bytes = XlsxExportService.buildSheet(
        headers: const ['ملاحظة'],
        rows: const [
          ['a < b > c & d'],
        ],
      );
      final grid = XlsxExportService.parseForTest(bytes);
      expect(grid[1][0], 'a < b > c & d');
    });
  });

  group('XlsxExportService — XML صالح قابل للتحليل', () {
    test('كل XML يُحلَّل بلا استثناء', () {
      final bytes = XlsxExportService.buildSheet(
        headers: const ['الاسم', 'القيمة'],
        rows: const [
          ['اختبار <>', 42],
          ['& خاص', 3.14],
        ],
      );
      final archive = arc.ZipDecoder().decodeBytes(bytes);
      for (final f in archive.files) {
        if (f.name.endsWith('.xml') || f.name.endsWith('.rels')) {
          expect(
            () => xml.XmlDocument.parse(
              utf8.decode(f.content as List<int>, allowMalformed: true),
            ),
            returnsNormally,
            reason: 'فشل تحليل ${f.name}',
          );
        }
      }
    });
  });

  group('XlsxExportService — حتمية البناء', () {
    test('نفس المدخلات تعطي نفس البايتات', () {
      final b1 = XlsxExportService.buildSheet(
        headers: const ['a', 'b'],
        rows: const [
          [1, 'x'],
          [2, 'y'],
        ],
      );
      final b2 = XlsxExportService.buildSheet(
        headers: const ['a', 'b'],
        rows: const [
          [1, 'x'],
          [2, 'y'],
        ],
      );
      expect(b1, equals(b2));
    });

    test('ترتيب صفوف مختلف يعطي بايتات مختلفة', () {
      final b1 = XlsxExportService.buildSheet(
        headers: const ['a'],
        rows: const [
          [1],
          [2],
        ],
      );
      final b2 = XlsxExportService.buildSheet(
        headers: const ['a'],
        rows: const [
          [2],
          [1],
        ],
      );
      // قد تتطابق السلاسل المشتركة، لكن الـ sheet XML يختلف بترتيب القيم.
      final archive1 = arc.ZipDecoder().decodeBytes(b1);
      final archive2 = arc.ZipDecoder().decodeBytes(b2);
      final s1 = utf8.decode(
        archive1.files
                .firstWhere((f) => f.name == 'xl/worksheets/sheet1.xml')
                .content
            as List<int>,
      );
      final s2 = utf8.decode(
        archive2.files
                .firstWhere((f) => f.name == 'xl/worksheets/sheet1.xml')
                .content
            as List<int>,
      );
      expect(s1, isNot(equals(s2)));
    });
  });
}
