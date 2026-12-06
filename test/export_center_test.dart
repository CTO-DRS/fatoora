import 'dart:convert';

import 'package:archive/archive.dart' as arc;
import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/models/catalog_item.dart';
import 'package:fatoora/models/customer.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/services/export_center_service.dart';
import 'package:fatoora/services/file_service.dart';
import 'package:fatoora/services/xlsx_export_service.dart';

CatalogItemRecord _item(String name, String code) => CatalogItemRecord(
  key: code,
  name: name,
  code: code,
  category: 'بقالة',
  modelNumber: 'M-1',
  unit: 'كيس',
  saleUnit: 'كيس',
  defaultPrice: 42.5,
  lastCost: 31.88,
  barcode: '6280000000001',
  minStock: 5,
  note: 'صنف رئيسي',
);

CustomerRecord _customer(String name) => CustomerRecord(
  name: name,
  phone: '0551234567',
  address: 'الرياض',
  taxNumber: '300000000000003',
  preferredCurrency: 'ر.س',
  creditDays: 30,
  defaultVat: 15,
  note: 'عميل آجل',
);

InvoiceDoc _doc() => InvoiceDoc(
  docNumber: 'FTR-0001',
  docType: DocType.invoice,
  dateIso: '2026-12-01T10:00:00.000',
  clientName: 'مؤسسة النخيل',
  currency: 'ر.س',
  vatRate: 15,
  paidAmount: 57.5,
  items: [
    InvoiceItem(
      id: 'i1',
      code: 'D-001',
      type: 'أرز بسمتي',
      quantity: 2,
      unitPrice: 25,
      unit: 'كيس',
    ),
  ],
);

