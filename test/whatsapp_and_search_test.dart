/// اختبارات البحث السريع وخدمة فاتورة واتساب.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/commerce/quick_item_search.dart';
import 'package:fatoora/commerce/product_card_composer.dart';
import 'package:fatoora/models/catalog_item.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/services/whatsapp_invoice_service.dart';

const String _now = '2026-12-01T12:00:00.000';

void main() {
  group('QuickItemSearch — findByCodeOrBarcode', () {
    final catalog = [
      CatalogItemRecord(
        key: 't:خاتم',
        name: 'خاتم ذهب',
        code: 'R001',
        barcode: '6290001',
        defaultPrice: 1500,
      ),
      CatalogItemRecord(
        key: 't:ساعة',
        name: 'ساعة يد',
        code: 'W002',
        barcode: '6290002',
        defaultPrice: 800,
      ),
      CatalogItemRecord(
        key: 't:سلسلة',
        name: 'سلسلة فضة',
        code: 'N003',
        barcode: '',
      ),
    ];

    test('تطابق تام بالباركود', () {
      final r = QuickItemSearch.findByCodeOrBarcode(catalog, '6290001');
      expect(r, isNotNull);
      expect(r!.name, 'خاتم ذهب');
    });

    test('تطابق تام بالكود', () {
      final r = QuickItemSearch.findByCodeOrBarcode(catalog, 'W002');
      expect(r, isNotNull);
      expect(r!.name, 'ساعة يد');
    });

    test('بادئة باركود', () {
      final r = QuickItemSearch.findByCodeOrBarcode(catalog, '629000');
      expect(r, isNotNull);
      expect(r!.barcode, '6290001');
    });

    test('بادئة كود', () {
      final r = QuickItemSearch.findByCodeOrBarcode(catalog, 'R00');
      expect(r, isNotNull);
      expect(r!.code, 'R001');
    });

    test('لا تطابق → null', () {
      expect(QuickItemSearch.findByCodeOrBarcode(catalog, 'XYZ'), isNull);
    });

    test('نص فارغ → null', () {
      expect(QuickItemSearch.findByCodeOrBarcode(catalog, ''), isNull);
      expect(QuickItemSearch.findByCodeOrBarcode(catalog, '   '), isNull);
    });

    test('حالة الأحرف لا تهم', () {
      final r = QuickItemSearch.findByCodeOrBarcode(catalog, 'r001');
      expect(r, isNotNull);
      expect(r!.code, 'R001');
    });
  });

  group('QuickItemSearch — search', () {
    final catalog = [
      CatalogItemRecord(
        key: 't:خاتم',
        name: 'خاتم ذهب',
        code: 'R001',
        barcode: '6291',
      ),
      CatalogItemRecord(
        key: 't:خاتم فضة',
        name: 'خاتم فضة',
        code: 'R002',
        barcode: '6292',
      ),
      CatalogItemRecord(
        key: 't:ساعة',
        name: 'ساعة يد',
        code: 'W001',
        barcode: '6293',
      ),
    ];

    test('بحث "خاتم" يطابق الاسمين', () {
      final results = QuickItemSearch.search(catalog, 'خاتم');
      expect(results.length, 2);
      expect(results.every((r) => r.name.contains('خاتم')), isTrue);
    });

    test('تطابق الباركود ي outranks الاسم', () {
      final results = QuickItemSearch.search(catalog, '6291');
      expect(results.first.code, 'R001');
    });

    test('حد النتائج (limit)', () {
      final results = QuickItemSearch.search(catalog, 'خاتم', limit: 1);
      expect(results.length, 1);
    });

    test('نص فارغ → قائمة فارغة', () {
      expect(QuickItemSearch.search(catalog, ''), isEmpty);
    });
  });

  group('QuickItemSearch — looksLikeBarcode', () {
    test('أرقام', () {
      expect(QuickItemSearch.looksLikeBarcode('6291234567890'), isTrue);
    });
    test('أحرف لاتينية وأرقام', () {
      expect(QuickItemSearch.looksLikeBarcode('ABC123'), isTrue);
    });
    test('عربي → false', () {
      expect(QuickItemSearch.looksLikeBarcode('خاتم'), isFalse);
    });
    test('قصير جداً → false', () {
      expect(QuickItemSearch.looksLikeBarcode('123'), isFalse);
    });
  });

  group('WhatsAppInvoiceService — compose (نص)', () {
    test('يبني نصاً بهوية المتجر ورقم الفاتورة والأصناف', () async {
      final doc = InvoiceDoc(
        docNumber: 'FTR-0001',
        docType: DocType.invoice,
        dateIso: '2026-12-01',
        clientName: 'محمد أحمد',
        currency: 'SAR',
        createdAtIso: _now,
        updatedAtIso: _now,
      );
      doc.items.add(
        InvoiceItem(
          id: InvoiceItem.newId(),
          type: 'خاتم ذهب',
          quantity: 2,
          unitPrice: 1500,
        ),
      );
      doc.items.add(
        InvoiceItem(
          id: InvoiceItem.newId(),
          type: 'ساعة يد',
          quantity: 1,
          unitPrice: 800,
        ),
      );
      doc.vatRate = 15;
      const store = StoreCardIdentity(
        name: 'مجوهرات النور',
        phone: '0551234567',
      );
      final result = await WhatsAppInvoiceService.compose(
        doc: doc,
        catalog: const [],
        store: store,
        maxImages: 0,
      );
      expect(result.text, contains('مجوهرات النور'));
      expect(result.text, contains('0551234567'));
      expect(result.text, contains('FTR-0001'));
      expect(result.text, contains('محمد أحمد'));
      expect(result.text, contains('خاتم ذهب'));
      expect(result.text, contains('ساعة يد'));
      expect(result.text, contains('الإجمالي'));
      expect(result.imagePaths, isEmpty, reason: 'maxImages=0');
    });

    test('يعمل بلا أصناف', () async {
      final doc = InvoiceDoc(
        docNumber: 'FTR-0002',
        docType: DocType.invoice,
        dateIso: '2026-12-01',
        currency: 'SAR',
        createdAtIso: _now,
        updatedAtIso: _now,
      );
      const store = StoreCardIdentity();
      final result = await WhatsAppInvoiceService.compose(
        doc: doc,
        catalog: const [],
        store: store,
      );
      expect(result.text, isNotEmpty);
      expect(result.text, contains('FTR-0002'));
    });

    test('يعرض المدفوع والمتبقي عند السداد الجزئي', () async {
      final doc = InvoiceDoc(
        docNumber: 'FTR-0003',
        docType: DocType.invoice,
        dateIso: '2026-12-01',
        currency: 'SAR',
        createdAtIso: _now,
        updatedAtIso: _now,
      );
      doc.items.add(
        InvoiceItem(
          id: InvoiceItem.newId(),
          type: 'منتج',
          quantity: 1,
          unitPrice: 1000,
        ),
      );
      doc.paidAmount = 400;
      const store = StoreCardIdentity();
      final result = await WhatsAppInvoiceService.compose(
        doc: doc,
        catalog: const [],
        store: store,
      );
      expect(result.text, contains('المدفوع'));
      expect(result.text, contains('المتبقي'));
      expect(result.text, contains('600'));
    });

    test('يعرض "مدفوعة بالكامل" عند السداد الكامل', () async {
      final doc = InvoiceDoc(
        docNumber: 'FTR-0004',
        docType: DocType.invoice,
        dateIso: '2026-12-01',
        currency: 'SAR',
        createdAtIso: _now,
        updatedAtIso: _now,
      );
      doc.items.add(
        InvoiceItem(
          id: InvoiceItem.newId(),
          type: 'منتج',
          quantity: 1,
          unitPrice: 500,
        ),
      );
      doc.paidAmount = 500;
      const store = StoreCardIdentity();
      final result = await WhatsAppInvoiceService.compose(
        doc: doc,
        catalog: const [],
        store: store,
      );
      expect(result.text, contains('مدفوعة بالكامل'));
    });
  });
}
