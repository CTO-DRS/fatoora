// اختبارات محرك المطابقة الذكية للدفعات الواردة: فلتر العملة،
// فلتر التاريخ، درجات المطابقة (التام/الجزئي/الزائد)، ذكر رقم
// المستند والفاتورة الأصلية واسم العميل في الملاحظة، تطبيع الأرقام
// العربية، ترتيب الاقتراحات، والرفض المبرر.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:fatoora/intelligence/payment_matching_engine.dart';

OpenDocCandidate doc(
  int id,
  String number,
  String client,
  double remaining, {
  String currency = 'ر.س',
  String date = '2026-11-01T00:00:00.000',
  String type = 'فاتورة',
  String ref = '',
}) => OpenDocCandidate(
  id: id,
  docNumber: number,
  docTypeLabel: type,
  clientName: client,
  currency: currency,
  remaining: remaining,
  dateIso: date,
  refNumber: ref,
);

IncomingPaymentProbe probe(
  double amount, {
  String currency = 'ر.س',
  String date = '2026-11-20T00:00:00.000',
  String note = '',
}) => IncomingPaymentProbe(
  amount: amount,
  currency: currency,
  dateIso: date,
  note: note,
);

void main() {
  group('المطابقة التامة', () {
    test('المبلغ المساوي للمتبقي يتصدر بثقة عالية', () {
      final r = PaymentMatchingEngine.match(probe(1150), [
        doc(1, 'FTR-0001', 'شركة النور', 1150),
      ]);
      expect(r.suggestions, hasLength(1));
      expect(r.scannedCount, 1);
      expect(r.suggestions.first.confidence, greaterThanOrEqualTo(0.55));
      expect(
        r.suggestions.first.reasons.any((x) => x.contains('يطابق المتبقي')),
        isTrue,
      );
      expect(r.warnings, isEmpty);
    });
  });

  group('الملاحظة تذكر رقم المستند', () {
    test('المرشح المذكور رقمه يتصدر رغم اختلاف المبلغ', () {
      final r = PaymentMatchingEngine.match(
        probe(500, note: 'تحويل بنكي عن فاتورة FTR-0007'),
        [
          doc(
            2,
            'FTR-0001',
            'شركة النور',
            900,
            date: '2026-11-05T00:00:00.000',
          ),
          doc(
            3,
            'FTR-0007',
            'مؤسسة الرياض',
            800,
            date: '2026-11-10T00:00:00.000',
          ),
        ],
      );
      expect(r.suggestions, hasLength(1));
      expect(r.suggestions.first.doc.docNumber, 'FTR-0007');
      expect(r.suggestions.first.confidence, greaterThanOrEqualTo(0.40));
      expect(
        r.suggestions.first.reasons.any((x) => x.contains('تذكر رقم المستند')),
        isTrue,
      );
    });
  });

  group('الملاحظة تذكر اسم العميل', () {
    test('الاسم المطبَّع يُطابق رغم الهمزات', () {
      final r = PaymentMatchingEngine.match(
        probe(300, note: 'عن أحمد العتيبي — دفعة أولى'),
        [
          doc(
            4,
            'FTR-0002',
            'أحمد العتيبي',
            1500,
            date: '2026-11-02T00:00:00.000',
          ),
          doc(
            5,
            'FTR-0003',
            'شركة البحر',
            1500,
            date: '2026-11-03T00:00:00.000',
          ),
        ],
      );
      expect(r.suggestions.first.doc.clientName, 'أحمد العتيبي');
      expect(
        r.suggestions.first.reasons.any((x) => x.contains('تذكر اسم العميل')),
        isTrue,
      );
    });
  });

  group('الأسماء القصيرة — حرفان مطبَّعان (v0.3.11)', () {
    test('الاسم بحرفين ككلمة مستقلة يُطابق بدرجة منخفضة', () {
      final r = PaymentMatchingEngine.match(
        probe(800, note: 'حوالة من عم — دفعة عن توريد'),
        [
          doc(
            10,
            'FTR-0011',
            'شركة البحر',
            800,
            date: '2026-11-02T00:00:00.000',
          ),
          doc(11, 'FTR-0010', 'عم', 800, date: '2026-11-02T00:00:00.000'),
        ],
      );
      expect(r.suggestions.first.doc.clientName, 'عم');
      // الفارق عن الطرف الآخر هو درجة الاسم القصير 0.10 وحدها.
      final top = r.suggestions.first.confidence;
      final other = r.suggestions.last.confidence;
      expect(top - other, closeTo(0.10, 0.001));
      expect(
        r.suggestions.first.reasons.any(
          (x) => x.contains('اسم العميل (عم) ككلمة مستقلة'),
        ),
        isTrue,
      );
    });

    test('الاسم القصير داخل كلمة أطول لا يُطابق — بلا إيجابيات زائفة', () {
      final r = PaymentMatchingEngine.match(
        probe(900, note: 'عمر حوالة بنكي يوم الخميس'),
        [
          doc(12, 'FTR-0012', 'عم', 900, date: '2026-11-01T00:00:00.000'),
          doc(
            13,
            'FTR-0013',
            'شركة النور',
            900,
            date: '2026-11-02T00:00:00.000',
          ),
        ],
      );
      // «عم» داخل «عمر» ليست كلمة مستقلة — لا تُطابق أبداً.
      for (final s in r.suggestions) {
        expect(s.reasons.any((x) => x.contains('اسم العميل (عم)')), isFalse);
      }
    });

    test('اسم بحرف واحد لا يُطابق حتى ككلمة مستقلة', () {
      final r = PaymentMatchingEngine.match(
        probe(700, note: 'دفع ف اللي علينا — تحويل'),
        [doc(14, 'FTR-0014', 'ف', 700)],
      );
      for (final s in r.suggestions) {
        expect(
          s.reasons.any((x) => x.contains('اسم العميل')),
          isFalse,
          reason: 'الحرف الواحد لا يُطابق أبداً مهما كان موضعه',
        );
      }
    });

    test('صياغة المورد تُستخدم مع الاسم القصير بجهة المشتريات', () {
      final r = PaymentMatchingEngine.match(
        probe(600, note: 'سدّد بل علي الحساب'),
        [doc(15, 'PUR-0007', 'بل', 600)],
        side: MatchSide.purchases,
      );
      expect(
        r.suggestions.first.reasons.any(
          (x) => x.contains('اسم المورد (بل) ككلمة مستقلة'),
        ),
        isTrue,
      );
    });
  });

  group('فلتر العملة', () {
    test('لا اقتراحات بعملة مختلفة وتحذير بعددها', () {
      final r = PaymentMatchingEngine.match(probe(1000, currency: 'ر.س'), [
        doc(6, 'FTR-0004', 'شركة النور', 1000, currency: 'USD'),
        doc(7, 'FTR-0005', 'شركة البحر', 1000, currency: 'USD'),
      ]);
      expect(r.suggestions, isEmpty);
      expect(
        r.warnings.any(
          (x) =>
              x.contains('لا توجد مستندات غير مسددة بعملة الدفعة') &&
              x.contains('بغيرها: 2'),
        ),
        isTrue,
      );
    });

    test('عملة غير محددة تفحص كل العملات بتحذير', () {
      final r = PaymentMatchingEngine.match(probe(700, currency: ''), [
        doc(8, 'FTR-0006', 'شركة النور', 700, currency: 'ر.س'),
        doc(9, 'INV-001', 'شركة البحر', 700, currency: 'USD'),
      ]);
      expect(r.suggestions, hasLength(2));
      expect(
        r.warnings.any((x) => x.contains('لم تُحدَّد عملة الدفعة')),
        isTrue,
      );
    });
  });

  group('فلتر التاريخ', () {
    test('المستند اللاحق لتاريخ الدفعة يُستبعد ويُذكر', () {
      final r = PaymentMatchingEngine.match(
        probe(600, date: '2026-11-20T00:00:00.000'),
        [
          doc(
            10,
            'FTR-0008',
            'شركة النور',
            600,
            date: '2026-11-25T00:00:00.000',
          ),
          doc(
            11,
            'FTR-0009',
            'شركة البحر',
            600,
            date: '2026-11-01T00:00:00.000',
          ),
        ],
      );
      expect(r.suggestions, hasLength(1));
      expect(r.suggestions.first.doc.docNumber, 'FTR-0009');
      expect(r.warnings.any((x) => x.contains('استُبعد 1 مستند')), isTrue);
    });
  });

  group('الدفعات الجزئية والزائدة', () {
    test('الجزئية وحدها دون العتبة مع تحذير التطابق الضعيف', () {
      final r = PaymentMatchingEngine.match(probe(400), [
        doc(12, 'FTR-0010', 'شركة النور', 2000),
      ]);
      expect(r.suggestions, isEmpty);
      expect(
        r.warnings.any(
          (x) => x.contains('لا يوجد تطابق قوي') && x.contains('عددها: 1'),
        ),
        isTrue,
      );
    });

    test('الزائد مع ذكر الرقم في الملاحظة يتجاوز العتبة', () {
      final r = PaymentMatchingEngine.match(
        probe(1500, note: 'سداد زائد عن FTR-0012 و FTR-0013'),
        [
          doc(
            14,
            'FTR-0012',
            'شركة النور',
            1000,
            date: '2026-11-02T00:00:00.000',
          ),
          doc(
            15,
            'FTR-0013',
            'شركة البحر',
            1000,
            date: '2026-11-03T00:00:00.000',
          ),
        ],
      );
      expect(r.suggestions, hasLength(2));
      expect(
        r.suggestions.first.reasons.any((x) => x.contains('يتجاوز المتبقي')),
        isTrue,
      );
    });
  });

  group('الترتيب والاقتطاع', () {
    test('التام فوق المذكور رقمه فوق الزائد', () {
      final r = PaymentMatchingEngine.match(
        probe(1000, note: 'دفعة واردة عن FTR-0015 و FTR-0016'),
        [
          doc(16, 'FTR-0014', 'أ', 1000, date: '2026-11-05T00:00:00.000'),
          doc(17, 'FTR-0015', 'ب', 2000, date: '2026-11-06T00:00:00.000'),
          doc(18, 'FTR-0016', 'ج', 100, date: '2026-11-07T00:00:00.000'),
        ],
      );
      expect(r.suggestions, hasLength(3));
      expect(r.suggestions.first.doc.docNumber, 'FTR-0014');
      expect(
        r.suggestions[0].confidence,
        greaterThanOrEqualTo(r.suggestions[1].confidence),
      );
      expect(
        r.suggestions[1].confidence,
        greaterThanOrEqualTo(r.suggestions[2].confidence),
      );
    });

    test('الحد الأقصى خمسة اقتراحات والمفحوصة سبعة', () {
      final cands = [
        for (var i = 0; i < 7; i++)
          doc(
            20 + i,
            'FTR-00${20 + i}',
            'عميل $i',
            500,
            date: '2026-11-0${i + 1}T00:00:00.000',
          ),
      ];
      final r = PaymentMatchingEngine.match(probe(500, note: 'دفعة'), cands);
      expect(r.suggestions, hasLength(5));
      expect(r.scannedCount, 7);
    });

    test('التعادل بالثقة يفضّل الأقدم', () {
      final r = PaymentMatchingEngine.match(probe(1000), [
        doc(
          36,
          'FTR-0037',
          'شركة النور',
          1000,
          date: '2026-11-10T00:00:00.000',
        ),
        doc(
          37,
          'FTR-0036',
          'شركة البحر',
          1000,
          date: '2026-11-01T00:00:00.000',
        ),
      ]);
      expect(r.suggestions.first.doc.docNumber, 'FTR-0036');
    });
  });

  group('الرفض المبرر', () {
    test('مبلغ غير صالح (صفر/سالب) تحذير بلا اقتراحات', () {
      for (final amount in [0.0, -50.0]) {
        final r = PaymentMatchingEngine.match(probe(amount), [
          doc(30, 'FTR-0020', 'شركة النور', 500),
        ]);
        expect(r.suggestions, isEmpty);
        expect(
          r.warnings.any((x) => x.contains('مبلغ الدفعة غير صالح')),
          isTrue,
        );
      }
    });

    test('لا مستندات أصلاً', () {
      final r = PaymentMatchingEngine.match(probe(300), []);
      expect(r.suggestions, isEmpty);
      expect(
        r.warnings.any((x) => x.contains('لا توجد مستندات غير مسددة أصلاً')),
        isTrue,
      );
    });

    test('المستند المسدد لا يُرشّح', () {
      final r = PaymentMatchingEngine.match(probe(300), [
        doc(32, 'FTR-0022', 'شركة النور', 0),
      ]);
      expect(r.suggestions, isEmpty);
      expect(
        r.warnings.any((x) => x.contains('لا توجد مستندات غير مسددة أصلاً')),
        isTrue,
      );
    });
  });

  group('حالات خاصة', () {
    test('الإشعار المرجعي: الفاتورة الأصلية في الملاحظة تتصدر', () {
      final r = PaymentMatchingEngine.match(
        probe(200, note: 'رد عن الفاتورة FTR-0030'),
        [
          doc(
            33,
            'CRN-0002',
            'شركة النور',
            200,
            ref: 'FTR-0030',
            date: '2026-11-05T00:00:00.000',
            type: 'إشعار دائن',
          ),
          doc(
            34,
            'FTR-0031',
            'شركة البحر',
            200,
            date: '2026-11-06T00:00:00.000',
          ),
        ],
      );
      expect(r.suggestions.first.doc.docNumber, 'CRN-0002');
      expect(
        r.suggestions.first.reasons.any((x) => x.contains('الفاتورة الأصلية')),
        isTrue,
      );
    });

    test('تطبيع الأرقام العربية-الهندية في رقم المستند', () {
      final r = PaymentMatchingEngine.match(
        probe(900, note: 'عن فاتورة FTR-٠٠٣٥'),
        [doc(35, 'FTR-0035', 'شركة النور', 900)],
      );
      expect(r.suggestions, hasLength(1));
      expect(r.suggestions.first.confidence, greaterThanOrEqualTo(0.80));
    });
  });

  group('جهة المشتريات (v0.3.9)', () {
    test('اسم المورد في الملاحظة يُذكر بصياغة المورد لا العميل', () {
      final r = PaymentMatchingEngine.match(
        probe(4000, note: 'حوالة لمؤسسة الصفوة'),
        [doc(40, 'PUR-0001', 'مؤسسة الصفوة', 4000)],
        side: MatchSide.purchases,
      );
      expect(r.suggestions, hasLength(1));
      expect(
        r.suggestions.first.reasons.any(
          (x) => x.contains('اسم المورد (مؤسسة الصفوة)'),
        ),
        isTrue,
      );
      expect(
        r.suggestions.first.reasons.any((x) => x.contains('اسم العميل')),
        isFalse,
      );
    });

    test('الدرجات نفسها حرفياً بين الجهتين — لا معادلة موازية', () {
      const p = IncomingPaymentProbe(
        amount: 1150,
        currency: 'ر.س',
        dateIso: '2026-11-20T00:00:00.000',
        note: 'تحويل عن FTR-0001 شركة النور',
      );
      final sales = PaymentMatchingEngine.match(p, [
        doc(41, 'FTR-0001', 'شركة النور', 1150),
      ], side: MatchSide.sales);
      final purch = PaymentMatchingEngine.match(p, [
        doc(41, 'FTR-0001', 'شركة النور', 1150),
      ], side: MatchSide.purchases);
      expect(purch.suggestions, hasLength(sales.suggestions.length));
      expect(
        purch.suggestions.first.confidence,
        sales.suggestions.first.confidence,
      );
      expect(
        purch.suggestions.first.doc.docNumber,
        sales.suggestions.first.doc.docNumber,
      );
    });

    test('الافتراضي مبيعات — الصياغة القديمة بلا انحدار', () {
      final r = PaymentMatchingEngine.match(
        probe(500, note: 'دفعة شركة النور'),
        [doc(42, 'FTR-0005', 'شركة النور', 500)],
      );
      expect(r.suggestions, hasLength(1));
      expect(
        r.suggestions.first.reasons.any(
          (x) => x.contains('اسم العميل (شركة النور)'),
        ),
        isTrue,
      );
    });

    test('جهة المشتريات مع رقم مستند مشتريات في الملاحظة', () {
      final r = PaymentMatchingEngine.match(
        probe(2300, note: 'سداد PUR-0009'),
        [doc(43, 'PUR-0009', 'شركة الخليج', 2300)],
        side: MatchSide.purchases,
      );
      expect(r.suggestions, hasLength(1));
      expect(
        r.suggestions.first.reasons.any((x) => x.contains('PUR-0009')),
        isTrue,
      );
      expect(r.suggestions.first.confidence, greaterThanOrEqualTo(0.80));
    });
  });
}
