import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/quick_shortcuts_engine.dart';

void main() {
  group('QuickShortcutId — الأسماء والأوصاف', () {
    test('كل معرّف له label عربي غير فارغ', () {
      for (final s in QuickShortcutId.values) {
        expect(s.label, isNotEmpty, reason: 'label فارغ: $s');
      }
    });

    test('كل معرّف له description غير فارغ', () {
      for (final s in QuickShortcutId.values) {
        expect(s.description, isNotEmpty, reason: 'description فارغ: $s');
      }
    });

    test('القيم المتوقعة موجودة', () {
      expect(QuickShortcutId.values.length, greaterThanOrEqualTo(10));
      expect(QuickShortcutId.values, contains(QuickShortcutId.newInvoice));
      expect(QuickShortcutId.values, contains(QuickShortcutId.pos));
      expect(QuickShortcutId.values, contains(QuickShortcutId.reports));
      expect(QuickShortcutId.values, contains(QuickShortcutId.salesPeak));
    });

    test('لا تكرار في الـ enum', () {
      final values = QuickShortcutId.values.toSet();
      expect(values.length, QuickShortcutId.values.length);
    });
  });

  group('QuickShortcutsEngine — defaultShortcuts', () {
    test('الافتراضي يحوي 4 اختصارات', () {
      expect(QuickShortcutsEngine.defaultShortcuts.length, 4);
    });

    test('الافتراضي يبدأ بفاتورة جديدة', () {
      expect(
        QuickShortcutsEngine.defaultShortcuts.first,
        QuickShortcutId.newInvoice,
      );
    });

    test('الافتراضي صالح (لا تكرار، ضمن الحد)', () {
      expect(
        QuickShortcutsEngine.isValid(QuickShortcutsEngine.defaultShortcuts),
        isTrue,
      );
    });
  });

  group('QuickShortcutsEngine — isValid', () {
    test('قائمة فارغة صالحة', () {
      expect(QuickShortcutsEngine.isValid(const []), isTrue);
    });

    test('قائمة ضمن الحد صالحة', () {
      expect(
        QuickShortcutsEngine.isValid([
          QuickShortcutId.newInvoice,
          QuickShortcutId.pos,
        ]),
        isTrue,
      );
    });

    test('قائمة بالحد الأقصى صالحة', () {
      final list = QuickShortcutId.values
          .take(QuickShortcutsEngine.maxVisible)
          .toList();
      expect(QuickShortcutsEngine.isValid(list), isTrue);
    });

    test('قائمة تتجاوز الحد غير صالحة', () {
      final list = QuickShortcutId.values
          .take(QuickShortcutsEngine.maxVisible + 1)
          .toList();
      expect(QuickShortcutsEngine.isValid(list), isFalse);
    });

    test('قائمة بتكرار غير صالحة', () {
      const list = [QuickShortcutId.newInvoice, QuickShortcutId.newInvoice];
      expect(QuickShortcutsEngine.isValid(list), isFalse);
    });
  });

  group('QuickShortcutsEngine — add', () {
    test('إضافة اختصار جديد', () {
      final result = QuickShortcutsEngine.add([
        QuickShortcutId.newInvoice,
      ], QuickShortcutId.pos);
      expect(result.length, 2);
      expect(result, contains(QuickShortcutId.pos));
    });

    test('إضافة اختصار موجود لا تغير القائمة', () {
      final result = QuickShortcutsEngine.add([
        QuickShortcutId.newInvoice,
        QuickShortcutId.pos,
      ], QuickShortcutId.newInvoice);
      expect(result.length, 2);
    });

    test('إضافة عند الحد الأقصى لا تضيف', () {
      final full = QuickShortcutId.values
          .take(QuickShortcutsEngine.maxVisible)
          .toList();
      final result = QuickShortcutsEngine.add(
        full,
        QuickShortcutId.values[QuickShortcutsEngine.maxVisible],
      );
      expect(result.length, QuickShortcutsEngine.maxVisible);
    });
  });

  group('QuickShortcutsEngine — remove', () {
    test('حذف اختصار موجود', () {
      final result = QuickShortcutsEngine.remove([
        QuickShortcutId.newInvoice,
        QuickShortcutId.pos,
      ], QuickShortcutId.pos);
      expect(result.length, 1);
      expect(result, isNot(contains(QuickShortcutId.pos)));
    });

    test('حذف اختصار غير موجود لا يغير القائمة', () {
      final result = QuickShortcutsEngine.remove([
        QuickShortcutId.newInvoice,
      ], QuickShortcutId.pos);
      expect(result.length, 1);
    });

    test('حذف من قائمة فارغة يعيد فارغة', () {
      final result = QuickShortcutsEngine.remove(const [], QuickShortcutId.pos);
      expect(result, isEmpty);
    });
  });

  group('QuickShortcutsEngine — moveUp/moveDown', () {
    test('moveUp يحرك للأعلى', () {
      final result = QuickShortcutsEngine.moveUp([
        QuickShortcutId.newInvoice,
        QuickShortcutId.pos,
        QuickShortcutId.reports,
      ], QuickShortcutId.pos);
      expect(result[0], QuickShortcutId.pos);
      expect(result[1], QuickShortcutId.newInvoice);
      expect(result[2], QuickShortcutId.reports);
    });

    test('moveUp للعنصر الأول لا يغير', () {
      final result = QuickShortcutsEngine.moveUp([
        QuickShortcutId.newInvoice,
        QuickShortcutId.pos,
      ], QuickShortcutId.newInvoice);
      expect(result[0], QuickShortcutId.newInvoice);
      expect(result[1], QuickShortcutId.pos);
    });

    test('moveDown يحرك للأسفل', () {
      final result = QuickShortcutsEngine.moveDown([
        QuickShortcutId.newInvoice,
        QuickShortcutId.pos,
        QuickShortcutId.reports,
      ], QuickShortcutId.pos);
      expect(result[0], QuickShortcutId.newInvoice);
      expect(result[1], QuickShortcutId.reports);
      expect(result[2], QuickShortcutId.pos);
    });

    test('moveDown للعنصر الأخير لا يغير', () {
      final result = QuickShortcutsEngine.moveDown([
        QuickShortcutId.newInvoice,
        QuickShortcutId.pos,
      ], QuickShortcutId.pos);
      expect(result[0], QuickShortcutId.newInvoice);
      expect(result[1], QuickShortcutId.pos);
    });

    test('moveUp لمعرّف غير موجود لا يغير', () {
      final result = QuickShortcutsEngine.moveUp([
        QuickShortcutId.newInvoice,
      ], QuickShortcutId.pos);
      expect(result, [QuickShortcutId.newInvoice]);
    });
  });

  group('QuickShortcutsEngine — resetToDefault', () {
    test('يعيد القائمة الافتراضية', () {
      final result = QuickShortcutsEngine.resetToDefault();
      expect(result, QuickShortcutsEngine.defaultShortcuts);
    });

    test('النتيجة غير قابلة للتعديل', () {
      final result = QuickShortcutsEngine.resetToDefault();
      expect(() => result.add(QuickShortcutId.pos), throwsUnsupportedError);
    });
  });

  group('QuickShortcutsEngine — availableToAdd', () {
    test('يعيد الاختصارات غير الموجودة', () {
      final result = QuickShortcutsEngine.availableToAdd([
        QuickShortcutId.newInvoice,
        QuickShortcutId.pos,
      ]);
      expect(result, isNot(contains(QuickShortcutId.newInvoice)));
      expect(result, isNot(contains(QuickShortcutId.pos)));
      expect(result.length, QuickShortcutId.values.length - 2);
    });

    test('قائمة فارغة تعيد كل المتاح', () {
      final result = QuickShortcutsEngine.availableToAdd(const []);
      expect(result.length, QuickShortcutId.values.length);
    });

    test('قائمة كاملة تعيد فارغة', () {
      final result = QuickShortcutsEngine.availableToAdd(
        QuickShortcutId.values.toList(),
      );
      expect(result, isEmpty);
    });
  });

  group('QuickShortcutsEngine — fromIndices/toIndices', () {
    test('دورة كاملة: enum → indices → enum', () {
      final original = [
        QuickShortcutId.newInvoice,
        QuickShortcutId.pos,
        QuickShortcutId.reports,
      ];
      final indices = QuickShortcutsEngine.toIndices(original);
      final back = QuickShortcutsEngine.fromIndices(indices);
      expect(back, original);
    });

    test('قائمة فارغة', () {
      expect(QuickShortcutsEngine.toIndices(const []), isEmpty);
      expect(QuickShortcutsEngine.fromIndices(const []), isEmpty);
    });

    test('فهرس خارج النطاق يُتخطى', () {
      final result = QuickShortcutsEngine.fromIndices([0, 999, 1]);
      expect(result.length, 2);
      expect(result[0], QuickShortcutId.values[0]);
      expect(result[1], QuickShortcutId.values[1]);
    });

    test('فهرس سالب يُتخطى', () {
      final result = QuickShortcutsEngine.fromIndices([-1, 0]);
      expect(result.length, 1);
      expect(result[0], QuickShortcutId.values[0]);
    });

    test('toIndices حتمي', () {
      final list = [QuickShortcutId.newInvoice, QuickShortcutId.pos];
      expect(
        QuickShortcutsEngine.toIndices(list),
        QuickShortcutsEngine.toIndices(list),
      );
    });
  });

  group('QuickShortcutsEngine — حدود', () {
    test('maxVisible = 6', () {
      expect(QuickShortcutsEngine.maxVisible, 6);
    });

    test('minVisible = 0', () {
      expect(QuickShortcutsEngine.minVisible, 0);
    });

    test('allAvailable يعيد كل القيم', () {
      expect(QuickShortcutsEngine.allAvailable, QuickShortcutId.values);
    });
  });
}
