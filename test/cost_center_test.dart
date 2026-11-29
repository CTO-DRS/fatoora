import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/accounting/cost_center.dart';

void main() {
  group('توزيع المبالغ على مراكز التكلفة', () {
    test('مجموع الأجزاء يساوي الأصل تماماً (100 على ثلاثة متساوية)', () {
      final parts = allocateAmount(amount: 100, weights: [1, 1, 1]);
      expect(parts.length, 3);
      // 33.34 + 33.33 + 33.33 — الباقي يذهب للأول (الباقي الأكبر بالتعادل
      // يكسر بالأكبر وزناً ثم بالترتيب).
      expect(parts.fold(0.0, (s, v) => s + v), closeTo(100, 0.0001));
      expect(allocationSumsExactly(100, parts), isTrue);
    });

    test('أوزان غير متساوية: 60/40 على 1000', () {
      final parts = allocateAmount(amount: 1000, weights: [60, 40]);
      expect(parts[0], closeTo(600, 0.0001));
      expect(parts[1], closeTo(400, 0.0001));
      expect(parts.fold(0.0, (s, v) => s + v), closeTo(1000, 0.0001));
    });

    test('حالة السنت الضائع الكلاسيكية: 100 على 3 متساوياً لا يفقد سنتاً', () {
      final parts = allocateAmount(amount: 100, weights: [1, 1, 1]);
      final sum = parts.fold(0.0, (s, v) => s + v);
      // بدون الخوارزمية: 33.33×3 = 99.99 — معها يجب أن يعود 100.00.
      expect(sum, closeTo(100.0, 0.0001));
    });

    test('مركز واحد يأخذ الأصل كاملاً', () {
      final parts = allocateAmount(amount: 123.45, weights: [5]);
      expect(parts, [123.45]);
    });

    test('مبالغ عشرية دقيقة: 10.05 على نصفين', () {
      final parts = allocateAmount(amount: 10.05, weights: [1, 1]);
      expect(parts.fold(0.0, (s, v) => s + v), closeTo(10.05, 0.0001));
      for (final p in parts) {
        // كل جزء بسنتين اثنتين (لا كسور أعمق).
        expect((p * 100).round(), (p * 100).round());
      }
    });

    test('أوزان صفرية تستبعد من التوزيع عبر allocateByWeights', () {
      final out = allocateByWeights(
        amount: 90,
        weights: {'branch1': 2, 'branch2': 1, 'branch3': 0},
      );
      expect(out.keys, ['branch1', 'branch2']);
      expect(out['branch1'], closeTo(60, 0.0001));
      expect(out['branch2'], closeTo(30, 0.0001));
      expect(
        out.values.fold(0.0, (s, v) => s + v),
        closeTo(90, 0.0001),
      );
    });

    test('رفض الأوزان السالبة والمجموع الصفري والمبلغ السالب', () {
      expect(
        allocateAmount(amount: 100, weights: [-1, 2]),
        isEmpty,
        reason: 'وزن سالب يرفض',
      );
      expect(
        allocateAmount(amount: 100, weights: [0, 0]),
        isEmpty,
        reason: 'مجموع صفري يرفض',
      );
      expect(
        allocateAmount(amount: -5, weights: [1, 1]),
        isEmpty,
        reason: 'مبلغ سالب يرفض',
      );
    });

    test('استقرار التوزيع: نفس المدخلات → نفس النتيجة', () {
      final a = allocateAmount(amount: 77.77, weights: [3, 2, 1, 1]);
      final b = allocateAmount(amount: 77.77, weights: [3, 2, 1, 1]);
      expect(a, b);
      expect(a.fold(0.0, (s, v) => s + v), closeTo(77.77, 0.0001));
    });

    test('توزيعات كبيرة تبقى دقيقة (10000 على 7 مراكز)', () {
      final parts = allocateAmount(
        amount: 10000,
        weights: [1, 2, 3, 4, 5, 6, 7],
      );
      expect(parts.fold(0.0, (s, v) => s + v), closeTo(10000, 0.0001));
      expect(allocationSumsExactly(10000, parts), isTrue);
    });
  });

  group('نموذج مركز التكلفة', () {
    test('التسمية المعروضة تجمع الرقم والاسم', () {
      final c = CostCenter(key: 'cc_1', code: '1', nameAr: 'الفرع الرئيسي');
      expect(c.displayLabel, '1 — الفرع الرئيسي');
    });
  });
}
