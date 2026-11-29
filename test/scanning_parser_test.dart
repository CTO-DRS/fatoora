import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/arabic_invoice_parser.dart';
import 'package:fatoora/scanning/ocr_parser.dart';
import 'package:fatoora/scanning/ocr_provider.dart';
import 'package:fatoora/scanning/handwriting_parser.dart';
import 'package:fatoora/scanning/barcode_service.dart';
import 'package:fatoora/models/catalog_item.dart';

void main() {
  group('المحلل العربي للأوامر', () {
    test('جملة فاتورة كاملة: عميل وأصناف وسعر كرتون', () {
      final intent = ArabicInvoiceParser.parse(
        'أنشئ فاتورة لمحمد، 10 كراتين سكر، سعر الكرتون 120 ريال، و5 باكت من الصنف الثاني، بدون ضريبة.',
      );
      expect(intent.kind, IntentKind.createInvoice);
      expect(intent.clientName, 'محمد');
      expect(intent.lines, isNotEmpty);
      // السطر الأول: 10 كراتين سكر
      final first = intent.lines.first;
      expect(first.quantity, 10);
      expect(first.unit, 'كرتون');
      expect(first.itemName, contains('سكر'));
      // الضريبة صفر (بدون ضريبة).
      expect(intent.vatRate, 0);
      // سعر الكرتون 120.
      expect(first.price, 120);
      expect(first.priceUnit, 'كرتون');
    });

    test('الأرقام المكتوبة بالحروف', () {
      expect(ArabicInvoiceParser.parseNumber('عشرة'), 10);
      expect(ArabicInvoiceParser.parseNumber('خمسة'), 5);
      expect(ArabicInvoiceParser.parseNumber('مئة'), 100);
      expect(ArabicInvoiceParser.parseNumber('ألف'), 1000);
      expect(ArabicInvoiceParser.parseNumber('١٢'), 12);
      expect(ArabicInvoiceParser.parseNumber('12.5'), 12.5);
    });

    test('الأرقام الهندية والإنجليزية', () {
      final intent = ArabicInvoiceParser.parse(
        'أنشئ فاتورة لأحمد، ١٥ كيلو طماطم',
      );
      expect(intent.lines.first.quantity, 15);
      expect(intent.lines.first.unit, 'كيلو');
    });

    test('أمر سجل دفعة', () {
      final intent = ArabicInvoiceParser.parse('سجل دفعة 500 ريال من أحمد');
      expect(intent.kind, IntentKind.recordPayment);
      expect(intent.paymentAmount, 500);
      expect(intent.paymentClient, contains('أحمد'));
    });

    test('أمر كشف حساب', () {
      final intent = ArabicInvoiceParser.parse('كشف حساب مؤسسة النور');
      expect(intent.kind, IntentKind.makeStatement);
      expect(intent.clientName, 'مؤسسة النور');
    });

    test('أمر كرر آخر فاتورة', () {
      expect(
        ArabicInvoiceParser.parse('كرر آخر فاتورة').kind,
        IntentKind.repeatLast,
      );
      final forClient = ArabicInvoiceParser.parse('كرر آخر فاتورة لمحمد علي');
      expect(forClient.kind, IntentKind.repeatLastForClient);
      expect(forClient.clientName, contains('محمد'));
    });

    test('أمر بدون ضريبة', () {
      expect(ArabicInvoiceParser.parse('بدون ضريبة').kind, IntentKind.noVat);
    });

    test('أمر غير مفهوم يعطي رسالة', () {
      final intent = ArabicInvoiceParser.parse('جملة عشوائية غير واضحة');
      expect(intent.kind, IntentKind.unknown);
      expect(intent.issues, isNotEmpty);
    });

    test('خصم داخل الجملة', () {
      final intent = ArabicInvoiceParser.parse(
        'أنشئ فاتورة لخالد، 3 كرتون مياه، خصم 50',
      );
      expect(intent.kind, IntentKind.createInvoice);
      expect(intent.discount, 50);
    });
  });

  group('محلل نص OCR', () {
    const sample = '''
فاتورة رقم: 1234
التاريخ: 2026/05/01
اسم العميل: مؤسسة النور
المورد: شركة التوريدات
الصنف  الكمية  السعر  الاجمالي
1. سكر أبيض  10  5  50
2. أرز بسمتي  5  12  60
الخصم: 5
ضريبة القيمة المضافة 15%: 15.75
الإجمالي النهائي: 120.75
''';

    test('استخراج الترويسة كاملة', () {
      final d = OcrInvoiceParser.parse(sample);
      expect(d.clientName, 'مؤسسة النور');
      expect(d.supplierName, contains('التوريدات'));
      expect(d.invoiceNumber, '1234');
      expect(d.dateIso, '2026-05-01');
      expect(d.total, 120.75);
      expect(d.discount, 5);
    });

    test('استخراج أسطر الأصناف مع فصل الكمية عن السعر', () {
      final d = OcrInvoiceParser.parse(sample);
      expect(d.lines.length, 2);
      expect(d.lines[0].model, 'سكر أبيض');
      expect(d.lines[0].quantity, 10);
      expect(d.lines[0].price, 5);
      expect(d.lines[0].lineTotal, 50);
      expect(d.lines[1].quantity, 5);
    });

    test('السعر غير المقروء يبقى مجهولاً ولا يُحوَّل إلى صفر', () {
      const text = 'اسم العميل: أحمد\n1. لبنة 5 كجم';
      final data = OcrInvoiceParser.parse(text);
      expect(data.lines, hasLength(1));
      expect(data.lines.single.quantity, 5);
      expect(data.lines.single.price, isNull);
    });

    test('ترقيم الصفوف يُحذف من الأسماء', () {
      expect(OcrInvoiceParser.stripRowNumber('1. سكر'), 'سكر');
      expect(OcrInvoiceParser.stripRowNumber('٣- سكر'), 'سكر');
      expect(OcrInvoiceParser.stripRowNumber('01) سكر'), 'سكر');
    });

    test('العناوين لا تتحول لأصناف', () {
      expect(OcrInvoiceParser.isHeaderText('الصنف الكمية السعر'), true);
      expect(OcrInvoiceParser.isHeaderText('سكر أبيض'), false);
    });

    test('تكرار الصفوف يُعلَّم مشبوهاً', () {
      const dup = '''
اسم العميل: أحمد
1. سكر 10 5 50
2. سكر 10 5 50
''';
      final d = OcrInvoiceParser.parse(dup);
      expect(d.lines.length, 2);
      expect(d.lines[1].suspect, true);
    });

    test('الأرقام الهندية تُفك', () {
      expect(OcrInvoiceParser.numbersIn('٥٠ ريال'), [50]);
      expect(OcrInvoiceParser.numbersIn('12.5 كجم'), [12.5]);
    });

    test('تقييم جودة القراءة', () {
      final d = OcrInvoiceParser.parse(sample);
      final q = OcrQuality.score(d);
      expect(q, greaterThan(0.7));
    });

    test('نص فارغ يعطي تحذيرات', () {
      final d = OcrInvoiceParser.parse('');
      expect(d.warnings, isNotEmpty);
      expect(d.lines, isEmpty);
    });
  });

  group('محرك قوائم الجرد بخط اليد', () {
    const sample = '''
الصنف  الكمية  السعر  الاجمالي
1. مياه  24  1  24
2. عصير  12  3  36
3. لبنة ناقصة  5
''';

    test('استخراج الصفوف والترويسة', () {
      final r = HandwritingInventoryParser.parse(sample);
      expect(r.headerColumns, contains('الصنف'));
      expect(r.rows.length, 3);
      expect(r.rows[0].name, 'مياه');
      expect(r.rows[0].quantity, 24);
      expect(r.rows[0].computedTotal, 24);
    });

    test('السطر الناقص يُعلَّم للمراجعة', () {
      final r = HandwritingInventoryParser.parse(sample);
      expect(r.rows[2].needsReview, true);
      expect(r.warnings.any((w) => w.contains('لبنة')), true);
    });

    test('تصحيح ترتيب الأعمدة المقلوبة', () {
      const flipped = '''
الصنف الكمية السعر
1. مياه  24  2  48
2. عصير  3  12
''';
      final r = HandwritingInventoryParser.parse(flipped);
      // في السطر الثاني: 3 ثم 12 — الكمية 3 والسعر 12.
      expect(r.rows[1].quantity, 3);
      expect(r.rows[1].price, 12);
    });
  });

  group('خدمة الباركود', () {
    test('البحث بالباركود', () {
      final catalog = [
        CatalogItemRecord(
          id: 1,
          key: 't:سكر',
          name: 'سكر',
          barcode: '6281000012345',
          defaultPrice: 20,
          saleUnit: 'كيس',
        ),
      ];
      final r = BarcodeService.lookup('6281000012345', catalog);
      expect(r.found, true);
      expect(r.item!.name, 'سكر');
      expect(r.suggestedPrice, 20);
      expect(r.suggestedUnit, 'كيس');
    });

    test('باركود غير معروف يطلب صنفاً جديداً', () {
      final r = BarcodeService.lookup('999999', const []);
      expect(r.found, false);
      expect(r.needsNewItem, true);
    });

    test('أكواد متعددة للصنف الواحد', () {
      final list = BarcodeService.addBarcode('111,222', '333');
      expect(list, ['111', '222', '333']);
      final noDup = BarcodeService.addBarcode('111,222', '111');
      expect(noDup, ['111', '222']);
    });

    test('تنظيف الرموز والفراغات', () {
      expect(BarcodeService.clean(' 62 810 00-1 '), '62810001');
    });
  });
}
