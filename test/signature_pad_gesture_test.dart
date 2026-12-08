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

  testWidgets('عدة خطوط طويلة داخل ورقة داخل قائمة قابلة للتمرير', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: ListView(
              children: [
                TextButton(
                  onPressed: () =>
                      showCustomerSignatureSheet(c, customerName: 'x'),
                  child: const Text('open'),
                ),
                const SizedBox(height: 1500),
              ],
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    final pad = find.byKey(const Key('signature_pad'));
    int count() =>
        (t
                        .widget<CustomPaint>(
                          find.descendant(
                            of: pad,
                            matching: find.byType(CustomPaint),
                          ),
                        )
                        .painter!
                    as dynamic)
                .points
                .length
            as int;
    for (var stroke = 0; stroke < 3; stroke++) {
      final g = await t.startGesture(
        t.getCenter(pad) + Offset(0, stroke * 10.0),
      );
      for (var i = 1; i <= 40; i++) {
        await g.moveBy(Offset(3, i.isEven ? 5 : -4));
        await t.pump(const Duration(milliseconds: 8));
      }
      await g.up();
      await t.pump();
    }
    expect(count(), greaterThanOrEqualTo(3 * 41));
  });
}
