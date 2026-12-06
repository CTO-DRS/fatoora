// اختبارات محرك الاستيراد الذكي: CSV/TSV بكل الترميزات، JSON،
// Excel xlsx، PDF النصي، تعيين الأعمدة، والأرقام المرنة.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart' as arc;
import 'package:flutter_test/flutter_test.dart';

import 'package:fatoora/intelligence/import_engine.dart';
import 'package:fatoora/scanning/pdf_text_extractor.dart';

void main() {
  group('parseFlexibleAmount — أرقام مرنة', () {
    test('غربي 1,250.50', () {
      expect(parseFlexibleAmount('1,250.50'), 1250.50);
    });
    test('أوروبي 1.250,50', () {
      expect(parseFlexibleAmount('1.250,50'), 1250.5);
    });
    test('أرقام عربية ١٢٥٠', () {
      expect(parseFlexibleAmount('١٢٥٠'), 1250);
    });
    test('مع عملة 250 ريال', () {
      expect(parseFlexibleAmount('250 ريال'), 250);
    });
    test('مع عملة إنجليزية SAR 99.00', () {
      expect(parseFlexibleAmount('SAR 99.00'), 99.0);
    });
    test('سالب -15', () {
      expect(parseFlexibleAmount('-15'), -15);
    });
    test('نص بلا رقم', () {
      expect(parseFlexibleAmount('زيت زيتون'), isNull);
    });
    test('فارغ', () {
      expect(parseFlexibleAmount(''), isNull);
    });
  });

  group('SmartTableParser — CSV/TSV', () {
    test('CSV فاصلة مع اقتباسات وفواصل داخل الخلايا', () {
      final table = SmartTableParser.parseDelimited(
        'اسم الصنف,السعر,الوحدة\n"زيت, زيتون",25.5,كجم\nأرز,12,كيس',
      );
      expect(table.headers, ['اسم الصنف', 'السعر', 'الوحدة']);
      expect(table.rows.length, 2);
      expect(table.rows[0], ['زيت, زيتون', '25.5', 'كجم']);
      expect(table.headerDetected, isTrue);
    });

    test('CSV منقوطة', () {
      final table = SmartTableParser.parseDelimited(
        'الاسم;الكود;السعر\nزيت;A1;25\nسكر;A2;8',
      );
      expect(table.headers, ['الاسم', 'الكود', 'السعر']);
      expect(table.rows.length, 2);
    });

    test('TSV جدولة', () {
      final table = SmartTableParser.parseDelimited(
        'الصنف\tالكمية\nزيت\t5\nسكر\t3',
      );
      expect(table.headers, ['الصنف', 'الكمية']);
      expect(table.rows[0][1], '5');
    });

    test('اقتباس مزدوج داخل خلية', () {
      final table = SmartTableParser.parseDelimited('name,note\n"a""b",x');
      expect(table.rows[0][0], 'a"b');
    });

    test('صفوف فارغة تُهمل', () {
      final table = SmartTableParser.parseDelimited('a,b\n1,2\n\n\n3,4');
      expect(table.rows.length, 2);
    });

    test('فك ترميز Windows-1256 العربي', () {
      // «اسم الصنف,السعر» بترميز cp1256.
      final bytes = <int>[
        0xC7,
        0xD3,
        0xE3,
        0x20,
        0xC7,
        0xE1,
        0xD5,
        0xE4,
        0xDD,
        0x2C,
        0xC7,
        0xE1,
        0xD3,
        0xDA,
        0xD1,
      ];
      final text = decodeSmart(bytes);
      expect(text, 'اسم الصنف,السعر');
      final table = SmartTableParser.parseCsvBytes(bytes);
      expect(table.headers[0], 'اسم الصنف');
      expect(mapHeaderToField(table.headers[0]), ImportField.name);
      expect(mapHeaderToField(table.headers[1]), ImportField.price);
    });

    test('UTF-8 مع BOM', () {
      final bytes = Uint8List.fromList([
        0xEF,
        0xBB,
        0xBF,
        ...utf8.encode('الصنف,السعر\nزيت,25'),
      ]);
      final table = SmartTableParser.parseCsvBytes(bytes);
      expect(table.headers[0], 'الصنف');
      expect(table.rows[0][1], '25');
    });
  });

  group('SmartJsonParser', () {
    test('قائمة كائنات', () {
      final table = SmartJsonParser.parse(
        '[{"name":"زيت","price":25.5},{"name":"سكر","price":8}]',
      );
      expect(table.headers, ['name', 'price']);
      expect(table.rows[0], ['زيت', '25.5']);
    });

    test('كائن فيه items', () {
      final table = SmartJsonParser.parse(
        '{"items":[{"الصنف":"زيت","السعر":25}],"meta":{}}',
      );
      expect(table.headers, ['الصنف', 'السعر']);
      expect(table.rows[0][0], 'زيت');
    });

    test('جدول مباشر headers+rows', () {
      final table = SmartJsonParser.parse(
        '{"headers":["الاسم"],"rows":[["عميل 1"],["عميل 2"]]}',
      );
      expect(table.headers, ['الاسم']);
      expect(table.rows.length, 2);
    });

    test('JSON غير صالح يعيد جدولاً فارغاً', () {
      final table = SmartJsonParser.parse('{invalid');
      expect(table.isEmpty, isTrue);
    });
  });

  group('تعيين الأعمدة الذكي', () {
    test('ترويسة عربية كاملة', () {
      final table = SmartTableParser.parseDelimited(
        'اسم الصنف,كود الصنف,وحدة القياس,سعر البيع,ملاحظات\n'
        'زيت,A1,كجم,25.5,منتج مميز',
      );
      final mapping = buildColumnMapping(table, ImportTarget.items);
      expect(mapping.hasHeader, isTrue);
      expect(mapping.fields, [
        ImportField.name,
        ImportField.code,
        ImportField.unit,
        ImportField.price,
        ImportField.note,
      ]);
      expect(mapping.nameIndex, 0);
      expect(mapping.confidence, 1.0);
    });

    test('ترويسة إنجليزية', () {
      final table = SmartTableParser.parseDelimited(
        'Item Name,SKU,Unit Price,Stock\noil,101,25.5,10',
      );
      final mapping = buildColumnMapping(table, ImportTarget.items);
      expect(mapping.fields[0], ImportField.name);
      expect(mapping.fields[1], ImportField.code);
      expect(mapping.fields[2], ImportField.price);
      expect(mapping.fields[3], ImportField.qty);
    });

    test('ترويسة عملاء — هدف تلقائي يصبح عملاء', () {
      final table = SmartTableParser.parseDelimited(
        'اسم العميل,رقم الهاتف,العنوان,الرقم الضريبي\n'
        'أحمد,0501234567,الرياض,300000000000003',
      );
      final mapping = buildColumnMapping(table, ImportTarget.auto);
      final resolved = resolveTarget(ImportTarget.auto, mapping);
      expect(resolved, ImportTarget.customers);
      expect(mapping.fields[0], ImportField.name);
      expect(mapping.fields[1], ImportField.phone);
      expect(mapping.fields[2], ImportField.address);
      expect(mapping.fields[3], ImportField.taxNumber);
    });

    test('بدون ترويسة — تخمين بالنمط', () {
      final table = SmartTableParser.parseDelimited('زيت,25.5,5\nسكر,8,3');
      final mapping = buildColumnMapping(table, ImportTarget.items);
      // العمود الأول نصي = اسم، الثاني عشري = سعر، الثالث صحيح = كمية.
      expect(mapping.hasHeader, isFalse);
      expect(mapping.fields[0], ImportField.name);
      expect(mapping.fields[1], ImportField.price);
      expect(mapping.fields[2], ImportField.qty);
    });

    test('توحيد عربي', () {
      expect(normalizeArabic('أَحْمَدُ المؤمنى'), 'احمدالمومني');
    });
  });

  group('prepareImport — التحقق والتكرارات', () {
    ImportPreparation prepOf(String csv) {
      final table = SmartTableParser.parseDelimited(csv);
      final mapping = buildColumnMapping(table, ImportTarget.items);
      return prepareImport(
        table: table,
        mapping: mapping,
        target: ImportTarget.items,
        options: const ImportOptions(),
        existingKeys: {'زيت'},
      );
    }

    test('اسم فارغ = خطأ', () {
      final prep = prepOf('اسم الصنف,السعر\nتفاح,25\n,10');
      expect(prep.rows[1].severity, RowSeverity.error);
      expect(prep.rows[0].severity, RowSeverity.ok);
    });

    test('تكرار مع القاعدة يُرصد', () {
      final prep = prepOf('اسم الصنف,السعر\nزيت,25\nسكر,8');
      expect(prep.rows[0].duplicateOf, isNotEmpty);
      expect(prep.rows[1].duplicateOf, isEmpty);
    });

    test('قيمة سعر غير رقمية = تحذير مع بقاء الاسم', () {
      final prep = prepOf('اسم الصنف,السعر\nزيت,انظر العرض');
      expect(prep.rows[0].severity, RowSeverity.warning);
      expect(prep.rows[0].isImportable, isTrue);
    });

    test('بناء سجل صنف من صف', () {
      final prep = prepOf('اسم الصنف,كود الصنف,السعر,الوحدة\nزيت,A1,25.5,كجم');
      final rec = buildCatalogItem(prep.rows[0]);
      expect(rec.name, 'زيت');
      expect(rec.code, 'A1');
      expect(rec.defaultPrice, 25.5);
      expect(rec.unit, 'كجم');
      expect(rec.key, startsWith('t:'));
    });

    test('بناء سجل عميل من صف', () {
      final table = SmartTableParser.parseDelimited(
        'الاسم,الهاتف,العنوان\nأحمد,0501234567,الرياض',
      );
      final mapping = buildColumnMapping(table, ImportTarget.customers);
      final prep = prepareImport(
        table: table,
        mapping: mapping,
        target: ImportTarget.customers,
        options: const ImportOptions(),
        existingKeys: const {},
      );
      final rec = buildCustomer(prep.rows[0]);
      expect(rec.name, 'أحمد');
      expect(rec.phone, '0501234567');
      expect(rec.address, 'الرياض');
    });
  });

  group('XlsxReader — Excel حقيقي في الذاكرة', () {
    test('قراءة xlsx بسلالم مشتركة وأرقام', () {
      final archive = arc.Archive();
      final sharedXml = utf8.encode(
        '<sst><si><t>اسم الصنف</t></si><si><t>السعر</t></si>'
        '<si><t>زيت زيتون</t></si><si><t>سكر</t></si></sst>',
      );
      archive.addFile(arc.ArchiveFile.bytes('xl/sharedStrings.xml', sharedXml));
      final wbXml = utf8.encode(
        '<workbook><sheets>'
        '<sheet name="Sheet1" sheetId="1" r:id="rId1"/>'
        '</sheets></workbook>',
      );
      archive.addFile(arc.ArchiveFile.bytes('xl/workbook.xml', wbXml));
      final relsXml = utf8.encode(
        '<Relationships>'
        '<Relationship Id="rId1" Target="worksheets/sheet1.xml"/>'
        '</Relationships>',
      );
      archive.addFile(
        arc.ArchiveFile.bytes('xl/_rels/workbook.xml.rels', relsXml),
      );
      final sheetXml = utf8.encode(
        '<worksheet>'
        '<row><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c></row>'
        '<row><c r="A2" t="s"><v>2</v></c><c r="B2"><v>25.5</v></c></row>'
        '<row><c r="A3" t="s"><v>3</v></c><c r="B3"><v>8</v></c></row>'
        '</worksheet>',
      );
      archive.addFile(
        arc.ArchiveFile.bytes('xl/worksheets/sheet1.xml', sheetXml),
      );
      final zip = arc.ZipEncoder().encode(archive);
      final table = XlsxReader.parse(Uint8List.fromList(zip));
      expect(table.headers, ['اسم الصنف', 'السعر']);
      expect(table.rows[0], ['زيت زيتون', '25.5']);
      expect(table.rows[1], ['سكر', '8']);
      expect(table.headerDetected, isTrue);

      final mapping = buildColumnMapping(table, ImportTarget.items);
      expect(mapping.fields[0], ImportField.name);
      expect(mapping.fields[1], ImportField.price);
    });

    test('فاسد يرمي استثناء (تُلتقط في analyzeTableFile)', () {
      final bad = Uint8List.fromList(utf8.encode('not a zip'));
      expect(() => XlsxReader.parse(bad), throwsA(isA<Object>()));
    });

    test('analyzeTableFile يعيد تحذيراً لملف xlsx فاسد', () {
      final bad = Uint8List.fromList(utf8.encode('not a zip'));
      final analysis = analyzeTableFile('list.xlsx', bad);
      expect(analysis.warning, isNotNull);
    });
  });

  group('PdfTextExtractor — PDF نصي', () {
    /// بناء PDF مصغر بتدفق نص غير مضغوط.
    Uint8List buildPdf(List<int> content) {
      final bytes = <int>[
        ...utf8.encode('%PDF-1.4\n'),
        ...utf8.encode('1 0 obj << /Type /Catalog >> endobj\n'),
        ...utf8.encode('2 0 obj << /Type /Page /Contents 3 0 R >> endobj\n'),
        ...utf8.encode('3 0 obj << /Length ${content.length} >> stream\n'),
        ...content,
        ...utf8.encode('\nendstream endobj\n'),
        ...utf8.encode('%%EOF\n'),
      ];
      return Uint8List.fromList(bytes);
    }

    test('أسطر لاتينية بسيطة', () {
      final pdf = buildPdf(
        utf8.encode(
          'BT /F1 12 Tf 50 700 Td (Item One) Tj 0 -20 Td (Item Two) Tj ET',
        ),
      );
      final ex = PdfTextExtractor.extract(pdf);
      expect(ex.encrypted, isFalse);
      expect(ex.lines, containsAll(['Item One', 'Item Two']));
    });

    test('أسطر عربية بترميز cp1256', () {
      // «اسم الصنف» و«السعر 25.5» بترميز cp1256 داخل أوامر Tj.
      final content = <int>[
        ...utf8.encode('BT 50 700 Td ('),
        0xC7,
        0xD3,
        0xE3,
        0x20,
        0xC7,
        0xE1,
        0xD5,
        0xE4,
        0xDD,
        ...utf8.encode(') Tj 0 -20 Td ('),
        0xC7,
        0xE1,
        0xD3,
        0xDA,
        0xD1,
        ...utf8.encode(') Tj ET'),
      ];
      final pdf = buildPdf(content);
      final ex = PdfTextExtractor.extract(pdf);
      expect(ex.lines.length, 2);
      expect(ex.lines.first, 'اسم الصنف');
      expect(ex.lines[1], 'السعر');
    });

    test('TJ مصفوفة', () {
      final pdf = buildPdf(
        utf8.encode('BT [(A) 120 (B)] TJ 0 -20 Td (C) Tj ET'),
      );
      final ex = PdfTextExtractor.extract(pdf);
      expect(ex.lines, contains('AB'));
    });

    test('FlateDecode يُفك محلياً', () {
      final content = utf8.encode('BT 50 700 Td (Hello Import) Tj ET');
      final compressed = Uint8List.fromList(_zlibCompress(content));
      final bytes = <int>[
        ...utf8.encode('%PDF-1.4\n'),
        ...utf8.encode(
          '3 0 obj << /Length ${compressed.length} /Filter /FlateDecode '
          '>> stream\n',
        ),
        ...compressed,
        ...utf8.encode('\nendstream endobj\n'),
      ];
      final ex = PdfTextExtractor.extract(Uint8List.fromList(bytes));
      expect(ex.lines, contains('Hello Import'));
    });

    test('PDF مشفر يُرفض برسالة', () {
      final pdf = Uint8List.fromList(
        utf8.encode('%PDF-1.4\n/Encrypt 4 0 R\n%%EOF\n'),
      );
      final ex = PdfTextExtractor.extract(pdf);
      expect(ex.encrypted, isTrue);
      expect(ex.note, isNotNull);
    });
  });

  group('كشف المصدر والسطور', () {
    test('امتدات مختلفة', () {
      expect(detectSource('a.xlsx', Uint8List(0)), ImportSource.xlsx);
      expect(detectSource('a.CSV', Uint8List(0)), ImportSource.csv);
      expect(detectSource('a.json', Uint8List(0)), ImportSource.json);
      expect(
        detectSource('a.pdf', Uint8List.fromList(utf8.encode('%PDF'))),
        ImportSource.pdf,
      );
      expect(
        detectSource('unknown.bin', Uint8List.fromList([0x50, 0x4B, 3, 4])),
        ImportSource.xlsx,
      );
    });

    test('جدول من سطور نصية', () {
      final table = ImportTable.fromLines(['سطر 1', 'سطر 2']);
      expect(table.headers, ['النص']);
      expect(table.rows.length, 2);
    });
  });

  group('DocxReader — ملفات Word (docx)', () {
    /// بناء docx مصغر في الذاكرة (ZIP يحوي word/document.xml).
    Uint8List buildDocx(String bodyXml) {
      const ns =
          'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"';
      final doc =
          '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<w:document $ns><w:body>$bodyXml</w:body></w:document>';
      final archive = arc.Archive()
        ..addFile(arc.ArchiveFile.bytes('word/document.xml', utf8.encode(doc)));
      return Uint8List.fromList(arc.ZipEncoder().encode(archive));
    }

    String cell(String text) =>
        '<w:tc><w:p><w:r><w:t>$text</w:t></w:r></w:p></w:tc>';

    test('كشف الصيغة docx بالامتداد وبالمحتوى', () {
      expect(detectSource('قائمة.docx', Uint8List(0)), ImportSource.word);
      final zip = buildDocx('<w:p><w:r><w:t>س</w:t></w:r></w:p>');
      expect(detectSource('unknown.bin', zip), ImportSource.word);
    });

    test('ZIP بمحتوى xl/ يبقى xlsx حتى بلا امتداد', () {
      final archive = arc.Archive()
        ..addFile(
          arc.ArchiveFile.bytes(
            'xl/worksheets/sheet1.xml',
            utf8.encode('<worksheet/>'),
          ),
        );
      final zip = Uint8List.fromList(arc.ZipEncoder().encode(archive));
      expect(detectSource('file.bin', zip), ImportSource.xlsx);
    });

    test('جدول في المستند يُقرأ ويُعيَّن عربياً', () {
      final body =
          '<w:tbl>'
          '<w:tr>${cell('اسم الصنف')}${cell('الكمية')}${cell('السعر')}</w:tr>'
          '<w:tr>${cell('زيت زيتون')}${cell('10')}${cell('25.5')}</w:tr>'
          '<w:tr>${cell('سكر')}${cell('3')}${cell('8')}</w:tr>'
          '</w:tbl>';
      final analysis = analyzeTableFile('أصناف.docx', buildDocx(body));
      expect(analysis.source, ImportSource.word);
      expect(analysis.warning, isNull);
      expect(analysis.table.headers, ['اسم الصنف', 'الكمية', 'السعر']);
      expect(analysis.table.rows.length, 2);
      expect(analysis.table.rows[0], ['زيت زيتون', '10', '25.5']);
      expect(analysis.notes.join(), contains('Word'));
    });

    test('فقرات بلا جدول تُقرأ كأسطر نصية', () {
      final body =
          '<w:p><w:r><w:t>زيت زيتون 10 كجم 25.5</w:t></w:r></w:p>'
          '<w:p><w:r><w:t>سكر 3 كيس 8</w:t></w:r></w:p>';
      final analysis = analyzeTableFile('ملاحظات.docx', buildDocx(body));
      expect(analysis.source, ImportSource.word);
      expect(analysis.warning, isNull);
      expect(analysis.table.headers, ['النص']);
      expect(analysis.table.rows.length, 2);
    });

    test('مستند فارغ يُحذَّر بلا استثناء', () {
      final analysis = analyzeTableFile('فارغ.docx', buildDocx(''));
      expect(analysis.source, ImportSource.word);
      expect(analysis.table.isEmpty, isTrue);
      expect(analysis.warning, isNotNull);
      expect(analysis.warning!, contains('Word'));
    });

    test('ملف Word فاسد يعيد تحذيراً واضحاً', () {
      final bad = Uint8List.fromList(utf8.encode('not a zip'));
      final analysis = analyzeTableFile('تالف.docx', bad);
      expect(analysis.warning, isNotNull);
      expect(analysis.warning!, contains('تعذر قراءة ملف Word'));
    });
  });
}

