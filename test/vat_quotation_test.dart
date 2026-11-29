import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/services/backup_service.dart';
import 'package:fatoora/services/editor_provider.dart';
import 'package:fatoora/utils/formatters.dart';

InvoiceItem _item({double? qty, double? price}) =>
    InvoiceItem(id: InvoiceItem.newId(), quantity: qty, unitPrice: price);

InvoiceDoc _doc({
  double paid = 0,
  double vatRate = 0,
  double discount = 0,
  List<InvoiceItem>? items,
}) => InvoiceDoc(
  docNumber: 'FTR-0001',
  docType: DocType.invoice,
  dateIso: '2026-01-01T00:00:00.000',
  paidAmount: paid,
  vatRate: vatRate,
  discount: discount,
  items:
      items ??
      [
        _item(qty: 2, price: 30), // 60
        _item(qty: 1, price: 40), // 40
      ],
);

void main() {
  group('الضريبة والخصم والإجمالي النهائي', () {
    test('بدون ضريبة وخصم: الإجمالي النهائي يساوي مجموع الأسطر', () {
      final doc = _doc();
      expect(doc.totalAmount, closeTo(100.0, 0.0001));
      expect(doc.discountAmount, 0);
      expect(doc.vatAmount, 0);
      expect(doc.grandTotal, closeTo(100.0, 0.0001));
      expect(doc.hasChargesBreakdown, isFalse);
    });

    test('ضريبة 15% على الصافي بعد الخصم', () {
      // 100 - خصم 20 = 80 صافي، الضريبة 15% = 12، النهائي = 92
      final doc = _doc(vatRate: 15, discount: 20);
      expect(doc.discountAmount, closeTo(20.0, 0.0001));
      expect(doc.netTotal, closeTo(80.0, 0.0001));
      expect(doc.vatAmount, closeTo(12.0, 0.0001));
      expect(doc.grandTotal, closeTo(92.0, 0.0001));
      expect(doc.hasChargesBreakdown, isTrue);
    });

    test('الخصم لا يتجاوز مجموع الأسطر ولا يكون سالباً', () {
      final doc = _doc(discount: 250);
      expect(doc.discountAmount, closeTo(100.0, 0.0001));
      expect(doc.netTotal, 0);
      expect(doc.grandTotal, 0);

      final doc2 = _doc(discount: -30);
      expect(doc2.discountAmount, 0);
    });

    test('نسبة الضريبة تُقيّد بين 0 و 100', () {
      final doc = _doc(vatRate: 150);
      // النموذج يقيّد عند الحساب حتى لو جاءت القيمة من قاعدة بيانات قديمة.
      expect(doc.vatAmount, closeTo(doc.netTotal, 0.0001));
    });

    test('السداد والمتبقي يحسبان على الإجمالي النهائي بعد الضريبة', () {
      final doc = _doc(vatRate: 15); // النهائي 115
      expect(doc.grandTotal, closeTo(115.0, 0.0001));

      final partial = _doc(vatRate: 15, paid: 50);
      expect(partial.paymentStatus, PaymentStatus.partial);
      expect(partial.remaining, closeTo(65.0, 0.0001));

      final full = _doc(vatRate: 15, paid: 115);
      expect(full.paymentStatus, PaymentStatus.paid);
      expect(full.remaining, 0);

      final over = _doc(vatRate: 15, paid: 200);
      expect(over.remaining, 0);
      expect(over.paymentStatus, PaymentStatus.paid);
    });
  });

  group('نوع عرض السعر', () {
    test('بادئة الترقيم والاسم المعروض', () {
      expect(DocType.quotation.label, 'عرض سعر');
      expect(DocType.quotation.prefix, 'QTN');
      expect(DocNumber.format(DocType.quotation, 7), 'QTN-0007');
    });

    test('التحويل من نص مستند محفوظ', () {
      expect(parseDocType('quotation'), DocType.quotation);
      expect(parseDocType('invoice'), DocType.invoice);
      expect(parseDocType('inventory'), DocType.inventory);
      expect(parseDocType('غير معروف'), DocType.invoice);
    });

    test('عرض السعر لا يُتتبع السداد افتراضياً', () {
      final doc = InvoiceDoc(
        docNumber: 'QTN-0001',
        docType: DocType.quotation,
        dateIso: todayIso(),
        items: [_item(qty: 2, price: 10)],
      );
      expect(doc.paymentTracked, isFalse);
      // الحالة تُحسب غير مسددة لكنها لا تظهر في القائمة لأن السداد غير مُتتبع.
      expect(doc.paymentStatus, PaymentStatus.unpaid);
    });

    test('النسخة الاحتياطية تحفظ نوع عرض السعر وتقرؤه', () {
      final doc = InvoiceDoc(
        docNumber: 'QTN-0001',
        docType: DocType.quotation,
        dateIso: todayIso(),
        vatRate: 15,
        discount: 5,
        items: [_item(qty: 1, price: 10)],
      );
      final parsed = BackupService.parseJson(
        jsonEncode(BackupService.buildJson([doc])),
      );
      expect(parsed.first.docType, DocType.quotation);
      expect(parsed.first.vatRate, closeTo(15.0, 0.0001));
      expect(parsed.first.discount, closeTo(5.0, 0.0001));
    });
  });

  group('توافق النسخ الاحتياطي مع الإصدار 2', () {
    test('نسخة قديمة بدون حقول الضريبة والخصم تُقرأ بأمان', () {
      const oldBackup = '''
      {
        "app": "fatoora",
        "schema_version": 2,
        "invoices": [
          {
            "doc_number": "FTR-0009",
            "doc_type": "invoice",
            "date_iso": "2026-05-05T10:00:00.000",
            "client_name": "عميل قديم",
            "currency": "ر.س",
            "notes": "",
            "paid_amount": 10.0,
            "items": [
              {"order_index": 0, "code": "C1", "reference": "", "type": "صنف",
               "quantity": 2.0, "unit_price": 5.0, "notes": ""}
            ]
          }
        ]
      }
      ''';
      final docs = BackupService.parseJson(oldBackup);
      expect(docs.length, 1);
      expect(docs.first.paidAmount, closeTo(10.0, 0.0001));
      expect(docs.first.vatRate, 0);
      expect(docs.first.discount, 0);
      expect(docs.first.grandTotal, closeTo(10.0, 0.0001));
    });

    test('يرفض المستند التالف بدلاً من إسقاطه واستبدال البيانات بصمت', () {
      final backup = BackupService.buildJson([_doc()]);
      backup['invoices'] = [
        ...backup['invoices'] as List,
        {'broken': true},
      ];
      expect(
        () => BackupService.parseJson(jsonEncode(backup)),
        throwsFormatException,
      );
    });

    test('يرفض إصدارات النسخ المستقبلية والتطبيقات غير المعروفة', () {
      final future = BackupService.buildJson([_doc()]);
      future['schema_version'] = BackupService.schemaVersion + 1;
      expect(
        () => BackupService.parseJson(jsonEncode(future)),
        throwsFormatException,
      );

      final otherApp = BackupService.buildJson([_doc()]);
      otherApp['app'] = 'other-app';
      expect(
        () => BackupService.parseJson(jsonEncode(otherApp)),
        throwsFormatException,
      );
    });

    test('يرفض القيم الرقمية غير المنتهية وتجاوز سعة الحساب', () {
      const nonFinite =
          '{"app":"fatoora","schema_version":3,"invoices":['
          '{"doc_number":"FTR-0001","doc_type":"invoice",'
          '"date_iso":"2026-01-01","items":[{"quantity":1e999,'
          '"unit_price":1}]}]}';
      expect(() => BackupService.parseJson(nonFinite), throwsFormatException);

      const overflow =
          '{"app":"fatoora","schema_version":3,"invoices":['
          '{"doc_number":"FTR-0001","doc_type":"invoice",'
          '"date_iso":"2026-01-01","items":[{"quantity":1e200,'
          '"unit_price":1e200}]}]}';
      expect(() => BackupService.parseJson(overflow), throwsFormatException);
    });
  });

  group('CSV بأعمدة الضريبة والخصم', () {
    test('يحتوي على الأعمدة الجديدة والقيم المحسوبة', () {
      final doc = _doc(
        vatRate: 15,
        discount: 20,
      ); // صافي 80، ضريبة 12، نهائي 92
      final csv = BackupService.buildCsv([doc]);
      expect(csv.contains('المجموع قبل الخصم'), isTrue);
      expect(csv.contains('الإجمالي النهائي'), isTrue);
      expect(csv.contains('الضريبة'), isTrue);
      // القيم الرقمية بدون اقتباس: القطع 3، المجموع 100، الخصم 20، الضريبة 12، النهائي 92
      expect(csv.contains(',3,100,20,12,92,0,92,'), isTrue);
    });

    test('يهرب صيغ جداول البيانات في الحقول النصية', () {
      final doc = _doc()
        ..docNumber = '=1+1'
        ..clientName = ' \t@SUM(1,1)'
        ..notes = '+CMD';
      final csv = BackupService.buildCsv([doc]);
      expect(csv, contains("\"'=1+1\""));
      expect(csv, contains("\"' \t@SUM(1,1)\""));
      expect(csv, contains("\"'+CMD\""));
    });
  });

  group('مزود المحرر مع الضريبة والخصم', () {
    EditorProvider makeEditor() => EditorProvider(
      doc: InvoiceDoc(docNumber: 'FTR-0001', dateIso: todayIso()),
    );

    test('تعيين نسبة الضريبة يقيّدها ويعلّم التعديلات', () {
      final editor = makeEditor();
      editor.setVatRate(200);
      expect(editor.doc.vatRate, 100);
      expect(editor.isDirty, isTrue);
      editor.setVatRate(-5);
      expect(editor.doc.vatRate, 0);
    });

    test('تعيين الخصم يمنع القيم السالبة', () {
      final editor = makeEditor();
      editor.setDiscount(-10);
      expect(editor.doc.discount, 0);
      editor.setDiscount(25);
      expect(editor.doc.discount, closeTo(25.0, 0.0001));
    });
  });
}
