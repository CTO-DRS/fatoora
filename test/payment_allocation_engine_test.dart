/// اختبارات انحدار محرك توزيع الدفعة على أكثر من مستند — دفعة v0.3.10.
///
/// تغطي: التوزيع النموذجي ثلاثي المستندات، عدم الحاجة للتوزيع عند
/// تغطية مستند واحد، مطابقة أكبر متبقي بالضبط، الفائض غير الموزع،
/// رفض المبالغ غير الصالحة، فلتر العملة وفلتر التاريخ، ترتيب FIFO
/// وكسر التعادل برقم المستند، استبعاد المسدد، سطر الملخص، والتسامح
/// العشوي.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:fatoora/intelligence/payment_allocation_engine.dart';
import 'package:fatoora/intelligence/payment_matching_engine.dart';

OpenDocCandidate doc({
  required String num,
  required double remaining,
  required String date,
  String currency = 'SAR',
  String client = 'عميل',
  String type = 'فاتورة',
}) =>
    OpenDocCandidate(
      id: null,
      docNumber: num,
      docTypeLabel: type,
      clientName: client,
      currency: currency,
      remaining: remaining,
      dateIso: date,
    );

IncomingPaymentProbe probe(
  double amount, {
  String currency = 'SAR',
  String date = '2026-06-01',
  String note = '',
}) =>
    IncomingPaymentProbe(
      amount: amount,
      currency: currency,
      dateIso: date,
      note: note,
    );

