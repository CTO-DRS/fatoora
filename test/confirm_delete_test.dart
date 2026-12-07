import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/widgets/confirm_delete.dart';

void main() {
  Future<bool?> run(WidgetTester t, String tap) async {
    bool? result;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: TextButton(
              onPressed: () async =>
                  result = await confirmDelete(c, title: 'حذف'),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.tap(find.text(tap).last);
    await t.pumpAndSettle();
    return result;
  }

  testWidgets('إلغاء يعيد false', (t) async {
    expect(await run(t, 'إلغاء'), isFalse);
  });
  testWidgets('حذف يعيد true', (t) async {
    expect(await run(t, 'حذف'), isTrue);
  });
}
