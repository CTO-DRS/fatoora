/// اختبارات: الأرقام العربية المركبة وأمر «نفس الفاتورة السابقة» (البند 8).
library;

import 'package:fatoora/intelligence/arabic_invoice_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('الأرقام العربية المركبة', () {
    test('صيغة الرفع للعشرات', () {
      expect(ArabicInvoiceParser.parseNumber('عشرون'), 20);
      expect(ArabicInvoiceParser.parseNumber('ثلاثون'), 30);
      expect(ArabicInvoiceParser.parseNumber('خمسون'), 50);
      expect(ArabicInvoiceParser.parseNumber('تسعون'), 90);
    });

    test('صيغة النصب للعشرات ما زالت تعمل', () {
      expect(ArabicInvoiceParser.parseNumber('عشرين'), 20);
      expect(ArabicInvoiceParser.parseNumber('خمسين'), 50);
      expect(ArabicInvoiceParser.parseNumber('تسعين'), 90);
    });

    test('وحدة + عشرة: خمسة عشر = 15', () {
      expect(ArabicInvoiceParser.parseNumber('خمسة عشر'), 15);
      expect(ArabicInvoiceParser.parseNumber('ثلاثة عشر'), 13);
    });

    test('وحدة + واو + عشرات: خمسة وعشرون = 25', () {
      expect(ArabicInvoiceParser.parseNumber('خمسة وعشرون'), 25);
      expect(ArabicInvoiceParser.parseNumber('ستة وثلاثون'), 36);
      expect(ArabicInvoiceParser.parseNumber('ثلاثة وسبعون'), 73);
    });

    test('مئة + واو + عشرات: مئة وخمسين = 150', () {
      expect(ArabicInvoiceParser.parseNumber('مئة وخمسين'), 150);
      expect(ArabicInvoiceParser.parseNumber('مئتين وأربعين'), 240);
      expect(ArabicInvoiceParser.parseNumber('مئة وعشرون'), 120);
    });

    test('المئات المركبة كلمة واحدة', () {
      expect(ArabicInvoiceParser.parseNumber('ثلاثمئة'), 300);
      expect(ArabicInvoiceParser.parseNumber('خمسمئة'), 500);
      expect(ArabicInvoiceParser.parseNumber('سبعمئة'), 700);
      expect(ArabicInvoiceParser.parseNumber('تسعمئة'), 900);
    });

    test('المئات المركبة مع عشرات: ثلاثمئة وأربعين = 340', () {
      expect(ArabicInvoiceParser.parseNumber('ثلاثمئة وأربعين'), 340);
      expect(ArabicInvoiceParser.parseNumber('خمسمئة وخمسة وعشرين'), 525);
    });

    test('الآلاف مع مضاعف: ثلاثة آلاف = 3000، خمسة ألف = 5000', () {
      expect(ArabicInvoiceParser.parseNumber('ثلاثة آلاف'), 3000);
      expect(ArabicInvoiceParser.parseNumber('خمسة ألف'), 5000);
      expect(ArabicInvoiceParser.parseNumber('ألف'), 1000);
      expect(ArabicInvoiceParser.parseNumber('ألفين'), 2000);
    });

    test('الأرقام الرقمية ما زالت تعمل', () {
      expect(ArabicInvoiceParser.parseNumber('١٢'), 12);
      expect(ArabicInvoiceParser.parseNumber('12.5'), 12.5);
      expect(ArabicInvoiceParser.parseNumber('مئة'), 100);
    });

    test('firstNumber يلتقط الرقم المركب في جملة', () {
      expect(
        ArabicInvoiceParser.firstNumber('فاتورة بقيمة مئة وخمسين ريال'),
        150,
      );
      expect(ArabicInvoiceParser.firstNumber('خمسة وعشرون كرتون'), 25);
      expect(ArabicInvoiceParser.firstNumber('ثلاثة آلاف ريال'), 3000);
    });

    test('كلمة غير رقمية تعيد null', () {
      expect(ArabicInvoiceParser.parseNumber('كرتون'), isNull);
      expect(ArabicInvoiceParser.parseNumber(''), isNull);
    });
  });

  group('أمر «نفس الفاتورة السابقة»', () {
    test('نفس الفاتورة السابقة → repeatLast', () {
      expect(
        ArabicInvoiceParser.parse('نفس الفاتورة السابقة').kind,
        IntentKind.repeatLast,
      );
    });

    test('نفس آخر فاتورة → repeatLast', () {
      expect(
        ArabicInvoiceParser.parse('نفس آخر فاتورة').kind,
        IntentKind.repeatLast,
      );
    });

    test('كرر الفاتورة السابقة → repeatLast', () {
      expect(
        ArabicInvoiceParser.parse('كرر الفاتورة السابقة').kind,
        IntentKind.repeatLast,
      );
    });

    test('نفس فاتورة محمد → repeatLastForClient', () {
      final intent = ArabicInvoiceParser.parse('نفس فاتورة محمد');
      expect(intent.kind, IntentKind.repeatLastForClient);
      expect(intent.clientName, contains('محمد'));
    });

    test('نفس آخر فاتورة لـ أحمد → repeatLastForClient', () {
      final intent = ArabicInvoiceParser.parse('نفس آخر فاتورة لـ أحمد');
      expect(intent.kind, IntentKind.repeatLastForClient);
      expect(intent.clientName, contains('أحمد'));
    });

    test('كرر آخر فاتورة لا يزال يعمل (توافق)', () {
      expect(
        ArabicInvoiceParser.parse('كرر آخر فاتورة').kind,
        IntentKind.repeatLast,
      );
      final forClient = ArabicInvoiceParser.parse('كرر آخر فاتورة لمحمد علي');
      expect(forClient.kind, IntentKind.repeatLastForClient);
      expect(forClient.clientName, contains('محمد'));
    });
  });
}