void main() {
  group('محرك توزيع الدفعة على أكثر من مستند', () {
    test('التوزيع النموذجي على ثلاثة مستندات — FIFO كامل بلا فائض', () {
      final plan = PaymentAllocationEngine.allocate(
        probe(500),
        [
          doc(num: 'FTR-0002', remaining: 250, date: '2026-02-01'),
          doc(num: 'FTR-0001', remaining: 200, date: '2026-01-01'),
          doc(num: 'FTR-0003', remaining: 300, date: '2026-03-01'),
        ],
      );
      expect(plan.isMultiDoc, isTrue);
      expect(plan.entries, hasLength(3));
      // الأقدم أولاً رغم ترتيب القائمة.
      expect(plan.entries[0].doc.docNumber, 'FTR-0001');
      expect(plan.entries[0].allocated, closeTo(200, 0.001));
      expect(plan.entries[0].remainingAfter, closeTo(0, 0.001));
      expect(plan.entries[1].doc.docNumber, 'FTR-0002');
      expect(plan.entries[1].allocated, closeTo(250, 0.001));
      expect(plan.entries[1].remainingAfter, closeTo(0, 0.001));
      expect(plan.entries[2].doc.docNumber, 'FTR-0003');
      expect(plan.entries[2].allocated, closeTo(50, 0.001));
      expect(plan.entries[2].remainingAfter, closeTo(250, 0.001));
      expect(plan.allocatedTotal, closeTo(500, 0.001));
      expect(plan.unallocated, closeTo(0, 0.001));
    });

    test('لا توزيع عند تغطية أكبر متبقي وحده الدفعة', () {
      final plan = PaymentAllocationEngine.allocate(
        probe(250),
        [
          doc(num: 'FTR-0001', remaining: 200, date: '2026-01-01'),
          doc(num: 'FTR-0002', remaining: 300, date: '2026-02-01'),
        ],
      );
      expect(plan.entries, isEmpty);
      expect(plan.allocatedTotal, 0);
      expect(plan.unallocated, 0);
      expect(plan.warnings, isEmpty);
    });

    test('لا توزيع عند مطابقة أكبر متبقي بالضبط', () {
      final plan = PaymentAllocationEngine.allocate(
        probe(300),
        [
          doc(num: 'FTR-0001', remaining: 200, date: '2026-01-01'),
          doc(num: 'FTR-0002', remaining: 300, date: '2026-02-01'),
        ],
      );
      expect(plan.entries, isEmpty);
    });

    test('لا توزيع عند مبلغ أصغر من كل المتبقيات', () {
      final plan = PaymentAllocationEngine.allocate(
        probe(50),
        [doc(num: 'FTR-0001', remaining: 200, date: '2026-01-01')],
      );
      expect(plan.entries, isEmpty);
    });

    test('الفائض غير الموزع يُذكر بتحذير عربي واضح', () {
      final plan = PaymentAllocationEngine.allocate(
        probe(600),
        [
          doc(num: 'FTR-0001', remaining: 200, date: '2026-01-01'),
          doc(num: 'FTR-0002', remaining: 250, date: '2026-02-01'),
        ],
      );
      expect(plan.entries, hasLength(2));
      expect(plan.allocatedTotal, closeTo(450, 0.001));
      expect(plan.unallocated, closeTo(150, 0.001));
      expect(plan.warnings, isNotEmpty);
      expect(plan.warnings.any((w) => w.contains('فائض غير موزع')), isTrue);
      expect(
        plan.warnings.any((w) => w.contains('150')),
        isTrue,
        reason: 'التحذير يذكر قيمة الفائض',
      );
    });

    test('مستند وحيد متبقيه أقل من الدفعة — سطر واحد مع فائض', () {
      final plan = PaymentAllocationEngine.allocate(
        probe(300),
        [doc(num: 'FTR-0001', remaining: 200, date: '2026-01-01')],
      );
      expect(plan.entries, hasLength(1));
      expect(plan.isMultiDoc, isFalse);
      expect(plan.entries[0].allocated, closeTo(200, 0.001));
      expect(plan.unallocated, closeTo(100, 0.001));
      expect(plan.warnings, isNotEmpty);
    });

    test('رفض المبلغ غير الصالح — صفر وسالب ولا نهائي', () {
      for (final bad in [0.0, -100.0, double.infinity]) {
        final plan = PaymentAllocationEngine.allocate(
          probe(bad),
          [doc(num: 'FTR-0001', remaining: 200, date: '2026-01-01')],
        );
        expect(plan.entries, isEmpty);
        expect(
          plan.warnings.any((w) => w.contains('غير صالح')),
          isTrue,
        );
      }
    });

    test('فلتر العملة: مستند بعملة أخرى لا يدخل الخطة أبداً', () {
      final plan = PaymentAllocationEngine.allocate(
        probe(500),
        [
          doc(num: 'FTR-0001', remaining: 200, date: '2026-01-01',
              currency: 'SAR'),
          doc(num: 'FTR-0002', remaining: 400, date: '2026-02-01',
              currency: 'USD'),
        ],
      );
      expect(plan.entries, hasLength(1));
      expect(plan.entries[0].doc.docNumber, 'FTR-0001');
      expect(
        plan.entries.any((e) => e.doc.docNumber == 'FTR-0002'),
        isFalse,
      );
    });

    test('عملة الدفعة الفارغة تُفحص كل العملات بتحذير', () {
      final plan = PaymentAllocationEngine.allocate(
        probe(500, currency: ''),
        [
          doc(num: 'FTR-0001', remaining: 200, date: '2026-01-01',
              currency: 'SAR'),
          doc(num: 'FTR-0002', remaining: 400, date: '2026-02-01',
              currency: 'USD'),
        ],
      );
      expect(plan.entries, hasLength(2));
      expect(
        plan.warnings.any((w) => w.contains('لم تُحدَّد عملة الدفعة')),
        isTrue,
      );
    });

    test('فلتر التاريخ: مستند لاحق لتاريخ الدفعة يُستبعد بعدد صريح', () {
      final plan = PaymentAllocationEngine.allocate(
        probe(500, date: '2026-06-01'),
        [
          doc(num: 'FTR-0001', remaining: 200, date: '2026-01-01'),
          doc(num: 'FTR-0009', remaining: 400, date: '2026-07-01'),
        ],
      );
      expect(plan.entries, hasLength(1));
      expect(plan.entries[0].doc.docNumber, 'FTR-0001');
      expect(plan.warnings.any((w) => w.contains('بتاريخ لاحق')), isTrue);
    });

    test('المستند المسدد (متبقي صفر أو سالب) لا يدخل الخطة', () {
      final plan = PaymentAllocationEngine.allocate(
        probe(500),
        [
          doc(num: 'FTR-0001', remaining: 0, date: '2026-01-01'),
          doc(num: 'FTR-0002', remaining: -50, date: '2026-01-02'),
          doc(num: 'FTR-0003', remaining: 400, date: '2026-01-03'),
        ],
      );
      expect(plan.entries, hasLength(1));
      expect(plan.entries[0].doc.docNumber, 'FTR-0003');
      expect(plan.unallocated, closeTo(100, 0.001));
    });

    test('كسر التعادل في التاريخ برقم المستند تصاعدياً', () {
      final plan = PaymentAllocationEngine.allocate(
        probe(600),
        [
          doc(num: 'FTR-0007', remaining: 100, date: '2026-01-01'),
          doc(num: 'FTR-0003', remaining: 150, date: '2026-01-01'),
          doc(num: 'FTR-0009', remaining: 300, date: '2026-02-01'),
        ],
      );
      expect(plan.entries, hasLength(3));
      expect(plan.entries[0].doc.docNumber, 'FTR-0003');
      expect(plan.entries[0].allocated, closeTo(150, 0.001));
      expect(plan.entries[1].doc.docNumber, 'FTR-0007');
      expect(plan.entries[1].allocated, closeTo(100, 0.001));
      expect(plan.entries[2].doc.docNumber, 'FTR-0009');
      expect(plan.entries[2].allocated, closeTo(300, 0.001));
      expect(plan.unallocated, closeTo(50, 0.001));
    });

    test('سطر الملخص يحمل المستند والمخصص والمتبقي بعده', () {
      final plan = PaymentAllocationEngine.allocate(
        probe(500),
        [doc(num: 'FTR-0001', remaining: 200, date: '2026-01-01')],
      );
      final line = plan.entries.single.summaryLine;
      expect(line, contains('FTR-0001'));
      expect(line, contains('200'));
      expect(line, contains('0'));
    });

    test('قائمة مرشحين فارغة — تحذير بلا خطة', () {
      final plan = PaymentAllocationEngine.allocate(probe(500), []);
      expect(plan.entries, isEmpty);
      expect(
        plan.warnings.any((w) => w.contains('لا توجد مستندات غير مسددة')),
        isTrue,
      );
    });

    test('التسامح العشوي: تجاوز بالحد الفاصل لا يفتح توزيعاً', () {
      // أكبر متبقي 300 — الدفعة 300 + تسامح (0.01 + 0.15) لم تتجاوزه
      // فعلياً؛ الدفعة 302 تتجاوزه فتفتح التوزيع.
      final epsPlan = PaymentAllocationEngine.allocate(
        probe(300.01),
        [doc(num: 'FTR-0001', remaining: 300, date: '2026-01-01')],
      );
      expect(epsPlan.entries, isEmpty);
      final openPlan = PaymentAllocationEngine.allocate(
        probe(302),
        [doc(num: 'FTR-0001', remaining: 300, date: '2026-01-01')],
      );
      expect(openPlan.entries, hasLength(1));
      expect(openPlan.unallocated, closeTo(2, 0.001));
    });

    test('المخصص لا يتجاوز مبلغ الدفعة ولا متبقي أي مستند أبداً', () {
      // حصن عام على مدخلات عشوائية محكومة.
      final docs = [
        doc(num: 'FTR-0001', remaining: 150.5, date: '2026-01-01'),
        doc(num: 'FTR-0002', remaining: 220.25, date: '2026-01-15'),
        doc(num: 'FTR-0003', remaining: 90.75, date: '2026-02-01'),
      ];
      final plan = PaymentAllocationEngine.allocate(probe(1000), docs);
      final eps = PaymentAllocationEngine.exactEpsilonOf(1000);
      expect(plan.allocatedTotal, lessThanOrEqualTo(1000 + eps));
      for (final e in plan.entries) {
        expect(
          e.allocated,
          lessThanOrEqualTo(e.doc.remaining + eps),
        );
        expect(e.remainingAfter, greaterThanOrEqualTo(-eps));
      }
    });

    test('التكامل مع محرك المطابقة: نفس المرشحين للجهتين', () {
      // المحركان يشتركان في OpenDocCandidate وIncomingPaymentProbe
      // — لا مسار إدخال ثانٍ.
      final docs = [
        doc(num: 'FTR-0001', remaining: 200, date: '2026-01-01'),
        doc(num: 'FTR-0002', remaining: 400, date: '2026-02-01'),
      ];
      final match = PaymentMatchingEngine.match(probe(700), docs);
      final plan = PaymentAllocationEngine.allocate(probe(700), docs);
      expect(match.scannedCount, 2);
      expect(plan.entries, hasLength(2));
      expect(plan.entries[0].allocated, closeTo(200, 0.001));
      expect(plan.entries[1].allocated, closeTo(400, 0.001));
      expect(plan.unallocated, closeTo(100, 0.001));
    });
  });
}
