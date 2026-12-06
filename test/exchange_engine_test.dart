/// اختبارات: محرك الاستبدال (البند 11) — نقي بلا جهاز.
library;

import 'package:fatoora/commerce/exchange_engine.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:flutter_test/flutter_test.dart';

InvoiceDoc _invoice({
  required String number,
  required String client,
  required double net,
  double vat = 15,
  List<InvoiceItem>? items,
}) {
  final doc = InvoiceDoc(
    docNumber: number,
    docType: DocType.invoice,
    dateIso: '2026-12-01T09:00:00.000',
    clientName: client,
    currency: 'SAR',
    vatRate: vat,
    items:
        items ??
        [InvoiceItem(id: 'i', type: 'قميص', quantity: 1, unitPrice: net)],
  );
  doc.id = 100;
  return doc;
}

void main() {
  group('ExchangeEngine.build', () {
    test('استبدال متساوٍ (نفس السعر): فرق 0، لا دفع', () {
      final src = _invoice(number: 'FTR-1', client: 'عميل', net: 100);
      final result = ExchangeEngine.build(
        ExchangeRequest(
          sourceInvoice: src,
          returnedItemIndex: 0,
          replacementName: 'قميص آخر',
          replacementPrice: 100,
          replacementQuantity: 1,
        ),
      );
      expect(result.creditNote.docType, DocType.creditNote);
      expect(result.creditNote.sourceDocId, 100);
      expect(result.creditNote.items.single.type, 'قميص');
      expect(result.creditNote.items.single.quantity, 1);
      expect(result.creditNote.items.single.unitPrice, 100);
      expect(result.newInvoice.docType, DocType.invoice);
      expect(result.newInvoice.items.single.type, 'قميص آخر');
      expect(result.newInvoice.items.single.unitPrice, 100);
      expect(result.priceDifference, 0);
      expect(result.customerPays, 0);
    });

    test('استبدال بأغلى: العميل يدفع الفرق + ضريبته', () {
      final src = _invoice(number: 'FTR-2', client: 'عميل', net: 100);
      final result = ExchangeEngine.build(
        ExchangeRequest(
          sourceInvoice: src,
          returnedItemIndex: 0,
          replacementName: 'قميص فاخر',
          replacementPrice: 150,
          replacementQuantity: 1,
        ),
      );
      expect(result.priceDifference, 50);
      // ضريبة 15% على 50 = 7.5، العميل يدفع 57.5.
      expect(result.customerPays, closeTo(57.5, 0.001));
      expect(result.newInvoice.paidAmount, result.newInvoice.grandTotal);
    });

    test('استبدال بأرخص: فرق سالب، لا دفع من العميل', () {
      final src = _invoice(number: 'FTR-3', client: 'عميل', net: 200);
      final result = ExchangeEngine.build(
        ExchangeRequest(
          sourceInvoice: src,
          returnedItemIndex: 0,
          replacementName: 'قميص بسيط',
          replacementPrice: 80,
          replacementQuantity: 1,
        ),
      );
      expect(result.priceDifference, -120);
      expect(result.customerPays, 0);
      // الفاتورة الجديدة بلا دفع (الرصيد يُدار منفصلاً).
      expect(result.newInvoice.paidAmount, 0);
    });

    test('استبدال بكمية مختلفة', () {
      final src = _invoice(
        number: 'FTR-4',
        client: 'عميل',
        net: 0,
        items: [InvoiceItem(id: 'i', type: 'حذاء', quantity: 2, unitPrice: 50)],
      );
      final result = ExchangeEngine.build(
        ExchangeRequest(
          sourceInvoice: src,
          returnedItemIndex: 0,
          replacementName: 'صندل',
          replacementPrice: 30,
          replacementQuantity: 3,
        ),
      );
      // المُعاد: 2×50 = 100، البديل: 3×30 = 90، فرق = -10.
      expect(result.priceDifference, -10);
      expect(result.creditNote.items.single.quantity, 2);
      expect(result.newInvoice.items.single.quantity, 3);
    });

    test('فهرس خارج النطاق يرمي ArgumentError', () {
      final src = _invoice(number: 'FTR-5', client: 'عميل', net: 100);
      expect(
        () => ExchangeEngine.build(
          ExchangeRequest(
            sourceInvoice: src,
            returnedItemIndex: 5,
            replacementName: 'بديل',
            replacementPrice: 100,
          ),
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('الإشعار الدائن مرتبط بالفاتورة المصدر (sourceDocId)', () {
      final src = _invoice(number: 'FTR-6', client: 'عميل', net: 100);
      final result = ExchangeEngine.build(
        ExchangeRequest(
          sourceInvoice: src,
          returnedItemIndex: 0,
          replacementName: 'بديل',
          replacementPrice: 100,
        ),
      );
      expect(result.creditNote.sourceDocId, 100);
      expect(result.newInvoice.sourceDocId, isNull);
    });

    test('السبب يُسجّل في ملاحظات المستندين', () {
      final src = _invoice(number: 'FTR-7', client: 'عميل', net: 100);
      final result = ExchangeEngine.build(
        ExchangeRequest(
          sourceInvoice: src,
          returnedItemIndex: 0,
          replacementName: 'بديل',
          replacementPrice: 100,
          reason: 'مقاس خاطئ',
        ),
      );
      expect(result.creditNote.notes, 'مقاس خاطئ');
      expect(result.newInvoice.notes, 'مقاس خاطئ');
    });

    test('الصنف المُعاد يحتفظ بالكود والوحدة', () {
      final src = _invoice(
        number: 'FTR-8',
        client: 'عميل',
        net: 0,
        items: [
          InvoiceItem(
            id: 'i',
            type: 'كتاب',
            quantity: 1,
            unitPrice: 50,
            code: 'BK-001',
            unit: 'نسخة',
          ),
        ],
      );
      final result = ExchangeEngine.build(
        ExchangeRequest(
          sourceInvoice: src,
          returnedItemIndex: 0,
          replacementName: 'كتاب آخر',
          replacementPrice: 50,
        ),
      );
      expect(result.creditNote.items.single.code, 'BK-001');
      expect(result.creditNote.items.single.unit, 'نسخة');
    });

    test('نسبة الضريبة تُورّث من الفاتورة المصدر', () {
      final src = _invoice(number: 'FTR-9', client: 'عميل', net: 100, vat: 0);
      final result = ExchangeEngine.build(
        ExchangeRequest(
          sourceInvoice: src,
          returnedItemIndex: 0,
          replacementName: 'بديل',
          replacementPrice: 150,
        ),
      );
      // ضريبة 0 → العميل يدفع الفرق فقط (50).
      expect(result.creditNote.vatRate, 0);
      expect(result.newInvoice.vatRate, 0);
      expect(result.customerPays, 50);
    });
  });
}
