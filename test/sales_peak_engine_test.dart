import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/sales_peak_engine.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';

InvoiceDoc _invoice({
  required String dateIso,
  String currency = 'ر.س',
  double total = 100.0,
  double paid = 100.0,
  DocStatus status = DocStatus.approved,
}) {
  return InvoiceDoc(
    docNumber: 'FTR-${dateIso.hashCode.abs()}',
    docType: DocType.invoice,
    dateIso: dateIso,
    clientName: 'عميل',
    currency: currency,
    paidAmount: paid,
    vatRate: 0,
    items: [
      InvoiceItem(
        id: 'i1',
        code: 'D-001',
        type: 'صنف',
        quantity: 1,
        unitPrice: total,
      ),
    ],
    docStatus: status,
    createdAtIso: dateIso,
    updatedAtIso: dateIso,
  );
}

void main() {
  group('SalesPeakEngine — تقرير فارغ', () {
    test('لا فواتير → تقرير فارغ برسالة', () {
      final report = SalesPeakEngine.analyze(const []);
      expect(report.isEmpty, isTrue);
      expect(report.totalCount, 0);
      expect(report.totalSales, 0);
      expect(report.hourly.length, 24);
      expect(report.daily.length, 7);
      expect(report.peakHour, isNull);
      expect(report.peakDay, isNull);
      expect(report.insights, isNotEmpty);
      expect(report.insights.first, contains('لا توجد'));
    });

    test('تقرير فارغ له 24 سلة ساعية و7 سلال يومية بأصفار', () {
      final report = SalesPeakEngine.analyze(const []);
      for (final b in report.hourly) {
        expect(b.count, 0);
        expect(b.total, 0);
      }
      for (final b in report.daily) {
        expect(b.count, 0);
        expect(b.total, 0);
      }
    });
  });

  group('SalesPeakEngine — فلترة المستندات', () {
    test('يستثني عروض الأسعار والجرد والإشعارات', () {
      final docs = [
        _invoice(dateIso: '2026-12-01T10:00:00.000'),
        InvoiceDoc(
          docNumber: 'QTN-001',
          docType: DocType.quotation,
          dateIso: '2026-12-01T10:00:00.000',
          currency: 'ر.س',
          items: [
            InvoiceItem(
              id: 'i',
              code: 'D',
              type: 't',
              quantity: 1,
              unitPrice: 50,
            ),
          ],
        ),
        InvoiceDoc(
          docNumber: 'JRD-001',
          docType: DocType.inventory,
          dateIso: '2026-12-01T10:00:00.000',
          currency: 'ر.س',
          items: [
            InvoiceItem(
              id: 'i',
              code: 'D',
              type: 't',
              quantity: 1,
              unitPrice: 50,
            ),
          ],
        ),
      ];
      final report = SalesPeakEngine.analyze(docs);
      expect(report.totalCount, 1);
    });

    test('يستثني المسودات', () {
      final draft = _invoice(
        dateIso: '2026-12-01T11:00:00.000',
        status: DocStatus.none,
      );
      draft.isDraft = true;
      final docs = [_invoice(dateIso: '2026-12-01T10:00:00.000'), draft];
      final report = SalesPeakEngine.analyze(docs);
      expect(report.totalCount, 1);
    });

    test('يستثني الملغاة', () {
      final docs = [
        _invoice(dateIso: '2026-12-01T10:00:00.000'),
        _invoice(
          dateIso: '2026-12-01T11:00:00.000',
          status: DocStatus.cancelled,
        ),
      ];
      final report = SalesPeakEngine.analyze(docs);
      expect(report.totalCount, 1);
    });
  });

  group('SalesPeakEngine — تحليل ساعي', () {
    test('يصنف الفواتير في الساعات الصحيحة', () {
      final docs = [
        _invoice(dateIso: '2026-12-01T08:00:00.000', total: 100),
        _invoice(dateIso: '2026-12-01T08:30:00.000', total: 200),
        _invoice(dateIso: '2026-12-01T14:00:00.000', total: 50),
      ];
      final report = SalesPeakEngine.analyze(docs);
      expect(report.hourly[8].count, 2);
      expect(report.hourly[8].total, 300);
      expect(report.hourly[14].count, 1);
      expect(report.hourly[14].total, 50);
      expect(report.hourly[0].count, 0);
      expect(report.hourly[12].count, 0);
    });

    test('ساعة الذروة = أعلى مبيعاً', () {
      final docs = [
        _invoice(dateIso: '2026-12-01T08:00:00.000', total: 100),
        _invoice(dateIso: '2026-12-01T14:00:00.000', total: 500),
        _invoice(dateIso: '2026-12-01T20:00:00.000', total: 200),
      ];
      final report = SalesPeakEngine.analyze(docs);
      expect(report.peakHour, isNotNull);
      expect(report.peakHour!.hour, 14);
      expect(report.peakHour!.total, 500);
    });

    test('الساعة الأهدأ = أقل مبيعاً بين النشطة', () {
      final docs = [
        _invoice(dateIso: '2026-12-01T08:00:00.000', total: 500),
        _invoice(dateIso: '2026-12-01T14:00:00.000', total: 50),
        _invoice(dateIso: '2026-12-01T20:00:00.000', total: 200),
      ];
      final report = SalesPeakEngine.analyze(docs);
      expect(report.quietHour, isNotNull);
      expect(report.quietHour!.hour, 14);
      expect(report.quietHour!.total, 50);
    });

    test('المحصّل يُجمَع لكل ساعة', () {
      final docs = [
        _invoice(dateIso: '2026-12-01T08:00:00.000', total: 100, paid: 60),
        _invoice(dateIso: '2026-12-01T08:00:00.000', total: 200, paid: 200),
      ];
      final report = SalesPeakEngine.analyze(docs);
      expect(report.hourly[8].collected, 260);
      expect(report.hourly[8].total, 300);
    });
  });

  group('SalesPeakEngine — تحليل يومي', () {
    test('يصنف الفواتير في أيام الأسبوع الصحيحة', () {
      // 2026-12-01 = الثلاثاء (weekday=2)، 2026-12-04 = الجمعة (weekday=5).
      final docs = [
        _invoice(dateIso: '2026-12-01T10:00:00.000', total: 100),
        _invoice(dateIso: '2026-12-04T10:00:00.000', total: 300),
      ];
      final report = SalesPeakEngine.analyze(docs);
      expect(report.daily[1].weekday, 2);
      expect(report.daily[1].label, 'الثلاثاء');
      expect(report.daily[1].count, 1);
      expect(report.daily[1].total, 100);
      expect(report.daily[4].weekday, 5);
      expect(report.daily[4].label, 'الجمعة');
      expect(report.daily[4].count, 1);
      expect(report.daily[4].total, 300);
    });

    test('يوم الذروة = أعلى مبيعاً', () {
      final docs = [
        _invoice(dateIso: '2026-12-01T10:00:00.000', total: 100),
        _invoice(dateIso: '2026-12-04T10:00:00.000', total: 500),
      ];
      final report = SalesPeakEngine.analyze(docs);
      expect(report.peakDay, isNotNull);
      expect(report.peakDay!.weekday, 5);
      expect(report.peakDay!.label, 'الجمعة');
    });

    test('اليوم الأهدأ = أقل مبيعاً', () {
      final docs = [
        _invoice(dateIso: '2026-12-01T10:00:00.000', total: 500),
        _invoice(dateIso: '2026-12-04T10:00:00.000', total: 100),
      ];
      final report = SalesPeakEngine.analyze(docs);
      expect(report.quietDay, isNotNull);
      expect(report.quietDay!.weekday, 5);
    });

    test('تجميع عدة فواتير في اليوم نفسه', () {
      final docs = [
        _invoice(dateIso: '2026-12-01T08:00:00.000', total: 100),
        _invoice(dateIso: '2026-12-01T10:00:00.000', total: 200),
        _invoice(dateIso: '2026-12-01T14:00:00.000', total: 300),
      ];
      final report = SalesPeakEngine.analyze(docs);
      expect(report.daily[1].count, 3);
      expect(report.daily[1].total, 600);
    });
  });

  group('SalesPeakEngine — العملات', () {
    test('يحلل العملة الأكثر استخداماً فقط', () {
      final docs = [
        _invoice(
          dateIso: '2026-12-01T10:00:00.000',
          total: 100,
          currency: 'ر.س',
        ),
        _invoice(
          dateIso: '2026-12-01T11:00:00.000',
          total: 200,
          currency: 'ر.س',
        ),
        _invoice(dateIso: '2026-12-01T12:00:00.000', total: 50, currency: '\$'),
      ];
      final report = SalesPeakEngine.analyze(docs);
      expect(report.currency, 'ر.س');
      expect(report.mixedCurrencies, isTrue);
      expect(report.totalCount, 2);
      expect(report.totalSales, 300);
    });

    test('عملة واحدة لا تُفعّل تنبيه تعدد العملات', () {
      final docs = [
        _invoice(dateIso: '2026-12-01T10:00:00.000', currency: 'ر.س'),
      ];
      final report = SalesPeakEngine.analyze(docs);
      expect(report.mixedCurrencies, isFalse);
      expect(report.currency, 'ر.س');
    });
  });

  group('SalesPeakEngine — النصائح الذكية', () {
    test('نصيحة ساعة الذروة تذكر الساعة والقيمة والنسبة', () {
      final docs = [
        _invoice(dateIso: '2026-12-01T14:00:00.000', total: 500),
        _invoice(dateIso: '2026-12-01T10:00:00.000', total: 100),
      ];
      final report = SalesPeakEngine.analyze(docs);
      final peakInsight = report.insights
          .where((s) => s.contains('ساعة الذروة'))
          .first;
      // التنسيق 12 ساعة: 14 → «2 مساءً».
      expect(peakInsight, contains('2 مساءً'));
      expect(peakInsight, contains('500'));
      expect(peakInsight, contains('%'));
    });

    test('نصيحة اليوم الأهدأ تظهر عند فجوة كبيرة', () {
      final docs = [
        _invoice(dateIso: '2026-12-01T10:00:00.000', total: 500),
        _invoice(dateIso: '2026-12-04T10:00:00.000', total: 100),
      ];
      final report = SalesPeakEngine.analyze(docs);
      final quietInsight = report.insights
          .where((s) => s.contains('أهدأ'))
          .first;
      expect(quietInsight, contains('الجمعة'));
    });

    test('نصيحة الساعة الهادئة تظهر عند فجوة > 3x', () {
      final docs = [
        _invoice(dateIso: '2026-12-01T14:00:00.000', total: 500),
        _invoice(dateIso: '2026-12-01T08:00:00.000', total: 100),
      ];
      final report = SalesPeakEngine.analyze(docs);
      expect(report.insights.any((s) => s.contains('هادئة جداً')), isTrue);
    });

    test('نصيحة متوسط قيمة الفاتورة', () {
      final docs = [
        _invoice(dateIso: '2026-12-01T10:00:00.000', total: 300),
        _invoice(dateIso: '2026-12-01T11:00:00.000', total: 100),
      ];
      final report = SalesPeakEngine.analyze(docs);
      expect(
        report.insights.any((s) => s.contains('متوسط قيمة الفاتورة')),
        isTrue,
      );
      final avgInsight = report.insights
          .where((s) => s.contains('متوسط قيمة الفاتورة'))
          .first;
      expect(avgInsight, contains('200'));
    });

    test('تنبيه تعدد العملات يظهر عند وجود عملات متعددة', () {
      final docs = [
        _invoice(dateIso: '2026-12-01T10:00:00.000', currency: 'ر.س'),
        _invoice(dateIso: '2026-12-01T11:00:00.000', currency: '\$'),
      ];
      final report = SalesPeakEngine.analyze(docs);
      expect(report.insights.any((s) => s.contains('عملات متعددة')), isTrue);
    });
  });

  group('SalesPeakEngine — نطاق التواريخ', () {
    test('يحدد أقدم وأحدث تاريخ في الفترة', () {
      final docs = [
        _invoice(dateIso: '2026-12-05T10:00:00.000'),
        _invoice(dateIso: '2026-12-01T10:00:00.000'),
        _invoice(dateIso: '2026-12-10T10:00:00.000'),
      ];
      final report = SalesPeakEngine.analyze(docs);
      expect(report.dateRangeStart, '2026-12-01T10:00:00.000');
      expect(report.dateRangeEnd, '2026-12-10T10:00:00.000');
    });
  });

  group('SalesPeakEngine — حتمية', () {
    test('نفس المدخلات تعطي نفس النتائج', () {
      final docs = [
        _invoice(dateIso: '2026-12-01T08:00:00.000', total: 100),
        _invoice(dateIso: '2026-12-01T14:00:00.000', total: 500),
        _invoice(dateIso: '2026-12-04T20:00:00.000', total: 200),
      ];
      final r1 = SalesPeakEngine.analyze(docs);
      final r2 = SalesPeakEngine.analyze(docs);
      expect(r1.totalCount, r2.totalCount);
      expect(r1.totalSales, r2.totalSales);
      expect(r1.peakHour?.hour, r2.peakHour?.hour);
      expect(r1.peakDay?.weekday, r2.peakDay?.weekday);
      expect(r1.insights, r2.insights);
    });

    test('ترتيب مختلف لنفس الفواتير يعطي نفس الذروة', () {
      final d1 = _invoice(dateIso: '2026-12-01T08:00:00.000', total: 100);
      final d2 = _invoice(dateIso: '2026-12-01T14:00:00.000', total: 500);
      final r1 = SalesPeakEngine.analyze([d1, d2]);
      final r2 = SalesPeakEngine.analyze([d2, d1]);
      expect(r1.peakHour?.hour, r2.peakHour?.hour);
      expect(r1.totalSales, r2.totalSales);
    });
  });

  group('SalesPeakEngine — weekdayLabel', () {
    test('أسماء أيام الأسبوع بالعربية', () {
      expect(weekdayLabel(1), 'الإثنين');
      expect(weekdayLabel(2), 'الثلاثاء');
      expect(weekdayLabel(3), 'الأربعاء');
      expect(weekdayLabel(4), 'الخميس');
      expect(weekdayLabel(5), 'الجمعة');
      expect(weekdayLabel(6), 'السبت');
      expect(weekdayLabel(7), 'الأحد');
    });

    test('قيمة خارج النطاق تعيد فاصل', () {
      expect(weekdayLabel(0), '—');
      expect(weekdayLabel(8), '—');
    });
  });

  group('SalesPeakEngine — تسمية الساعة', () {
    test('ساعة 0 = منتصف الليل', () {
      final docs = [_invoice(dateIso: '2026-12-01T00:00:00.000', total: 100)];
      final report = SalesPeakEngine.analyze(docs);
      expect(report.peakHour?.hour, 0);
      expect(report.insights.any((s) => s.contains('منتصف الليل')), isTrue);
    });

    test('ساعة 12 ظهراً', () {
      final docs = [_invoice(dateIso: '2026-12-01T12:00:00.000', total: 100)];
      final report = SalesPeakEngine.analyze(docs);
      expect(report.insights.any((s) => s.contains('ظهراً')), isTrue);
    });

    test('ساعة مسائية (15 → 3 مساءً)', () {
      final docs = [_invoice(dateIso: '2026-12-01T15:00:00.000', total: 100)];
      final report = SalesPeakEngine.analyze(docs);
      expect(report.insights.any((s) => s.contains('3 مساءً')), isTrue);
    });
  });

  group('SalesPeakEngine — سيناريوهات واقعية', () {
    test('متجر يفتح مساءً (ذروة 7-11 مساءً)', () {
      final docs = [
        _invoice(dateIso: '2026-12-01T19:00:00.000', total: 200),
        _invoice(dateIso: '2026-12-01T20:00:00.000', total: 300),
        _invoice(dateIso: '2026-12-01T21:00:00.000', total: 250),
        _invoice(dateIso: '2026-12-01T22:00:00.000', total: 150),
        _invoice(dateIso: '2026-12-01T14:00:00.000', total: 50),
      ];
      final report = SalesPeakEngine.analyze(docs);
      expect(report.peakHour?.hour, 20);
      expect(report.quietHour?.hour, 14);
      expect(report.totalSales, 950);
    });

    test('متجر أسبوعي (ذروة الجمعة والسبت)', () {
      final docs = [
        _invoice(dateIso: '2026-12-04T10:00:00.000', total: 500),
        _invoice(dateIso: '2026-12-05T10:00:00.000', total: 400),
        _invoice(dateIso: '2026-12-06T10:00:00.000', total: 100),
        _invoice(dateIso: '2026-12-01T10:00:00.000', total: 80),
      ];
      final report = SalesPeakEngine.analyze(docs);
      expect(report.peakDay?.weekday, 5);
      expect(report.quietDay?.weekday, 2);
    });

    test('توزيع متساوٍ لا يُنتج نصيحة هدوء', () {
      final docs = [
        _invoice(dateIso: '2026-12-01T08:00:00.000', total: 100),
        _invoice(dateIso: '2026-12-01T09:00:00.000', total: 110),
        _invoice(dateIso: '2026-12-01T10:00:00.000', total: 120),
      ];
      final report = SalesPeakEngine.analyze(docs);
      expect(
        report.insights.any((s) => s.contains('هادئة جداً')),
        isFalse,
        reason: 'ratio = 120/100 = 1.2 < 3 → لا نصيحة',
      );
    });
  });
}
