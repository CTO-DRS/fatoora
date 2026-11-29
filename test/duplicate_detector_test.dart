import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/duplicate_detector.dart';
import 'package:fatoora/intelligence/error_guard.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';

InvoiceDoc _doc({
  int? id,
  String name = 'مؤسسة النور',
  String date = '2026-06-10',
  String currency = 'ر.س',
  DocType type = DocType.invoice,
  double price = 100,
}) {
  return InvoiceDoc(
    id: id,
    docNumber: id == null ? 'FTR-NEW' : 'FTR-$id',
    docType: type,
    dateIso: date,
    clientName: name,
    currency: currency,
    items: [
      InvoiceItem(id: 'item-$id', type: 'خدمة', quantity: 1, unitPrice: price),
    ],
  );
}

void main() {
  group('كشف تكرار المستندات المحتمل', () {
    test('يربط اختلافاً بسيطاً في اسم العميل مع تطابق المبلغ واليوم', () {
      final current = _doc(name: 'مؤسسة النور');
      final history = _doc(
        id: 12,
        name: 'مؤسسة النور التجارية',
        date: '2026-06-11',
      );

      final candidate = DuplicateDetector.findPotentialDuplicate(
        current: current,
        existing: [history],
      );

      expect(candidate, isNotNull);
      expect(candidate!.document.id, 12);
      expect(candidate.daysApart, 1);
    });

    test('لا يقارن عملتين مختلفتين حتى لو تطابق المبلغ والعميل', () {
      final candidate = DuplicateDetector.findPotentialDuplicate(
        current: _doc(currency: 'ر.س'),
        existing: [_doc(id: 2, currency: 'USD')],
      );
      expect(candidate, isNull);
    });

    test('لا يعتبر مستنداً من نوع آخر أو بتاريخ بعيد مكرراً', () {
      expect(
        DuplicateDetector.findPotentialDuplicate(
          current: _doc(),
          existing: [_doc(id: 3, type: DocType.quotation)],
        ),
        isNull,
      );
      expect(
        DuplicateDetector.findPotentialDuplicate(
          current: _doc(),
          existing: [_doc(id: 4, date: '2026-06-20')],
        ),
        isNull,
      );
    });

    test('حارس الأخطاء يصدر تحذيراً واضحاً للمرشح القريب', () {
      final current = _doc(name: 'مؤسسة النور');
      final history = _doc(
        id: 15,
        name: 'مؤسسة النور التجارية',
        date: '2026-06-11',
      );
      final context = ErrorGuard.contextFrom([history], 'ر.س');

      final messages = ErrorGuard.inspect(current, context);

      expect(messages.any((m) => m.code == 'possible_duplicate'), isTrue);
      expect(messages.any((m) => m.severity == GuardSeverity.error), isFalse);
    });
  });
}
