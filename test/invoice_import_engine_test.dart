// اختبارات محرك استخراج الفاتورة الكاملة من ملف (رأس + أسطر):
// التعرف على الجدول، ترويسة المعلومات، الأسطر والتحقق، توازن
// الإجماليات، والرفض المبرر.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:fatoora/intelligence/import_engine.dart';
import 'package:fatoora/intelligence/invoice_import_engine.dart';

ImportTable table(
  List<String> headers,
  List<List<String>> rows, {
  bool detected = true,
}) => ImportTable(headers: headers, rows: rows)..headerDetected = detected;

void main() {
  group('استخراج فاتورة نموذجية', () {
    test('جدول أصناف كامل يُستخرج بسطراته', () {
      final t = table(
        ['الصنف', 'الكمية', 'الوحدة', 'السعر', 'الإجمالي'],
        [
          ['سكر 50كغ', '10', 'كرتون', '120', '1200'],
          ['أرز بسمتي', '5', 'شيكارة', '95.5', '477.5'],
          ['زيت ذرة', '3', 'كرتونة', '48', '144'],
        ],
      );
      final ex = extractInvoiceFromTable(t);
      expect(ex.ok, isTrue);
      final d = ex.draft!;
      expect(d.lines, hasLength(3));
      expect(d.computedSubtotal, 1821.5);
      expect(d.computedTotal, 1821.5);
      expect(d.lines.first.name, 'سكر 50كغ');
      expect(d.lines.first.quantity, 10);
      expect(d.lines.first.unitPrice, 120);
      expect(d.lines.first.unit, 'كرتون');
      expect(d.warnings, isEmpty);
      expect(d.confidence, inInclusiveRange(0, 1));
    });

    test('ترويسة معلومات: عميل وتاريخ ورقم وعملة وضريبة وخصم', () {
      final t = table(
        ['الصنف', 'الكمية', 'السعر', 'الإجمالي'],
        [
          ['العميل: مؤسسة النور', '', '', ''],
          ['التاريخ: 01/05/2026', '', '', ''],
          ['رقم الفاتورة: INV-2026-31', '', '', ''],
          ['العملة: SAR', '', '', ''],
          ['سكر', '10', '120', '1200'],
          ['الخصم: 50', '', '', ''],
          ['ضريبة القيمة المضافة: 15%', '', '', ''],
          ['الإجمالي النهائي: 1344.5', '', '', ''],
        ],
      );
      final ex = extractInvoiceFromTable(t);
      expect(ex.ok, isTrue);
      final d = ex.draft!;
      expect(d.clientName, 'مؤسسة النور');
      expect(d.dateIso, '2026-05-01');
      expect(d.docNumber, 'INV-2026-31');
      expect(d.currency, 'SAR');
      expect(d.vatRate, 15);
      expect(d.discount, 50);
      expect(d.statedTotal, 1344.5);
      expect(d.lines, hasLength(1));
      // الضريبة على الصافي بعد الخصم (اصطلاح InvoiceDoc).
      expect(d.computedVat, 172.5);
      expect(d.computedTotal, 1322.5);
      expect(d.warnings.any((w) => w.contains('لا يطابق')), isTrue);
    });

    test('توازن دقيق بلا تحذير', () {
      final t = table(
        ['الصنف', 'الكمية', 'السعر', 'الإجمالي'],
        [
          ['قرطاسية', '4', '25', '100'],
          ['الخصم: 10', '', '', ''],
          ['الضريبة: 15%', '', '', ''],
          ['الإجمالي: 103.5', '', '', ''],
        ],
      );
      final d = extractInvoiceFromTable(t).draft!;
      expect(d.computedTotal, 103.5);
      expect(d.warnings.any((w) => w.contains('لا يطابق')), isFalse);
    });

    test('ضريبة كمبلغ ثابت (أكبر من 100) لا تُقرأ نسبة', () {
      final t = table(
        ['الصنف', 'الكمية', 'السعر', 'الإجمالي'],
        [
          ['جهاز', '2', '500', '1000'],
          ['الضريبة: 150', '', '', ''],
        ],
      );
      final d = extractInvoiceFromTable(t).draft!;
      expect(d.vatAmount, 150);
      expect(d.vatRate, isNull);
      expect(d.computedVat, 150);
    });
  });

  group('اشتقاق وتحقق الأسطر', () {
    test('الكمية تُشتق من السعر والإجمالي', () {
      final t = table(
        ['الصنف', 'السعر', 'الإجمالي'],
        [
          ['كرتون ماء', '12', '96'],
        ],
      );
      final ex = extractInvoiceFromTable(t);
      expect(ex.ok, isTrue);
      expect(ex.draft!.lines.first.quantity, 8);
      expect(ex.draft!.lines.first.effectiveTotal, 96);
    });

    test('الكمية السالبة والصفرية تُرفض بتحذير لكل سطر', () {
      final t = table(
        ['الصنف', 'الكمية', 'السعر'],
        [
          ['سليم', '2', '50'],
          ['معطوب', '-3', '50'],
          ['صفر', '0', '50'],
        ],
      );
      final ex = extractInvoiceFromTable(t);
      expect(ex.ok, isTrue);
      expect(ex.draft!.lines, hasLength(1));
      expect(
        ex.draft!.warnings.where((w) => w.contains('كمية غير صالحة')).length,
        2,
      );
    });

    test('السعر السالب يرفض السطر', () {
      final t = table(
        ['الصنف', 'الكمية', 'السعر'],
        [
          ['سالب', '2', '-50'],
        ],
      );
      final ex = extractInvoiceFromTable(t);
      expect(ex.ok, isFalse);
      expect(ex.rejection, isNotNull);
    });

    test('إجمالي سطر لا يطابق الكمية×السعر يحذّر ويعتمد المذكور', () {
      final t = table(
        ['الصنف', 'الكمية', 'السعر', 'الإجمالي'],
        [
          ['محاسبة', '2', '100', '999'],
        ],
      );
      final d = extractInvoiceFromTable(t).draft!;
      expect(d.warnings.any((w) => w.contains('لا يطابق')), isTrue);
      expect(d.lines.first.effectiveTotal, 999);
    });

    test('الخصم المئوي يُحوَّل لمبلغ على المجموع الفرعي', () {
      final t = table(
        ['الصنف', 'الكمية', 'السعر', 'الإجمالي'],
        [
          ['دقيق', '5', '20', '100'],
          ['الخصم: 10%', '', '', ''],
        ],
      );
      final d = extractInvoiceFromTable(t).draft!;
      expect(d.discount, 10);
      expect(d.notes.any((n) => n.contains('حُوِّل')), isTrue);
    });
  });

  group('الرفض المبرر', () {
    test('جدول بعمود واحد يُرفض مع التوجيه للمسح الضوئي', () {
      final t = table(
        ['النص'],
        [
          ['سكر 10 كراتين'],
          ['أرز'],
        ],
      );
      final ex = extractInvoiceFromTable(t);
      expect(ex.ok, isFalse);
      expect(ex.rejection, contains('عمود واحد'));
    });

    test('جدول بلا أعمدة فاتورة يُرفض ويوجه لأهداف أخرى', () {
      final t = table(
        ['الاسم', 'الهاتف'],
        [
          ['محمد', '0501234567'],
        ],
      );
      final ex = extractInvoiceFromTable(t);
      expect(ex.ok, isFalse);
      expect(ex.rejection, contains('الأصناف'));
    });

    test('جدول فارغ يُرفض', () {
      final ex = extractInvoiceFromTable(table(['الصنف', 'الكمية'], []));
      expect(ex.ok, isFalse);
      expect(ex.rejection, contains('فارغ'));
    });
  });

  group('اكتشاف الترويسة والصيغ', () {
    test('ترويسة إنجليزية داخل الصفوف تُكتشف', () {
      final t = table(
        ['عمود 1', 'عمود 2', 'عمود 3', 'عمود 4'],
        [
          ['item', 'qty', 'price', 'total'],
          ['سكر', '10', '120', '1200'],
        ],
        detected: false,
      );
      final ex = extractInvoiceFromTable(t);
      expect(ex.ok, isTrue);
      expect(ex.draft!.lines, hasLength(1));
      expect(ex.draft!.confidence, greaterThan(0.5));
    });

    test('معلومات بصيغة خليتين (مفتاح | قيمة)', () {
      final t = table(
        ['الصنف', 'الكمية', 'السعر', 'الإجمالي'],
        [
          ['العميل', 'شركة الأمل', '', ''],
          ['التاريخ', '2026-01-15', '', ''],
          ['سكر', '10', '120', '1200'],
        ],
      );
      final d = extractInvoiceFromTable(t).draft!;
      expect(d.clientName, 'شركة الأمل');
      expect(d.dateIso, '2026-01-15');
      expect(d.lines, hasLength(1));
    });

    test('أرقام عربية في الأسطر تُقرأ', () {
      final t = table(
        ['الصنف', 'الكمية', 'السعر', 'الإجمالي'],
        [
          ['سكر', '١٠', '١٢٠ ريال', '١,٢٠٠'],
        ],
      );
      final d = extractInvoiceFromTable(t).draft!;
      expect(d.lines.first.quantity, 10);
      expect(d.lines.first.unitPrice, 120);
      expect(d.lines.first.effectiveTotal, 1200);
    });

    test('صفوف غريبة تُجوهَل بملاحظة', () {
      final t = table(
        ['الصنف', 'الكمية', 'السعر', 'الإجمالي'],
        [
          ['سكر', '10', '120', '1200'],
          ['ملاحظة: التسليم غداً'],
          ['أرز', '5', '95.5', '477.5'],
        ],
      );
      final d = extractInvoiceFromTable(t).draft!;
      expect(d.lines, hasLength(2));
      expect(d.notes.any((n) => n.contains('تُجوهِلت')), isTrue);
    });
  });

  group('parseFlexibleDate — تواريخ مرنة', () {
    test('ISO', () {
      expect(parseFlexibleDate('2026-05-01'), '2026-05-01');
    });
    test('يوم/شهر/سنة', () {
      expect(parseFlexibleDate('01/05/2026'), '2026-05-01');
    });
    test('نقاط', () {
      expect(parseFlexibleDate('2026.05.01'), '2026-05-01');
    });
    test('أرقام عربية-هندية', () {
      expect(parseFlexibleDate('٢٠٢٦/٠٥/٠١'), '2026-05-01');
    });
    test('نص بلا تاريخ يعيد فارغاً', () {
      expect(parseFlexibleDate('التسليم فوراً'), '');
    });
    test('شهر خارج النطاق يرفض', () {
      expect(parseFlexibleDate('2026-13-01'), '');
    });
  });
}