void main() {
  group('ExportCenterService — CSV الأصناف', () {
    test('الترويسة بترتيب الأعمدة المعلن وصف بيانات مطابق لها', () {
      final csv = ExportCenterService.catalogCsv([_item('أرز بسمتي', 'D-001')]);
      final lines = csv.split('\n');
      expect(lines.length, 2);
      expect(lines.first, contains('الاسم'));
      expect(lines.first, contains('رقم الموديل'));
      expect(lines[1], contains('أرز بسمتي'));
      expect(lines[1], contains('D-001'));
      expect(lines[1], contains('6280000000001'));
    });

    test('قيم خطرة تُعالج بـ CsvGuard (بادئة اقتباس) ولا تصبح صيغة', () {
      final evil = _item('=SUM(A1:A9)', '@x');
      final csv = ExportCenterService.catalogCsv([evil]);
      expect(
        csv.contains("'=SUM"),
        isTrue,
        reason: 'القيمة البادئة بعلامة = يجب اقتباسها',
      );
      expect(CsvGuard.isDangerous('=SUM(A1)'), isTrue);
    });

    test('الحتمية: نفس المدخلات تعطي نفس النص بايتاً بايتاً', () {
      final items = [_item('أرز', 'D-001'), _item('سكر', 'D-002')];
      final a = ExportCenterService.catalogCsv(items);
      final b = ExportCenterService.catalogCsv(items);
      expect(a, b);
    });

    test('قائمة فارغة تعطي الترويسة فقط (لا صفوف)', () {
      final csv = ExportCenterService.catalogCsv(const []);
      expect(csv.split('\n').length, 1);
    });
  });

  group('ExportCenterService — CSV العملاء', () {
    test('صف عميل كامل بالحقول المعلنة', () {
      final csv = ExportCenterService.customersCsv([_customer('مؤسسة النخيل')]);
      expect(csv, contains('مؤسسة النخيل'));
      expect(csv, contains('0551234567'));
      expect(csv, contains('300000000000003'));
      expect(csv, contains('أيام السماح'));
      // أيام السماح 30 تُكتب.
      expect(csv, contains('30'));
    });

    test('حقول صفرية تُترك فارغة (أيام السماح والضريبة)', () {
      final c = CustomerRecord(name: 'عميل نقدي');
      final csv = ExportCenterService.customersCsv([c]);
      final line = csv.split('\n').last;
      // لا قيمة 0 ظاهرة في عمودي الأيام والضريبة.
      expect(line.split(',').where((v) => v == '0').length, 0);
    });
  });

  group('ExportCenterService — JSON', () {
    test('JSON أصناف بعلامة الصيغة ودورة قراءة كاملة عبر fromMap', () {
      final json = ExportCenterService.catalogJson([_item('أرز', 'D-001')]);
      expect(ExportCenterService.isCatalogExportJson(json), isTrue);
      final back = ExportCenterService.catalogFromJson(json);
      expect(back.length, 1);
      expect(back.first.name, 'أرز');
      expect(back.first.defaultPrice, 42.5);
      expect(back.first.category, 'بقالة');
    });

    test('JSON عملاء يقرأ دورة كاملة', () {
      final json = ExportCenterService.customersJson([_customer('عميل')]);
      final decoded = jsonDecode(json) as Map<String, dynamic>;
      expect(decoded['schema'], 'fatoora_customers_export_v1');
      expect(decoded['count'], 1);
      final list = decoded['customers'] as List;
      final back = CustomerRecord.fromMap(
        Map<String, Object?>.from(list.first),
      );
      expect(back.name, 'عميل');
      expect(back.creditDays, 30);
    });

    test('JSON مستندات يشمل الأصناف والدفعات والمجاميع', () {
      final json = ExportCenterService.documentsJson([_doc()]);
      final decoded = jsonDecode(json) as Map<String, dynamic>;
      expect(decoded['schema'], 'fatoora_documents_export_v1');
      final doc = (decoded['documents'] as List).first as Map<String, dynamic>;
      expect(doc['doc_number'], 'FTR-0001');
      expect((doc['items'] as List).length, 1);
      expect((doc['items'] as List).first['type'], 'أرز بسمتي');
    });

    test('قراءة متسامحة: JSON تالف يعود فارغاً بلا استثناء', () {
      expect(ExportCenterService.isCatalogExportJson('نص عشوائي'), isFalse);
      expect(ExportCenterService.catalogFromJson('{تالف'), isEmpty);
      expect(
        ExportCenterService.catalogFromJson(
          '{"schema": "صيغة أخرى", "items": []}',
        ),
        isEmpty,
      );
    });

    test('سجل تالف داخل قائمة JSON يُتخطى وحده', () {
      const raw =
          '{"schema": "fatoora_catalog_export_v1", "items": ['
          '{"key": "D-1", "name": "سليم", "default_price": 5.0},'
          '{"key": "D-2", "name": "سعر نصي", "default_price": "ليس رقماً"}'
          ']}';
      final out = ExportCenterService.catalogFromJson(raw);
      expect(out.length, 1);
      expect(out.first.name, 'سليم');
    });
  });

  group('ExportCenterService — البايتات والأسماء', () {
    test('CSV بالبايتات يبدأ بـ BOM والـ JSON بلا BOM', () {
      final csvBytes = ExportCenterService.toBytes('نص', 'csv');
      expect(csvBytes.take(3).toList(), [0xEF, 0xBB, 0xBF]);
      final jsonBytes = ExportCenterService.toBytes('{}', 'json');
      expect(jsonBytes.first, 0x7B); // {
    });

    test('اسم الملف بالتاريخ والصيغة والنوع', () {
      final name = ExportCenterService.fileName(
        ExportKind.catalog,
        'csv',
        DateTime(2026, 3, 5, 14, 30, 0, 123),
      );
      expect(name, 'fatoora_catalog_2026-03-05_1430123.csv');
      final name2 = ExportCenterService.fileName(
        ExportKind.documents,
        'json',
        DateTime(2026, 12, 2, 9, 5),
      );
      expect(name2, 'fatoora_documents_2026-12-02_0905000.json');
      // لحظتان مختلفتان في اليوم نفسه تعطيان اسماً مختلفاً — لا
      // استبدال صامت لملف تصدير سابق.
      final name3 = ExportCenterService.fileName(
        ExportKind.catalog,
        'csv',
        DateTime(2026, 3, 5, 16, 0),
      );
      expect(name3 == name, isFalse);
    });

    test('اسم ملف xlsx بالصيغة الصحيحة', () {
      final name = ExportCenterService.fileName(
        ExportKind.catalog,
        'xlsx',
        DateTime(2026, 3, 5, 14, 30, 0, 123),
      );
      expect(name, 'fatoora_catalog_2026-03-05_1430123.xlsx');
    });
  });

  group('ExportCenterService — XLSX', () {
    test('catalogXlsx يبني ملفاً صالحاً بالأعمدة والبيانات', () {
      final bytes = ExportCenterService.catalogXlsx([
        _item('أرز بسمتي', 'D-001'),
      ]);
      expect(bytes, isNotEmpty);
      // تحليل ذاتي للتأكد من البيانات.
      final grid = XlsxExportService.parseForTest(bytes);
      expect(grid.length, 2); // ترويسة + صف واحد
      // ترويسة بكل الأعمدة المعلنة.
      expect(grid.first, ExportCenterService.catalogHeader);
      // صف البيانات: الاسم والكود والتصنيف و... والسعر والتكلفة كنصوص
      // بعد القراءة (parseForTest يعيد Strings).
      expect(grid[1][0], 'أرز بسمتي');
      expect(grid[1][1], 'D-001');
      expect(grid[1][2], 'بقالة');
      expect(grid[1][6], '42.5'); // defaultPrice
      expect(grid[1][7], '31.88'); // lastCost
      expect(grid[1][8], '6280000000001'); // barcode
      expect(grid[1][9], '5'); // minStock
      expect(grid[1][10], 'صنف رئيسي'); // note
    });

    test('catalogXlsx بالأرقام الصحيحة (عددية في الـ XML، ليست نصية)', () {
      final bytes = ExportCenterService.catalogXlsx([_item('تمر', 'D-002')]);
      final archive = arc.ZipDecoder().decodeBytes(bytes);
      final sheetFile = archive.files.firstWhere(
        (f) => f.name == 'xl/worksheets/sheet1.xml',
      );
      final content = utf8.decode(sheetFile.content as List<int>);
      // السعر في العمود 7 (G2) والتكلفة (H2) وحد النقص (J2) — كلها
      // عددية بلا t="s".
      expect(content, contains('<c r="G2"><v>42.5</v></c>'));
      expect(content, contains('<c r="H2"><v>31.88</v></c>'));
      expect(content, contains('<c r="J2"><v>5</v></c>'));
    });

    test('catalogXlsx بحد نقص صفر يترك الخلية فارغة', () {
      final item = CatalogItemRecord(
        key: 'X',
        name: 'بدون حد',
        code: 'X',
        category: '',
        modelNumber: '',
        unit: '',
        saleUnit: '',
        defaultPrice: 10.0,
        lastCost: 5.0,
        barcode: '',
        minStock: 0, // ← صفر
        note: '',
      );
      final bytes = ExportCenterService.catalogXlsx([item]);
      final content = utf8.decode(
        arc.ZipDecoder()
                .decodeBytes(bytes)
                .files
                .firstWhere((f) => f.name == 'xl/worksheets/sheet1.xml')
                .content
            as List<int>,
      );
      // J2 (حد النقص) غائبة.
      expect(content, isNot(contains('r="J2"')));
    });

    test('catalogXls قائمة فارغة تعطي ترويسة فقط', () {
      final bytes = ExportCenterService.catalogXlsx(const []);
      final grid = XlsxExportService.parseForTest(bytes);
      expect(grid.length, 1);
      expect(grid.first, ExportCenterService.catalogHeader);
    });

    test('customersXlsx يبني ملفاً صالحاً بالأعمدة', () {
      final bytes = ExportCenterService.customersXlsx([_customer('عميل آجل')]);
      expect(bytes, isNotEmpty);
      final grid = XlsxExportService.parseForTest(bytes);
      expect(grid.length, 2);
      expect(grid.first, ExportCenterService.customersHeader);
      expect(grid[1][0], 'عميل آجل');
      expect(grid[1][1], '0551234567');
      expect(grid[1][3], '300000000000003'); // tax number
      expect(grid[1][5], '30'); // creditDays
      expect(grid[1][6], '15'); // defaultVat
    });

    test('customersXlsx بحقول صفرية يتركها فارغة', () {
      final c = CustomerRecord(name: 'نقدي');
      final bytes = ExportCenterService.customersXlsx([c]);
      final content = utf8.decode(
        arc.ZipDecoder()
                .decodeBytes(bytes)
                .files
                .firstWhere((f) => f.name == 'xl/worksheets/sheet1.xml')
                .content
            as List<int>,
      );
      // الأعمدة F (creditDays) و G (defaultVat) في الصف 2 غائبتان.
      expect(content, isNot(contains('r="F2"')));
      expect(content, isNot(contains('r="G2"')));
    });

    test('حتمية XLSX: نفس المدخلات تعطي نفس البايتات', () {
      final items = [_item('أرز', 'D-001'), _item('سكر', 'D-002')];
      final a = ExportCenterService.catalogXlsx(items);
      final b = ExportCenterService.catalogXlsx(items);
      expect(a, equals(b));
    });
  });

  group('ExportKind.formats', () {
    test('الأصناف والعملاء يدعمان CSV وJSON وXLSX', () {
      expect(ExportKind.catalog.formats, containsAll(['csv', 'json', 'xlsx']));
      expect(
        ExportKind.customers.formats,
        containsAll(['csv', 'json', 'xlsx']),
      );
    });

    test('المستندات تدعم JSON فقط', () {
      expect(ExportKind.documents.formats, ['json']);
    });
  });
}
