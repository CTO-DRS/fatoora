import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/services/editor_provider.dart';

void main() {
  test('مسح الدفعات يصفر أيضًا مبلغ السداد السريع دون قائمة دفعات', () {
    final doc = InvoiceDoc(
      docNumber: 'FTR-1',
      dateIso: DateTime.now().toIso8601String(),
      paidAmount: 45,
    );
    final editor = EditorProvider(doc: doc);

    editor.clearPayments();

    expect(editor.payments, isEmpty);
    expect(doc.paidAmount, 0);
    expect(editor.isDirty, isTrue);
    editor.dispose();
  });
}
