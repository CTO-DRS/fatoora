import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/commerce/demo_data_builder.dart';
import 'package:fatoora/models/invoice.dart';

void main() {
  group('DemoDataBuilder — البناء الحتمي', () {
    test('نفس اللحظة تعطي نفس البيانات تماماً (حتمية)', () {
      final now = DateTime(2026, 12, 2, 12);
      final a = DemoDataBuilder.build(now: now);
      final b = DemoDataBuilder.build(now: now);
      expect(a.items.length, b.items.length);
      expect(a.customers.length, b.customers.length);
      expect(a.docs.length, b.docs.length);
      for (var i = 0; i < a.docs.length; i++) {
        expect(a.docs[i].docNumber, b.docs[i].docNumber);
        expect(a.docs[i].clientName, b.docs[i].clientName);
        expect(a.docs[i].dateIso, b.docs[i].dateIso);
        expect(a.docs[i].totalAmount, b.docs[i].totalAmount);
        expect(a.docs[i].paidAmount, b.docs[i].paidAmount);
      }
      for (var i = 0; i < a.items.length; i++) {
        expect(a.items[i].key, b.items[i].key);
        expect(a.items[i].defaultPrice, b.items[i].defaultPrice);
      }
    });

    test('التواريخ إزاء اللحظة المعطاة بالإزاحات المعلنة', () {
      final now = DateTime(2026, 12, 2, 12);
      final ds = DemoDataBuilder.build(now: now);
      // T-0001 قبل 20 يوماً.
      final d1 = ds.docs.firstWhere((d) => d.docNumber == 'T-0001');
      expect(d1.date.day, now.subtract(const Duration(days: 20)).day);
      // T-0006 قبل يوم واحد.
      final d6 = ds.docs.firstWhere((d) => d.docNumber == 'T-0006');
      expect(d6.date.day, now.subtract(const Duration(days: 1)).day);
    });

    test('الأعداد المعلنة: 8 أصناف و5 عملاء و6 مستندات', () {
      final ds = DemoDataBuilder.build(now: DateTime(2026));
      expect(ds.items.length, 8);
      expect(ds.customers.length, 5);
      expect(ds.docs.length, 6);
    });
  });

  group('DemoDataBuilder — سلامة المستندات', () {
    final ds = DemoDataBuilder.build(now: DateTime(2026));

    test('أرقام المستندات فريدة وبالبادئة T-', () {
      final numbers = ds.docs.map((d) => d.docNumber).toList();
      expect(numbers.toSet().length, numbers.length);
      for (final n in numbers) {
        expect(n.startsWith(DemoDataBuilder.demoDocPrefix), isTrue);
      }
    });

    test('كل مستند يحمل علامة البيانات التدريبية في الملاحظات', () {
      for (final d in ds.docs) {
        expect(
          d.notes,
          DemoDataBuilder.demoNoteMark,
          reason: 'المستند ${d.docNumber} بلا علامة تدريب',
        );
      }
      for (final d in ds.docs) {
        for (final p in d.payments) {
          expect(p.note, DemoDataBuilder.demoNoteMark);
        }
      }
    });

    test('كل فاتورة بمجموع موجب وربط أصناف سليمة بالأسعار', () {
      for (final d in ds.docs) {
        expect(d.itemsCount, greaterThan(0));
        expect(d.totalAmount, greaterThan(0));
        for (final e in d.items) {
          expect(e.unitPrice, isNotNull);
          expect(e.unitPrice, greaterThan(0));
          expect(e.quantity, isNotNull);
          expect(e.quantity, greaterThan(0));
        }
      }
    });

    test('الضريبة على الفواتير 15% وعرض السعر بلا ضريبة', () {
      final invoice = ds.docs.firstWhere((d) => d.docNumber == 'T-0001');
      expect(invoice.docType, DocType.invoice);
      expect(invoice.vatRate, 15);
      final quote = ds.docs.firstWhere((d) => d.docNumber == 'T-0003');
      expect(quote.docType, DocType.quotation);
      expect(quote.vatRate, 0);
      expect(quote.paidAmount, 0);
    });

    test('المسدد يطابق نسبة السداد المعلنة (مدفوعة وجزئية وآجلة)', () {
      final paid = ds.docs.firstWhere((d) => d.docNumber == 'T-0001');
      expect(paid.paymentStatus, PaymentStatus.paid);
      expect(paid.remaining, 0);
      final partial = ds.docs.firstWhere((d) => d.docNumber == 'T-0002');
      expect(partial.paymentStatus, PaymentStatus.partial);
      expect(partial.paidAmount, closeTo(partial.grandTotal * 0.5, 0.01));
      final unpaid = ds.docs.firstWhere((d) => d.docNumber == 'T-0005');
      expect(unpaid.paymentStatus, PaymentStatus.unpaid);
      expect(unpaid.remaining, closeTo(unpaid.grandTotal, 0.01));
    });

    test('الإشعار الدائن يستند لفاتورة مرجعية موجودة', () {
      final note = ds.docs.firstWhere((d) => d.docNumber == 'T-0006');
      expect(note.docType, DocType.creditNote);
      expect(note.refNumber, 'T-0001');
      expect(
        ds.docs.any((d) => d.docNumber == note.refNumber),
        isTrue,
        reason: 'الفاتورة المرجعية يجب أن توجد في المجموعة',
      );
    });

    test('أسماء العملاء في المستندات كلها من قائمة العملاء المبنية', () {
      final names = ds.customers.map((c) => c.name).toSet();
      for (final d in ds.docs) {
        expect(
          names.contains(d.clientName),
          isTrue,
          reason: 'العميل ${d.clientName} بلا سجل',
        );
      }
    });

    test('أكواد الأصناف في المستندات تطابق الكتالوج المبني', () {
      final codes = ds.items.map((c) => c.code).toSet();
      for (final d in ds.docs) {
        for (final e in d.items) {
          expect(
            codes.contains(e.code),
            isTrue,
            reason: 'الصنف ${e.code} في المستند ${d.docNumber} بلا كتالوج',
          );
        }
      }
    });

    test('العملاء الآجلون بأيام سماح موجبة والكتالوج بمفتاح فريد', () {
      final keys = ds.items.map((c) => c.key).toSet();
      expect(keys.length, ds.items.length);
      final creditCustomer = ds.customers.firstWhere(
        (c) => c.name == 'مؤسسة النخيل التجارية',
      );
      expect(creditCustomer.creditDays, 30);
    });
  });

  group('DemoDataBuilder — ثوابت وضع التدريب', () {
    test('المتجر التدريبي بمعرف ثابت واسم معلن', () {
      expect(DemoDataBuilder.trainingStoreId, 'training');
      expect(DemoDataBuilder.trainingStoreName, contains('تجريبي'));
      expect(
        DemoDataBuilder.trainingStoreId,
        isNot('default'),
        reason: 'المتجر التدريبي لا يطابق المتجر الافتراضي أبداً',
      );
    });
  });
}
