import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/business_query_engine.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';

InvoiceDoc _inv({
  String number = 'FTR-0001',
  String date = '2026-12-01T10:00:00.000',
  String client = 'عميل',
  double total = 100,
  List<InvoiceItem> items = const [],
}) {
  return InvoiceDoc(
    docNumber: number,
    docType: DocType.invoice,
    dateIso: date,
    clientName: client,
    currency: 'ر.س',
    paidAmount: total,
    items: items.isNotEmpty
        ? items
        : [InvoiceItem(id: 'i', code: 'D', type: 'صنف', quantity: 1, unitPrice: total)],
    createdAtIso: date,
    updatedAtIso: date,
  );
}

void main() {
  final docs = [
    _inv(client: 'محمد', date: '2026-11-28T10:00:00.000', total: 500,
      items: [InvoiceItem(id: 'i', code: 'D', type: 'سكر', quantity: 5, unitPrice: 50)]),
    _inv(client: 'أحمد', date: '2026-11-20T10:00:00.000', total: 300,
      items: [InvoiceItem(id: 'i', code: 'D', type: 'شاي', quantity: 3, unitPrice: 50)]),
    _inv(client: 'سعيد', date: '2026-06-01T10:00:00.000', total: 200,
      items: [InvoiceItem(id: 'i', code: 'D', type: 'سكر', quantity: 2, unitPrice: 50)]),
  ];

  group('BusinessQueryEngine — query', () {
    test('توقعات الشهر', () {
      final r = BusinessQueryEngine.query('ما توقعات الشهر؟', docs: docs);
      expect(r.type, BusinessQueryType.forecast);
      expect(r.answer, contains('توقعات'));
      expect(r.confidence, greaterThan(0.5));
    });

    test('أفضل العملاء', () {
      final r = BusinessQueryEngine.query('من أفضل عملائي؟', docs: docs);
      expect(r.type, BusinessQueryType.topCustomers);
      expect(r.answer, isNotEmpty);
    });

    test('ربحية', () {
      final r = BusinessQueryEngine.query('ما أكثر صنف ربحية؟', docs: docs);
      expect(r.type, BusinessQueryType.topProfit);
      expect(r.answer, contains('سكر'));
    });

    test('تنبيهات', () {
      final r = BusinessQueryEngine.query('هل هناك تنبيهات؟', docs: docs, now: DateTime(2026, 12, 1));
      expect(r.type, BusinessQueryType.alerts);
      expect(r.answer, isNotEmpty);
    });

    test('تسعير', () {
      final r = BusinessQueryEngine.query('ما السعر المقترح؟', docs: docs);
      expect(r.type, BusinessQueryType.pricingSuggestion);
      expect(r.answer, isNotEmpty);
    });

    test('موسمية', () {
      final r = BusinessQueryEngine.query('ما الأنماط الموسمية؟', docs: docs);
      expect(r.type, BusinessQueryType.seasonalPatterns);
      expect(r.answer, isNotEmpty);
    });

    test('ملخص عام', () {
      final r = BusinessQueryEngine.query('كيف الحال؟', docs: docs);
      expect(r.type, BusinessQueryType.general);
      expect(r.answer, contains('ملخص'));
    });

    test('غير مفهوم', () {
      final r = BusinessQueryEngine.query('مرحبا', docs: docs);
      expect(r.type, BusinessQueryType.unknown);
      expect(r.confidence, lessThan(0.5));
    });

    test('تطبيع الهمزات: أفضل', () {
      final r = BusinessQueryEngine.query('من أفضل عملائي؟', docs: docs);
      expect(r.type, BusinessQueryType.topCustomers);
    });
  });

  group('BusinessQueryType — labels', () {
    test('كل نوع له label', () {
      for (final t in BusinessQueryType.values) {
        expect(t.label, isNotEmpty);
      }
    });
  });
}
