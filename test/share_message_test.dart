import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/utils/share_message.dart';

void main() {
  test('رسالة المشاركة تحوي الرقم والعميل والمتبقي', () {
    final d = InvoiceDoc(
      docNumber: 'FTR-1',
      dateIso: '2026-12-01T10:00:00',
      clientName: 'أحمد',
      currency: 'SAR',
    )..items.add(InvoiceItem(id: 'a', type: 'س', quantity: 2, unitPrice: 50));
    final m = invoiceShareMessage(d, orgName: 'متجري');
    expect(m, contains('FTR-1'));
    expect(m, contains('أحمد'));
    expect(m, contains('المتبقي'));
    expect(m.endsWith('متجري'), isTrue);
  });
}
