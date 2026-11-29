import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/services/backup_service.dart';
import 'package:fatoora/services/editor_provider.dart';
import 'package:fatoora/utils/formatters.dart';

InvoiceItem _item({
  String code = '',
  String type = '',
  String reference = '',
  double? qty,
  double? price,
}) => InvoiceItem(
  id: InvoiceItem.newId(),
  code: code,
  type: type,
  reference: reference,
  quantity: qty,
  unitPrice: price,
);

InvoiceDoc _doc({double paid = 0, List<InvoiceItem>? items}) => InvoiceDoc(
  docNumber: 'FTR-0001',
  docType: DocType.invoice,
  dateIso: '2026-01-01T00:00:00.000',
  paidAmount: paid,
  items:
      items ??
      [
        _item(qty: 2, price: 30), // إجمالي 60
        _item(qty: 1, price: 40), // إجمالي 40
      ],
);

void main() {
  group('الحسابات التلقائية', () {
    test('إجمالي السطر = العدد مضروباً في سعر الفردي', () {
      final item = _item(qty: 12, price: 5.5);
      expect(item.lineTotal, closeTo(66.0, 0.0001));
    });

    test('إجماليات المستند تجمع كل السطور', () {
      final doc = InvoiceDoc(
        docNumber: 'FTR-0001',
        dateIso: '2026-01-01T00:00:00.000',
        items: [_item(qty: 2, price: 10), _item(qty: 3, price: 5)],
      );
      expect(doc.itemsCount, 2);
      expect(doc.totalQuantity, 5);
      expect(doc.totalAmount, closeTo(35.0, 0.0001));
    });

    test('السطر الفارغ لا يؤثر على الإجمالي', () {
      final doc = InvoiceDoc(
        docNumber: 'FTR-0002',
        dateIso: '2026-01-01',
        items: [
          _item(qty: 1, price: 9),
          InvoiceItem(id: InvoiceItem.newId()),
        ],
      );
      expect(doc.totalAmount, closeTo(9.0, 0.0001));
      expect(doc.items.first.isEmpty, isFalse);
      expect(doc.items.last.isEmpty, isTrue);
    });
  });

  group('السداد والمتبقي وحالة السداد', () {
    test('مدفوعة بالكامل عندما يساوي المدفوع الإجمالي', () {
      final doc = _doc(paid: 100);
      expect(doc.totalAmount, closeTo(100.0, 0.0001));
      expect(doc.remaining, 0);
      expect(doc.paymentStatus, PaymentStatus.paid);
    });

    test('سداد جزئي مع حساب المتبقي', () {
      final doc = _doc(paid: 40);
      expect(doc.remaining, closeTo(60.0, 0.0001));
      expect(doc.paymentStatus, PaymentStatus.partial);
    });

    test('غير مدفوعة عند صفر', () {
      final doc = _doc(paid: 0);
      expect(doc.remaining, closeTo(100.0, 0.0001));
      expect(doc.paymentStatus, PaymentStatus.unpaid);
    });

    test('المتبقي لا يكون سالباً مع الدفع الزائد', () {
      final doc = _doc(paid: 150);
      expect(doc.remaining, 0);
      expect(doc.paymentStatus, PaymentStatus.paid);
    });

    test('مستند بدون مبالغ لا يتتبع السداد', () {
      final doc = InvoiceDoc(
        docNumber: 'JRD-0001',
        docType: DocType.inventory,
        dateIso: '2026-01-01',
        items: [_item(qty: 5)],
      );
      expect(doc.paymentStatus, PaymentStatus.none);
      expect(doc.paymentTracked, isFalse);
    });

    test('فولاتورك تتبع السداد للفواتير دائماً', () {
      expect(_doc().paymentTracked, isTrue);
    });
  });

  group('تحويل الأرقام العربية', () {
    test('يقبل الأرقام العربية والفواصل', () {
      expect(parseFlexible('١٢٫٥'), closeTo(12.5, 0.0001));
      expect(parseFlexible('1,250'), closeTo(1250, 0.001));
      expect(parseFlexible(''), isNull);
      expect(parseFlexible('abc'), isNull);
    });

    test('يرفض القيم غير المنتهية التي تفسد الحسابات والتصدير', () {
      expect(parseFlexible('NaN'), isNull);
      expect(parseFlexible('Infinity'), isNull);
      expect(parseFlexible('-Infinity'), isNull);
      expect(parseFlexible('1e999'), isNull);
    });

    test('تنسيق المبالغ والكميات', () {
      expect(fmtMoney(1250.5), '1,250.50');
      expect(fmtQty(12.5), '12.5');
      expect(fmtQty(12), '12');
    });
  });

  group('ترقيم المستندات', () {
    test('يرقّم المستند بصيغة PREFIX-0000', () {
      expect(DocNumber.format(DocType.invoice, 12), 'FTR-0012');
      expect(DocNumber.format(DocType.inventory, 3), 'JRD-0003');
    });
  });

  group('النسخ الاحتياطي (JSON وCSV)', () {
    test('بناء وتحليل JSON يحفظ كل البيانات بما فيها السداد', () {
      final doc = _doc(paid: 25);
      doc.items.add(_item(code: 'C-1', type: 'سكر', qty: 3, price: 10));
      final json = BackupService.buildJson([doc]);
      final parsed = BackupService.parseJson(jsonEncode(json));
      expect(parsed.length, 1);
      expect(parsed.first.docNumber, 'FTR-0001');
      expect(parsed.first.paidAmount, closeTo(25.0, 0.0001));
      expect(parsed.first.items.length, 3);
      expect(parsed.first.items.last.code, 'C-1');
      expect(parsed.first.items.last.quantity, 3);
    });

    test('ملف غير صالح يرمي FormatException', () {
      expect(
        () => BackupService.parseJson('{"app": "other"}'),
        throwsFormatException,
      );
      expect(
        () => BackupService.parseJson('ليس ملف JSON'),
        throwsFormatException,
      );
    });

    test('CSV يحتوي على الرؤوس والبيانات والأرقام الخالية من الفواصل', () {
      final doc = _doc(paid: 40);
      final csv = BackupService.buildCsv([doc]);
      expect(csv.startsWith('"رقم المستند"'), isTrue);
      expect(csv.contains('"FTR-0001"'), isTrue);
      expect(csv.contains('مدفوعة جزئياً'), isTrue);
      // الأرقام بدون فواصل آلاف داخل CSV ليقرأها Excel كأرقام.
      expect(csv.contains(',60,'), isTrue);
    });

    test('علامات الاقتباس داخل النص تُهرَّب بشكل صحيح', () {
      final doc = _doc()..notes = 'بيان "خاص" جداً';
      final csv = BackupService.buildCsv([doc]);
      expect(csv.contains('""خاص""'), isTrue);
    });
  });

  group('شاشة التحرير (EditorProvider)', () {
    EditorProvider makeEditor() => EditorProvider(
      doc: InvoiceDoc(docNumber: 'FTR-0001', dateIso: todayIso()),
    );

    test('إضافة سطر جديد يرث القيم المثبتة', () {
      final editor = makeEditor();
      final first = editor.addItem();
      editor.updateItem(first.id, type: 'سكر 50 كجم', unitPrice: 20);
      editor.togglePinType('سكر 50 كجم');
      editor.togglePinPrice(20);
      final second = editor.addItem();
      expect(second.type, 'سكر 50 كجم');
      expect(second.unitPrice, 20);
    });

    test('علم التعديلات غير المحفوظة يعمل مع كل العمليات', () {
      final editor = makeEditor();
      expect(editor.isDirty, isFalse);
      final first = editor.addItem();
      expect(editor.isDirty, isTrue);
      editor.setPaidAmount(15);
      expect(editor.doc.paidAmount, 15);
      editor.setSearchQuery('x');
      expect(editor.isDirty, isTrue);
      editor.removeItem(first.id);
      expect(editor.doc.items, isEmpty);
    });

    test('تكرار السطر ينتج نسخاً بنفس النوع والسعر والعدد فارغ', () {
      final editor = makeEditor();
      final first = editor.addItem();
      editor.updateItem(first.id, code: 'A-1', type: 'زيت', unitPrice: 15);
      editor.duplicateItem(first.id, 14);
      expect(editor.doc.itemsCount, 15);
      for (final e in editor.doc.items) {
        expect(e.type, 'زيت');
        expect(e.unitPrice, 15);
        expect(e.quantity, isNull);
      }
    });

    test('استعادة الترتيب الأصلي تعيد النسخ بعد السطر الأصلي', () {
      final editor = makeEditor();
      final a = editor.addItem();
      editor.updateItem(a.id, code: 'A');
      final b = editor.addItem();
      editor.updateItem(b.id, code: 'B');
      editor.duplicateItem(a.id, 2); // نسختان بعد a
      editor.sortBy(SortField.code); // ترتيب حسب الكود
      editor.sortBy(SortField.none); // استعادة الأصلي
      final codes = editor.doc.items.map((e) => e.code).toList();
      expect(codes, ['A', 'A', 'A', 'B']);
    });

    test('البحث يصفّي الصفوف المطابقة فقط', () {
      final editor = makeEditor();
      final a = editor.addItem();
      editor.updateItem(a.id, code: 'C-10', type: 'سكر');
      final b = editor.addItem();
      editor.updateItem(b.id, code: 'C-2', type: 'أرز');
      editor.setSearchQuery('أرز');
      expect(editor.visibleItems.length, 1);
      expect(editor.visibleItems.first.id, b.id);
    });

    test('الترتيب حسب العدد تصاعدياً وتنازلياً ثم استعادة الأصلي', () {
      final editor = makeEditor();
      final a = editor.addItem();
      editor.updateItem(a.id, code: 'X-1', quantity: 5);
      final b = editor.addItem();
      editor.updateItem(b.id, code: 'X-10', quantity: 2);
      final c = editor.addItem();
      editor.updateItem(c.id, code: 'X-2', quantity: 9);

      editor.sortBy(SortField.quantity);
      expect(editor.doc.items.map((e) => e.id).toList(), [b.id, a.id, c.id]);

      editor.sortBy(SortField.quantity);
      expect(editor.doc.items.map((e) => e.id).toList(), [c.id, a.id, b.id]);

      editor.sortBy(SortField.none);
      expect(editor.doc.items.map((e) => e.id).toList(), [a.id, b.id, c.id]);
    });

    test('الترتيب الطبيعي يرتّب الأرقام بشكل صحيح', () {
      expect(compareNatural('C-2', 'C-10'), isNegative);
      expect(compareNatural('C-10', 'C-2'), isPositive);
      expect(compareNatural('أرز', 'سكر'), isNegative);
    });
  });
}
