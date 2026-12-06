import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/import_engine.dart';
import 'package:fatoora/intelligence/migration_presets.dart';

void main() {
  group('MigrationPreset — mapColumn', () {
    test('دفترة منتجات: Name → name', () {
      final preset = findPresetById('daftra_products')!;
      expect(preset.mapColumn('Name'), ImportField.name);
      expect(preset.mapColumn('name'), ImportField.name); // غير حساس للحالة
      expect(preset.mapColumn('  Name  '), ImportField.name); // تقليم المسافات
    });

    test('دفترة منتجات: Product Code → code', () {
      final preset = findPresetById('daftra_products')!;
      expect(preset.mapColumn('Product Code'), ImportField.code);
    });

    test('دفترة منتجات: Retail Price → price', () {
      final preset = findPresetById('daftra_products')!;
      expect(preset.mapColumn('Retail Price'), ImportField.price);
    });

    test('دفترة منتجات: Buy Price → cost', () {
      final preset = findPresetById('daftra_products')!;
      expect(preset.mapColumn('Buy Price'), ImportField.cost);
    });

    test('دفترة منتجات: Barcode → code', () {
      final preset = findPresetById('daftra_products')!;
      expect(preset.mapColumn('Barcode'), ImportField.code);
    });

    test('دفترة منتجات: Stock Level → qty', () {
      final preset = findPresetById('daftra_products')!;
      expect(preset.mapColumn('Stock Level'), ImportField.qty);
    });

    test('دفترة منتجات: Description → note', () {
      final preset = findPresetById('daftra_products')!;
      expect(preset.mapColumn('Description'), ImportField.note);
    });

    test('دفترة منتجات: عمود غير معروف → none', () {
      final preset = findPresetById('daftra_products')!;
      expect(preset.mapColumn('Brand'), ImportField.none);
      expect(preset.mapColumn('XYZ غير موجود'), ImportField.none);
      expect(preset.mapColumn(''), ImportField.none);
    });

    test('دفترة عملاء: Business Name → name', () {
      final preset = findPresetById('daftra_customers')!;
      expect(preset.mapColumn('Business Name'), ImportField.name);
      expect(preset.mapColumn('business name'), ImportField.name);
    });

    test('دفترة عملاء: VAT Number → taxNumber', () {
      final preset = findPresetById('daftra_customers')!;
      expect(preset.mapColumn('VAT Number'), ImportField.taxNumber);
    });

    test('دفترة عملاء: C.R → taxNumber (السجل التجاري)', () {
      final preset = findPresetById('daftra_customers')!;
      expect(preset.mapColumn('C.R'), ImportField.taxNumber);
    });

    test('دفترة عملاء: Unified Number → taxNumber', () {
      final preset = findPresetById('daftra_customers')!;
      expect(preset.mapColumn('Unified Number'), ImportField.taxNumber);
    });

    test('دفترة عملاء: Telephone و Mobile → phone', () {
      final preset = findPresetById('daftra_customers')!;
      expect(preset.mapColumn('Telephone'), ImportField.phone);
      expect(preset.mapColumn('Mobile'), ImportField.phone);
    });

    test('دفترة عملاء: Email → email', () {
      final preset = findPresetById('daftra_customers')!;
      expect(preset.mapColumn('Email'), ImportField.email);
    });

    test('دفترة عملاء: Address و City → address', () {
      final preset = findPresetById('daftra_customers')!;
      expect(preset.mapColumn('Address'), ImportField.address);
      expect(preset.mapColumn('City'), ImportField.address);
    });

    test('قالب عربي عام: الأسماء العربية الشائعة', () {
      final preset = findPresetById('generic_arabic')!;
      expect(preset.mapColumn('اسم الصنف'), ImportField.name);
      expect(preset.mapColumn('السعر'), ImportField.price);
      expect(preset.mapColumn('الكمية'), ImportField.qty);
      expect(preset.mapColumn('اسم العميل'), ImportField.name);
      expect(preset.mapColumn('رقم الهاتف'), ImportField.phone);
      expect(preset.mapColumn('الرقم الضريبي'), ImportField.taxNumber);
      expect(preset.mapColumn('السجل التجاري'), ImportField.taxNumber);
    });

    test('تطبيع المسافات: "اسم  الصنف" (مسافتان) يُطابق', () {
      final preset = findPresetById('generic_arabic')!;
      expect(preset.mapColumn('اسم  الصنف'), ImportField.name);
      expect(preset.mapColumn('  اسم الصنف  '), ImportField.name);
    });
  });

  group('MigrationPreset — supports', () {
    test('دفترة منتجات يدعم items وauto فقط', () {
      final preset = findPresetById('daftra_products')!;
      expect(preset.supports(ImportTarget.items), isTrue);
      expect(preset.supports(ImportTarget.auto), isTrue);
      expect(preset.supports(ImportTarget.customers), isFalse);
      expect(preset.supports(ImportTarget.invoice), isFalse);
    });

    test('دفترة عملاء يدعم customers وauto فقط', () {
      final preset = findPresetById('daftra_customers')!;
      expect(preset.supports(ImportTarget.customers), isTrue);
      expect(preset.supports(ImportTarget.auto), isTrue);
      expect(preset.supports(ImportTarget.items), isFalse);
    });

    test('قالب عربي عام يدعم الجميع (إلا الفاتورة)', () {
      final preset = findPresetById('generic_arabic')!;
      expect(preset.supports(ImportTarget.auto), isTrue);
      expect(preset.supports(ImportTarget.items), isTrue);
      expect(preset.supports(ImportTarget.customers), isTrue);
      expect(preset.supports(ImportTarget.invoice), isFalse);
    });
  });

  group('findPresetById', () {
    test('معرّف موجود يعيد القالب', () {
      expect(findPresetById('daftra_products'), isNotNull);
      expect(findPresetById('daftra_customers'), isNotNull);
      expect(findPresetById('generic_arabic'), isNotNull);
    });

    test('معرّف غير موجود يعيد null', () {
      expect(findPresetById('nonexistent'), isNull);
      expect(findPresetById(''), isNull);
    });

    test('كل المعرّفات فريدة', () {
      final ids = kMigrationPresets.map((p) => p.id).toList();
      expect(ids.toSet().length, ids.length, reason: 'معرّفات مكررة');
    });
  });

  group('presetsForTarget', () {
    test('items يعيد قوالب الأصناف فقط', () {
      final presets = presetsForTarget(ImportTarget.items);
      expect(presets, isNotEmpty);
      for (final p in presets) {
        expect(p.supports(ImportTarget.items), isTrue);
      }
      // دفترة منتجات والقالب العربي العام يدعمان items.
      expect(presets.any((p) => p.id == 'daftra_products'), isTrue);
      expect(presets.any((p) => p.id == 'generic_arabic'), isTrue);
      // دفترة عملاء لا تدعم items.
      expect(presets.any((p) => p.id == 'daftra_customers'), isFalse);
    });

    test('customers يعيد قوالب العملاء فقط', () {
      final presets = presetsForTarget(ImportTarget.customers);
      expect(presets, isNotEmpty);
      for (final p in presets) {
        expect(p.supports(ImportTarget.customers), isTrue);
      }
      expect(presets.any((p) => p.id == 'daftra_customers'), isTrue);
      expect(presets.any((p) => p.id == 'generic_arabic'), isTrue);
      expect(presets.any((p) => p.id == 'daftra_products'), isFalse);
    });

    test('invoice لا يدعم أي قالب', () {
      expect(presetsForTarget(ImportTarget.invoice), isEmpty);
    });

    test('auto يعيد كل القوالب', () {
      final presets = presetsForTarget(ImportTarget.auto);
      expect(presets.length, kMigrationPresets.length);
    });
  });

  group('applyPresetToFields', () {
    test('null preset يعيد existing كما هو', () {
      final existing = [ImportField.name, ImportField.none, ImportField.price];
      final result = applyPresetToFields(
        tableHeaders: ['Name', 'XYZ', 'Price'],
        existing: existing,
        preset: null,
      );
      expect(result, same(existing));
    });

    test('أطوال مختلفة تعيد existing كما هو (حماية)', () {
      final preset = findPresetById('daftra_products')!;
      final existing = [ImportField.name, ImportField.price];
      final result = applyPresetToFields(
        tableHeaders: ['Name', 'Price', 'Extra'], // طول مختلف
        existing: existing,
        preset: preset,
      );
      expect(result, same(existing));
    });

    test('القالب يُطبَّق كـ override فوق المطابقة العامة', () {
      final preset = findPresetById('daftra_products')!;
      // existing من المطابقة العامة — بعضها صحيح وبعضها none.
      final existing = [
        ImportField.name, // Name — صحيح
        ImportField.none, // Product Code — لم يُطابق عام
        ImportField.none, // Retail Price — لم يُطابق عام
        ImportField.none, // Buy Price — لم يُطابق عام
      ];
      final result = applyPresetToFields(
        tableHeaders: ['Name', 'Product Code', 'Retail Price', 'Buy Price'],
        existing: existing,
        preset: preset,
      );
      expect(result[0], ImportField.name); // بقي كما هو
      expect(result[1], ImportField.code); // عُيِّن بالقالب
      expect(result[2], ImportField.price); // عُيِّن بالقالب
      expect(result[3], ImportField.cost); // عُيِّن بالقالب
    });

    test('القالب لا يكسر التعيينات الصحيحة الموجودة', () {
      final preset = findPresetById('daftra_products')!;
      final existing = [
        ImportField.name,
        ImportField.price, // سعر — صحيح من المطابقة العامة
      ];
      // الـ header 'Name' يطابق name في القالب، لكن existing[name] != none
      // فيُستبدل بالقالب (نفس القيمة هنا).
      final result = applyPresetToFields(
        tableHeaders: ['Name', 'Retail Price'],
        existing: existing,
        preset: preset,
      );
      expect(result[0], ImportField.name);
      expect(result[1], ImportField.price);
    });

    test('عمود غير معروف في القالب يُترك كما هو', () {
      final preset = findPresetById('daftra_products')!;
      final existing = [ImportField.name, ImportField.note];
      final result = applyPresetToFields(
        tableHeaders: ['Name', 'Brand'], // Brand = none في القالب
        existing: existing,
        preset: preset,
      );
      expect(result[0], ImportField.name); // عُيِّن بالقالب
      expect(result[1], ImportField.note); // بقي كما هو (القالب أعاد none)
    });

    test('قائمة فارغة تعيد فارغة', () {
      final preset = findPresetById('daftra_products')!;
      final result = applyPresetToFields(
        tableHeaders: const [],
        existing: const [],
        preset: preset,
      );
      expect(result, isEmpty);
    });

    test('دورة كاملة: ملف دفترة منتجات بكل الأعمدة', () {
      final preset = findPresetById('daftra_products')!;
      // الأعمدة الـ16 من قالب دفترة الرسمي.
      const headers = [
        'Name',
        'Description',
        'Product Code',
        'Barcode',
        'Type',
        'Retail Price',
        'Buy Price',
        'Minimum Price',
        'Tax1',
        'Tax2',
        'Category',
        'Brand',
        'Warehouse',
        'Supplier',
        'Stock Level',
        'Track Stock',
      ];
      // existing: المحرك العام قد يطابق بعضها.
      final existing = [for (final h in headers) mapHeaderToField(h)];
      final result = applyPresetToFields(
        tableHeaders: headers,
        existing: existing,
        preset: preset,
      );
      // التحقق من التعيينات الصحيحة بعد القالب.
      expect(result[0], ImportField.name); // Name
      expect(result[1], ImportField.note); // Description
      expect(result[2], ImportField.code); // Product Code
      expect(result[3], ImportField.code); // Barcode
      expect(result[5], ImportField.price); // Retail Price
      expect(result[6], ImportField.cost); // Buy Price
      expect(result[14], ImportField.qty); // Stock Level
    });

    test('دورة كاملة: ملف دفترة عملاء', () {
      final preset = findPresetById('daftra_customers')!;
      const headers = [
        'Business Name',
        'First Name',
        'Last Name',
        'Email',
        'Client Number',
        'Telephone',
        'Mobile',
        'Address',
        'City',
        'VAT Number',
      ];
      final existing = [for (final h in headers) mapHeaderToField(h)];
      final result = applyPresetToFields(
        tableHeaders: headers,
        existing: existing,
        preset: preset,
      );
      expect(result[0], ImportField.name); // Business Name
      expect(result[3], ImportField.email); // Email
      expect(result[5], ImportField.phone); // Telephone
      expect(result[6], ImportField.phone); // Mobile
      expect(result[7], ImportField.address); // Address
      expect(result[9], ImportField.taxNumber); // VAT Number
    });
  });

  group('kMigrationPresets — سلامة البيانات', () {
    test('كل قالب له معرّف واسم ووصف غير فارغة', () {
      for (final p in kMigrationPresets) {
        expect(p.id, isNotEmpty, reason: 'معرّف فارغ');
        expect(p.name, isNotEmpty, reason: 'اسم فارغ: ${p.id}');
        expect(p.description, isNotEmpty, reason: 'وصف فارغ: ${p.id}');
      }
    });

    test('كل قالب له sampleColumns غير فارغة', () {
      for (final p in kMigrationPresets) {
        expect(p.sampleColumns, isNotEmpty, reason: 'لا عينة أعمدة: ${p.id}');
      }
    });

    test('كل قالب له columnMappings غير فارغة', () {
      for (final p in kMigrationPresets) {
        expect(p.columnMappings, isNotEmpty, reason: 'لا تعيينات: ${p.id}');
      }
    });

    test('كل قالب يدعم auto على الأقل', () {
      for (final p in kMigrationPresets) {
        expect(
          p.supports(ImportTarget.auto),
          isTrue,
          reason: 'لا يدعم auto: ${p.id}',
        );
      }
    });

    test('لا قالب يدعم invoice (الفاتورة لها مسار خاص)', () {
      for (final p in kMigrationPresets) {
        expect(
          p.supports(ImportTarget.invoice),
          isFalse,
          reason: 'يدعم invoice: ${p.id}',
        );
      }
    });
  });
}
