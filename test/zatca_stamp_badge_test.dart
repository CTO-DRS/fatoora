import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/models/catalog_item.dart';
import 'package:fatoora/models/customer.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/services/invoices_provider.dart';
import 'package:fatoora/widgets/invoice_card.dart';

/// اختبارات شارة ختم زاتكا على بطاقة المستند وفلاترها (v0.3.2):
/// الشارتان «مختومة» و«مبلّغة» على البطاقة، وحبّة الفلترة
/// DocFilter.zatca التي تعرض المستندات المختومة فقط.

class _FakeDbHelper extends Fake implements DbHelper {
  _FakeDbHelper({this.documents = const []});

  final List<InvoiceDoc> documents;

  @override
  Future<List<InvoiceDoc>> getAllInvoices() async => documents;

  @override
  Future<List<CustomerRecord>> getCustomers() async => <CustomerRecord>[];

  @override
  Future<List<CatalogItemRecord>> getCatalogItems() async =>
      <CatalogItemRecord>[];
}

InvoiceDoc _doc({
  int? id,
  String number = 'FTR-0001',
  bool stamped = false,
  bool reported = false,
}) {
  final d = InvoiceDoc(
    id: id,
    docNumber: number,
    dateIso: '2026-06-10',
    clientName: 'عميل تجريبي',
    currency: 'ر.س',
    items: [
      InvoiceItem(id: 'i-$number', type: 'خدمة', quantity: 1, unitPrice: 100),
    ],
    zatcaUuid: stamped ? 'uuid-$number' : '',
    zatcaQr: stamped ? 'QR-$number' : '',
    zatcaReportStatus: reported ? 'REPORTED' : '',
  );
  return d;
}

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  group('شارة الختم على بطاقة المستند', () {
    testWidgets('المستند غير المختوم بلا شارة', (tester) async {
      await tester.pumpWidget(
        _wrap(
          InvoiceCard(
            doc: _doc(stamped: false),
            onOpen: () {},
            onAction: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('مختومة'), findsNothing);
      expect(find.text('مبلّغة'), findsNothing);
    });

    testWidgets('المستند المختوم يظهر شارة «مختومة»', (tester) async {
      await tester.pumpWidget(
        _wrap(
          InvoiceCard(
            doc: _doc(stamped: true),
            onOpen: () {},
            onAction: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('مختومة'), findsOneWidget);
      expect(find.text('مبلّغة'), findsNothing);
    });

    testWidgets('المستند المبلّغ للبوابة يظهر شارة «مبلّغة»', (tester) async {
      await tester.pumpWidget(
        _wrap(
          InvoiceCard(
            doc: _doc(stamped: true, reported: true),
            onOpen: () {},
            onAction: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('مبلّغة'), findsOneWidget);
      expect(find.text('مختومة'), findsNothing);
    });

    testWidgets('الشارتان لا تظهران معاً — الحالة المبلّغة تُغني عن المختومة', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          InvoiceCard(
            doc: _doc(stamped: true, reported: true),
            onOpen: () {},
            onAction: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // الحالة النهائية واحدة فقط: إما مختومة أو مبلّغة.
      final stamped = find.text('مختومة');
      final reported = find.text('مبلّغة');
      expect(stamped.evaluate().isEmpty || reported.evaluate().isEmpty, isTrue);
    });
  });

  group('فلترة المستندات المختومة', () {
    test('DocFilter.zatca تعرض المختومة فقط', () async {
      final db = _FakeDbHelper(
        documents: [
          _doc(id: 1, number: 'FTR-0001', stamped: true),
          _doc(id: 2, number: 'FTR-0002', stamped: false),
          _doc(id: 3, number: 'FTR-0003', stamped: true, reported: true),
          _doc(id: 4, number: 'JRD-0004', stamped: true),
        ],
      );
      final provider = InvoicesProvider(db);
      await provider.load();

      expect(provider.invoices.length, 4);

      provider.setFilter(DocFilter.zatca);
      final stamped = provider.invoices;
      expect(stamped.length, 3);
      expect(
        stamped.every((d) => d.isZatcaStamped),
        isTrue,
        reason: 'كل نتائج فلتر «مختومة» يجب أن تكون مختومة فعلاً',
      );
    });

    test('الفلترة تتعايش مع البحث النصي', () async {
      final db = _FakeDbHelper(
        documents: [
          _doc(id: 1, number: 'FTR-0001', stamped: true),
          _doc(id: 2, number: 'FTR-0002', stamped: true),
          _doc(id: 3, number: 'JRD-0003', stamped: false),
        ],
      );
      final provider = InvoicesProvider(db);
      await provider.load();

      provider.setFilter(DocFilter.zatca);
      expect(provider.invoices.length, 2);

      provider.setQuery('JRD');
      // البحث داخل الفلتر المختوم: JRD-0003 غير مختوم فلا يظهر.
      expect(provider.invoices.isEmpty, isTrue);

      provider.setQuery('FTR');
      expect(provider.invoices.length, 2);
    });

    test('حالات الشارة على النموذج: مختوم/مبلّغ/غير مختوم', () {
      expect(_doc(stamped: false).isZatcaStamped, isFalse);
      expect(_doc(stamped: true).isZatcaStamped, isTrue);
      expect(_doc(stamped: true).isZatcaReported, isFalse);
      expect(_doc(stamped: true, reported: true).isZatcaReported, isTrue);
      // QR موجود دون UUID (تلف تخزين جزئي) لا يُعد مختوماً.
      final partial = InvoiceDoc(
        docNumber: 'FTR-0009',
        dateIso: '2026-06-10',
        clientName: 'عميل',
        items: [InvoiceItem(id: 'i', type: 'خدمة', quantity: 1, unitPrice: 1)],
        zatcaQr: 'QR-only',
      );
      expect(partial.isZatcaStamped, isFalse);
    });
  });
}
