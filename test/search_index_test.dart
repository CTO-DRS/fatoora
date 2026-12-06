import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/search_engine.dart'
    show SearchKind, GlobalSearchEngine;
import 'package:fatoora/intelligence/search_index.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/models/payment.dart';

InvoiceDoc _doc({
  String number = 'FTR-0001',
  String client = 'مؤسسة النخيل',
  String notes = '',
  String ref = '',
  String currency = 'ر.س',
  double paid = 100.0,
  List<InvoiceItem> items = const [],
  List<PaymentRecord> payments = const [],
}) {
  return InvoiceDoc(
    docNumber: number,
    docType: DocType.invoice,
    dateIso: '2026-12-01T10:00:00.000',
    clientName: client,
    currency: currency,
    notes: notes,
    refNumber: ref,
    paidAmount: paid,
    items: items,
    payments: payments,
    createdAtIso: '2026-12-01T10:00:00.000',
    updatedAtIso: '2026-12-01T10:00:00.000',
  );
}

InvoiceItem _item(
  String type,
  String code, {
  double qty = 1,
  double price = 50,
}) => InvoiceItem(
  id: 'i1',
  code: code,
  type: type,
  quantity: qty,
  unitPrice: price,
);

void main() {
  group('SearchIndex.build — بناء الفهرس', () {
    test('فهرس فارغ لمستندات فارغة', () {
      final index = SearchIndex.build(const []);
      expect(index.isEmpty, isTrue);
      expect(index.size, 0);
    });

    test('فهرس بمستند واحد يحوي خلايا: رقم + عميل', () {
      final index = SearchIndex.build([_doc()]);
      // رقم المستند + اسم العميل = خليتان على الأقل.
      expect(index.size, greaterThanOrEqualTo(2));
      expect(index.isEmpty, isFalse);
    });

    test('فهرس بمستند بأصناف ودفعات يحوي خلايا لكل منها', () {
      final doc = _doc(
        items: [_item('سكر', 'D-001'), _item('أرز', 'D-002')],
        payments: [
          PaymentRecord(
            amount: 50,
            dateIso: '2026-12-01',
            method: PaymentMethod.cash,
          ),
        ],
      );
      final index = SearchIndex.build([doc]);
      // رقم + عميل + صنف1 + صنف2 + دفعة = 5 خلايا.
      expect(index.size, 5);
    });

    test('فهرس مع موردين يضيف خلية لكل مورد', () {
      final index = SearchIndex.build(
        [_doc()],
        suppliers: ['مورد الأرز', 'مورد السكر'],
      );
      // رقم + عميل + مورد1 + مورد2 = 4.
      expect(index.size, 4);
    });

    test('موردون فارغون لا يُضافون', () {
      final index = SearchIndex.build(
        [_doc()],
        suppliers: ['', '  ', 'مورد صالح'],
      );
      // رقم + عميل + مورد صالح = 3.
      expect(index.size, 3);
    });

    test('ملاحظات فارغة لا تُضاف كخلية', () {
      final doc = _doc(notes: '', ref: '');
      final index = SearchIndex.build([doc]);
      // رقم + عميل فقط (لا ملاحظة).
      expect(index.size, 2);
    });

    test('عميل فارغ لا يُضاف كخلية', () {
      final doc = _doc(client: '');
      final index = SearchIndex.build([doc]);
      // رقم فقط.
      expect(index.size, 1);
    });
  });

  group('SearchIndex.search — بحث أساسي', () {
    test('استعلام فارغ يعيد قائمة فارغة', () {
      final index = SearchIndex.build([_doc()]);
      expect(index.search(''), isEmpty);
      expect(index.search('   '), isEmpty);
    });

    test('بحث برقم المستند', () {
      final index = SearchIndex.build([_doc(number: 'FTR-0042')]);
      final results = index.search('FTR-0042');
      expect(results, isNotEmpty);
      expect(results.first.kind, SearchKind.doc);
      expect(results.first.docNumber, 'FTR-0042');
    });

    test('بحث باسم العميل', () {
      final index = SearchIndex.build([_doc(client: 'مؤسسة النخيل')]);
      final results = index.search('النخيل');
      expect(results, isNotEmpty);
      expect(results.first.kind, SearchKind.client);
      expect(results.first.title, contains('النخيل'));
    });

    test('بحث باسم الصنف', () {
      final doc = _doc(items: [_item('سكر أبيض', 'D-001')]);
      final index = SearchIndex.build([doc]);
      final results = index.search('سكر');
      expect(results, isNotEmpty);
      expect(results.first.kind, SearchKind.item);
      expect(results.first.title, contains('سكر'));
    });

    test('بحث بملاحظة المستند', () {
      final doc = _doc(notes: 'توصيل عاجل', ref: 'REF-99');
      final index = SearchIndex.build([doc]);
      final results = index.search('توصيل');
      expect(results, isNotEmpty);
      expect(results.first.kind, SearchKind.note);
    });

    test('بحث برقم مرجعي', () {
      final doc = _doc(ref: 'REF-1234');
      final index = SearchIndex.build([doc]);
      final results = index.search('REF-1234');
      expect(results, isNotEmpty);
      expect(results.first.kind, SearchKind.note);
    });

    test('بحث بمورد', () {
      final index = SearchIndex.build([_doc()], suppliers: ['مؤسسة التوزيع']);
      final results = index.search('التوزيع');
      expect(results, isNotEmpty);
      expect(results.first.kind, SearchKind.supplier);
    });

    test('بحث بدفعة', () {
      final doc = _doc(
        payments: [
          PaymentRecord(
            amount: 250,
            dateIso: '2026-12-01',
            method: PaymentMethod.card,
            note: 'دفعة شبكة',
          ),
        ],
      );
      final index = SearchIndex.build([doc]);
      final results = index.search('دفعة شبكة');
      expect(results, isNotEmpty);
      expect(results.first.kind, SearchKind.payment);
    });
  });

  group('SearchIndex.search — تطبيع وأرقام', () {
    test('أرقام عربية وهندية تُطبع وتُطابق', () {
      final doc = _doc(number: 'FTR-1234');
      final index = SearchIndex.build([doc]);
      // أرقام عربية ١٢٣٤.
      expect(index.search('FTR-١٢٣٤'), isNotEmpty);
      // أرقام هندية ١٢٣٤.
      expect(index.search('FTR-١٢٣٤'), isNotEmpty);
    });

    test('تطبيع الهمزات والتاء المربوطة', () {
      final doc = _doc(client: 'مؤسسة النخيل');
      final index = SearchIndex.build([doc]);
      // «مؤسسة» بلا همزة = «مؤسسة».
      expect(index.search('موسسة النخيل'), isNotEmpty);
    });

    test('غير حساس لحالة الأحرف الإنجليزية', () {
      final doc = _doc(number: 'FTR-0042');
      final index = SearchIndex.build([doc]);
      expect(index.search('ftr-0042'), isNotEmpty);
      expect(index.search('FTR-0042'), isNotEmpty);
    });
  });

  group('SearchIndex.search — ترتيب ودرجات', () {
    test('تطابق تام أعلى من احتواء', () {
      final docs = [
        _doc(number: 'FTR-0042', client: 'سكر'),
        _doc(number: 'FTR-0099', client: 'سكر أبيض'),
      ];
      final index = SearchIndex.build(docs);
      final results = index.search('سكر');
      // «سكر» تطابق تام (1.0) أعلى من «سكر أبيض» احتواء (0.75).
      expect(results, isNotEmpty);
      expect(results.first.title, 'سكر');
    });

    test('بداية النص أعلى من احتواء', () {
      final docs = [
        _doc(number: 'FTR-0001', client: 'سكر أبيض'),
        _doc(number: 'FTR-0002', client: 'أبيض سكر'),
      ];
      final index = SearchIndex.build(docs);
      final results = index.search('سكر');
      // «سكر أبيض» يبدأ بـ «سكر» (0.9) أعلى من «أبيض سكر» احتواء (0.75).
      expect(results.first.title, 'سكر أبيض');
    });

    test('النتائج مرتبة تنازلياً بالدرجة', () {
      final docs = [
        _doc(number: 'FTR-0001', client: 'سكر'),
        _doc(number: 'FTR-0002', client: 'سكر أبيض'),
        _doc(number: 'FTR-0003', client: 'أبيض سكر'),
      ];
      final index = SearchIndex.build(docs);
      final results = index.search('سكر');
      // درجات تنازلية.
      for (var i = 1; i < results.length; i++) {
        expect(
          results[i - 1].score,
          greaterThanOrEqualTo(results[i].score),
          reason: 'النتائج غير مرتبة',
        );
      }
    });

    test('limit يحصر عدد النتائج', () {
      final docs = [
        for (var i = 0; i < 20; i++)
          _doc(number: 'FTR-${i.toString().padLeft(4, '0')}', client: 'سكر $i'),
      ];
      final index = SearchIndex.build(docs);
      final results = index.search('سكر', limit: 5);
      expect(results.length, lessThanOrEqualTo(5));
    });
  });

  group('SearchIndex — توافق مع GlobalSearchEngine', () {
    test('نفس الاستعلام يعطي نفس عدد النتائج والترتيب', () {
      final docs = [
        _doc(
          number: 'FTR-0042',
          client: 'مؤسسة النخيل',
          items: [_item('سكر', 'D-001')],
        ),
        _doc(number: 'FTR-0099', client: 'سكر', items: [_item('أرز', 'D-002')]),
      ];
      final index = SearchIndex.build(docs);
      final indexed = index.search('سكر');
      final direct = GlobalSearchEngine.search('سكر', docs: docs);
      expect(indexed.length, direct.length);
      for (var i = 0; i < indexed.length; i++) {
        expect(indexed[i].kind, direct[i].kind, reason: 'اختلاف النوع عند $i');
        expect(
          indexed[i].title,
          direct[i].title,
          reason: 'اختلاف العنوان عند $i',
        );
        // الدرجات قريبة (نفس المنطق، قد تكون متطابقة تماماً).
        expect(
          (indexed[i].score - direct[i].score).abs(),
          lessThan(0.01),
          reason: 'اختلاف الدرجة عند $i',
        );
      }
    });

    test('توافق: بحث برقم مستند', () {
      final docs = [_doc(number: 'FTR-0042')];
      final index = SearchIndex.build(docs);
      final indexed = index.search('FTR-0042');
      final direct = GlobalSearchEngine.search('FTR-0042', docs: docs);
      expect(indexed.length, direct.length);
      expect(indexed.first.kind, direct.first.kind);
      expect(indexed.first.docNumber, direct.first.docNumber);
    });

    test('توافق: بحث بلا نتائج', () {
      final docs = [_doc(number: 'FTR-0042', client: 'عميل')];
      final index = SearchIndex.build(docs);
      expect(index.search('XYZ غير موجود'), isEmpty);
      expect(GlobalSearchEngine.search('XYZ غير موجود', docs: docs), isEmpty);
    });
  });

  group('SearchIndex — حتمية', () {
    test('بناء مرتين يعطي نفس الحجم', () {
      final docs = [
        _doc(
          number: 'FTR-0001',
          client: 'عميل 1',
          items: [_item('صنف', 'D-1')],
        ),
        _doc(number: 'FTR-0002', client: 'عميل 2'),
      ];
      final i1 = SearchIndex.build(docs);
      final i2 = SearchIndex.build(docs);
      expect(i1.size, i2.size);
    });

    test('بحث مرتين يعطي نفس النتائج', () {
      final index = SearchIndex.build([
        _doc(number: 'FTR-0001', client: 'سكر'),
      ]);
      final r1 = index.search('سكر');
      final r2 = index.search('سكر');
      expect(r1.length, r2.length);
      for (var i = 0; i < r1.length; i++) {
        expect(r1[i].title, r2[i].title);
        expect(r1[i].score, r2[i].score);
      }
    });
  });

  group('SearchIndex — سيناريوهات حجم كبير', () {
    test('100 مستند بـ 5 أصناف لكل منها = 700+ خلية', () {
      final docs = [
        for (var d = 0; d < 100; d++)
          _doc(
            number: 'FTR-${d.toString().padLeft(4, '0')}',
            client: 'عميل $d',
            items: [for (var i = 0; i < 5; i++) _item('صنف $i', 'D-${d}_$i')],
          ),
      ];
      final index = SearchIndex.build(docs);
      // 100 مستند × (رقم + عميل + 5 أصناف) = 700 خلية.
      expect(index.size, 700);
      // بحث سريع رغم الحجم.
      final results = index.search('صنف 3');
      expect(results, isNotEmpty);
    });

    test('بحث في 1000 مستند سريع ويحترم limit', () {
      final docs = [
        for (var d = 0; d < 1000; d++)
          _doc(
            number: 'FTR-${d.toString().padLeft(4, '0')}',
            client: 'عميل $d',
          ),
      ];
      final index = SearchIndex.build(docs);
      // 1000 مستند × 2 = 2000 خلية.
      expect(index.size, 2000);
      final results = index.search('عميل', limit: 20);
      expect(results.length, lessThanOrEqualTo(20));
    });
  });
}
