import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/screens/customer_signature_sheet.dart';

void main() {
  testWidgets('رسم داخل الورقة السفلية يسجل الحبر ويفعّل الحفظ', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  showCustomerSignatureSheet(c, customerName: 'اختبار'),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    FilledButton save() => t.widget<FilledButton>(find.byType(FilledButton));
    expect(save().onPressed, isNull);
    final pad = find.byKey(const Key('signature_pad'));
    final c = t.getCenter(pad);
    final g = await t.startGesture(c);
    for (var i = 1; i <= 8; i++) {
      await g.moveBy(Offset(6.0 * i, -9.0 * i)); // سحب عمودي غالباً
      await t.pump();
    }
    await g.up();
    await t.pumpAndSettle();
    expect(save().onPressed, isNotNull);
  });
}
