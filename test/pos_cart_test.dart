import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/screens/pos_screen.dart';

void main() {
  test('السلة تجمع الكميات وتحسب الخصم والضريبة', () {
    final c = PosCart();
    c.add('مرآة', 55);
    c.add('مرآة', 55);
    c.add('خاتم', 10);
    expect(c.subtotal, 120);
    c.discount = 20;
    c.vatRate = 15;
    expect(c.net, 100);
    expect(c.grand, 115);
    c.changeQty(c.lines.first, -2);
    expect(c.lines.length, 1);
  });

  test('الدفع النقدي يسجل دفعة والآجل لا', () {
    final c = PosCart()..add('صنف', 40);
    final cash = c.toDoc(currency: 'SAR', mode: PosPayMode.cash);
    expect(cash.paidAmount, 40);
    expect(cash.payments.length, 1);
    final credit = c.toDoc(currency: 'SAR', mode: PosPayMode.credit);
    expect(credit.paidAmount, 0);
    expect(credit.payments, isEmpty);
    expect(credit.clientName, 'عميل نقدي');
  });
}
