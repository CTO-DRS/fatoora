/// اختبارات: خدمة رمز الدفع (البند 11) — نقي بلا جهاز.
library;

import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/services/payment_qr_service.dart';
import 'package:flutter_test/flutter_test.dart';

InvoiceDoc _inv({
  required String number,
  required double net,
  double paid = 0,
  double vat = 15,
  String client = 'عميل',
  String currency = 'SAR',
  String? dueIso,
}) {
  return InvoiceDoc(
    docNumber: number,
    docType: DocType.invoice,
    dateIso: '2026-12-01T09:00:00.000',
    clientName: client,
    currency: currency,
    vatRate: vat,
    paidAmount: paid,
    dueDateIso: dueIso,
    items: [InvoiceItem(id: 'i', type: 'صنف', quantity: 1, unitPrice: net)],
  );
}

void main() {
  group('PaymentQrService.buildPaymentPayload', () {
    test('يحتوي البادئة ورقم الفاتورة والمبلغ', () {
      final doc = _inv(number: 'FTR-100', net: 200, paid: 0);
      final payload = PaymentQrService.buildPaymentPayload(
        doc,
        orgName: 'متجر النور',
      );
      expect(payload.startsWith('FAT:PAY|'), isTrue);
      expect(payload, contains('org:متجر النور'));
      expect(payload, contains('inv:FTR-100'));
      expect(payload, contains('amount:230')); // 200 + 15% = 230
      expect(payload, contains('cur:SAR'));
      expect(payload, contains('remaining:230'));
    });

    test('فاتورة مسدّدة لا تضيف remaining', () {
      final doc = _inv(
        number: 'FTR-101',
        net: 100,
        paid: 115,
      ); // grandTotal = 115
      final payload = PaymentQrService.buildPaymentPayload(doc);
      expect(payload, isNot(contains('remaining')));
    });

    test('تاريخ الاستحقاق يُضمَّن إن وُجد', () {
      final doc = _inv(
        number: 'FTR-102',
        net: 50,
        dueIso: '2026-12-15T09:00:00.000',
      );
      final payload = PaymentQrService.buildPaymentPayload(doc);
      expect(payload, contains('due:'));
    });

    test('الفاصل | يُحوَّل في اسم المؤسسة لتفادي كسر الحمولة', () {
      final doc = _inv(number: 'FTR-103', net: 10);
      final payload = PaymentQrService.buildPaymentPayload(doc, orgName: 'أ|ب');
      expect(payload, contains('org:أ/ب'));
      // عدد الحقول = البادئة + الحقول المنطقية فقط.
    });

    test('فاتورة بدون عميل لا تضيف client', () {
      final doc = _inv(number: 'FTR-104', net: 10, client: '');
      final payload = PaymentQrService.buildPaymentPayload(doc);
      expect(payload, isNot(contains('client:')));
    });
  });

  group('PaymentQrService.paymentShareMessage', () {
    test('رسالة كاملة فيها المبلغ والمتبقي', () {
      final doc = _inv(number: 'FTR-200', net: 100, paid: 30);
      final msg = PaymentQrService.paymentShareMessage(
        doc,
        orgName: 'متجر النور',
      );
      expect(msg, contains('السلام عليكم عميل'));
      expect(msg, contains('FTR-200'));
      expect(msg, contains('المبلغ: 115.00 SAR'));
      expect(msg, contains('المتبقي: 85.00 SAR'));
      expect(msg, contains('امسح رمز الدفع'));
      expect(msg, contains('متجر النور'));
    });

    test('فاتورة مسدّدة لا تضيف المتبقي', () {
      final doc = _inv(
        number: 'FTR-201',
        net: 100,
        paid: 115,
      ); // grandTotal = 115
      final msg = PaymentQrService.paymentShareMessage(doc);
      expect(msg, isNot(contains('المتبقي')));
    });
  });
}
