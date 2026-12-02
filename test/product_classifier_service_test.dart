/// اختبارات: خدمة تصنيف المنتجات بالذكاء الاصطناعي — الطبقة النقية (الترجمة
/// والتصنيف) بلا جهاز. الـML Kit نفسه يتطلب جهازاً فلا يُختبر هنا.
library;

import 'package:fatoora/scanning/product_classifier_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ProductClassifierService.translateLabel', () {
    test('ترجمة مباشرة للتصنيفات الشائعة', () {
      expect(ProductClassifierService.translateLabel('Apple'), 'تفاح');
      expect(ProductClassifierService.translateLabel('Coffee'), 'قهوة');
      expect(ProductClassifierService.translateLabel('Shirt'), 'قميص');
      expect(ProductClassifierService.translateLabel('Laptop'), 'حاسوب محمول');
    });

    test('مطابقة غير حساسة للحالة', () {
      expect(ProductClassifierService.translateLabel('apple'), 'تفاح');
      expect(ProductClassifierService.translateLabel('COFFEE'), 'قهوة');
      expect(ProductClassifierService.translateLabel('Shirt'), 'قميص');
    });

    test('مطابقة جزئية لكلمة ضمن تصنيف مركب', () {
      expect(ProductClassifierService.translateLabel('Coffee cup'),
          isNotEmpty);
      // "Coffee cup" يحوي "Coffee" و"Cup" — يطابق أول طول > 3.
    });

    test('تصنيف غير معروف يعيد سلسلة فارغة', () {
      expect(ProductClassifierService.translateLabel('QuantumWidget'), '');
      expect(ProductClassifierService.translateLabel(''), '');
    });
  });

  group('ProductClassifierService.categoryForLabel', () {
    test('أطعمة → أغذية', () {
      expect(ProductClassifierService.categoryForLabel('Apple'), 'أغذية');
      expect(ProductClassifierService.categoryForLabel('Rice'), 'أغذية');
      expect(ProductClassifierService.categoryForLabel('Bread'), 'أغذية');
    });

    test('مشروبات → مشروبات', () {
      expect(ProductClassifierService.categoryForLabel('Coffee'), 'مشروبات');
      expect(ProductClassifierService.categoryForLabel('Juice'), 'مشروبات');
      expect(ProductClassifierService.categoryForLabel('Water'), 'مشروبات');
    });

    test('ملابس → ملابس', () {
      expect(ProductClassifierService.categoryForLabel('Shirt'), 'ملابس');
      expect(ProductClassifierService.categoryForLabel('Pants'), 'ملابس');
    });

    test('أحذية → أحذية', () {
      expect(ProductClassifierService.categoryForLabel('Shoe'), 'أحذية');
      expect(ProductClassifierService.categoryForLabel('Footwear'), 'أحذية');
    });

    test('إلكترونيات → إلكترونيات', () {
      expect(
        ProductClassifierService.categoryForLabel('Smartphone'),
        'إلكترونيات',
      );
      expect(
        ProductClassifierService.categoryForLabel('Headphone'),
        'إلكترونيات',
      );
    });

    test('أثاث → أثاث', () {
      expect(ProductClassifierService.categoryForLabel('Chair'), 'أثاث');
      expect(ProductClassifierService.categoryForLabel('Table'), 'أثاث');
    });

    test('ألبان → ألبان', () {
      expect(ProductClassifierService.categoryForLabel('Milk'), 'ألبان');
      expect(ProductClassifierService.categoryForLabel('Cheese'), 'ألبان');
    });

    test('لحوم → لحوم', () {
      expect(ProductClassifierService.categoryForLabel('Chicken'), 'لحوم');
      expect(ProductClassifierService.categoryForLabel('Fish'), 'لحوم');
    });

    test('تصنيف غير معروف يعيد سلسلة فارغة', () {
      expect(ProductClassifierService.categoryForLabel('QuantumWidget'), '');
      expect(ProductClassifierService.categoryForLabel(''), '');
    });

    test('مطابقة غير حساسة للحالة للتصنيف', () {
      expect(ProductClassifierService.categoryForLabel('apple'), 'أغذية');
      expect(ProductClassifierService.categoryForLabel('LAPTOP'), 'إلكترونيات');
    });
  });

  group('ProductClassificationResult', () {
    test('isEmpty=true للقائمة الفارغة', () {
      const result = ProductClassificationResult(
        labels: [],
        suggestedName: '',
        suggestedCategory: '',
      );
      expect(result.isEmpty, isTrue);
    });

    test('isEmpty=false للقائمة المأهولة', () {
      const result = ProductClassificationResult(
        labels: [
          ProductLabelSuggestion(
            labelEn: 'Apple',
            labelAr: 'تفاح',
            confidence: 0.9,
          ),
        ],
        suggestedName: 'تفاح',
        suggestedCategory: 'أغذية',
      );
      expect(result.isEmpty, isFalse);
      expect(result.suggestedName, 'تفاح');
      expect(result.suggestedCategory, 'أغذية');
    });
  });
}