/// ضغط zlib يدوي بكتل مخزنة (stored) — يكفي لاختبار فك FlateDecode.
List<int> _zlibCompress(List<int> data) {
  // تنفيذ مبسط: بيانات خام مخزنة بلا ضغط (مقبولة من ZLibCodec).
  final adler = _adler32(data);
  final out = <int>[0x78, 0x01];
  var i = 0;
  while (i < data.length) {
    final chunk = data.length - i > 65535 ? 65535 : data.length - i;
    final last = i + chunk >= data.length;
    out.add(last ? 0x01 : 0x00);
    out.addAll([chunk & 0xFF, (chunk >> 8) & 0xFF]);
    out.addAll([(chunk & 0xFF) ^ 0xFF, ((chunk >> 8) & 0xFF) ^ 0xFF]);
    out.addAll(data.sublist(i, i + chunk));
    i += chunk;
  }
  out.addAll([
    (adler >> 24) & 0xFF,
    (adler >> 16) & 0xFF,
    (adler >> 8) & 0xFF,
    adler & 0xFF,
  ]);
  return out;
}

int _adler32(List<int> data) {
  var a = 1;
  var b = 0;
  for (final byte in data) {
    a = (a + byte) % 65521;
    b = (b + a) % 65521;
  }
  return (b << 16) | a;
}
