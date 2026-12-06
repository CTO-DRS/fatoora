/// خدمة تصنيف المنتجات بالذكاء الاصطناعي على الجهاز — مجاني وبلا إنترنت.
///
/// تستخدم ML Kit Image Labeling (النموذج الأساسي المضمّن، 400+ تصنيف) على
/// الجهاز تماماً: لا رفع صور، لا خدمة سحابية، لا مفتاح API. تُرجع
/// التصنيفات (عربية) والثقة، وتقترح اسماً للمنتج من أعلى تصنيف.
///
/// التصنيفات الإنجليزية للنموذج تُترجَم لعربية عبر خريطة محلية. النموذج
/// يعمل بلا إنترنت بعد أول تثبيت للملفات الأصلية (يضمّنها Android Gradle
/// تلقائياً عبر mlkit).
library;

import 'package:flutter/services.dart';
import 'package:google_mlkit_commons/google_mlkit_commons.dart';
import 'package:google_mlkit_image_labeling/google_mlkit_image_labeling.dart';

/// تصنيف مُقترح من الصورة: التسمية الإنجليزية والعربية والثقة (0..1).
class ProductLabelSuggestion {
  const ProductLabelSuggestion({
    required this.labelEn,
    required this.labelAr,
    required this.confidence,
  });

  final String labelEn;
  final String labelAr;
  final double confidence;

  bool get hasArabic => labelAr.isNotEmpty;
}

/// نتيجة اقتراح المنتج من الصورة: قائمة التصنيفات والاسم المقترح والتصنيف.
class ProductClassificationResult {
  const ProductClassificationResult({
    required this.labels,
    required this.suggestedName,
    required this.suggestedCategory,
  });

  /// كل التصنيفات المُكتشفة (مرتبة بالثقة تنازلياً).
  final List<ProductLabelSuggestion> labels;

  /// اسم المنتج المقترح (أعلى تصنيف عربي، أو الإنجليزي كبديل).
  final String suggestedName;

  /// التصنيف الأنسب (خريطة من التصنيف الأعلى لتصنيف المتجر الأنسب).
  final String suggestedCategory;

  bool get isEmpty => labels.isEmpty;
}

/// خدمة تصنيف المنتجات بالذكاء الاصطناعي على الجهاز.
class ProductClassifierService {
  ProductClassifierService._();
  static final ProductClassifierService instance = ProductClassifierService._();

  ImageLabeler? _labeler;

  /// تصنيف صورة من مسار ملف. يعيد قائمة التصنيفات والاقتراحات.
  Future<ProductClassificationResult> classifyImage(String path) async {
    final inputImage = InputImage.fromFilePath(path);
    return classifyInputImage(inputImage);
  }

  /// تصنيف [InputImage] جاهز. يعمل على Android وiOS (ML Kit).
  Future<ProductClassificationResult> classifyInputImage(
    InputImage inputImage,
  ) async {
    try {
      _labeler ??= ImageLabeler(
        options: ImageLabelerOptions(confidenceThreshold: 0.5),
      );
      final raw = await _labeler!.processImage(inputImage);
      final labels = <ProductLabelSuggestion>[];
      for (final l in raw) {
        final ar = _translateLabel(l.label);
        labels.add(
          ProductLabelSuggestion(
            labelEn: l.label,
            labelAr: ar,
            confidence: l.confidence,
          ),
        );
      }
      labels.sort((a, b) => b.confidence.compareTo(a.confidence));
      if (labels.isEmpty) {
        return const ProductClassificationResult(
          labels: [],
          suggestedName: '',
          suggestedCategory: '',
        );
      }
      final top = labels.first;
      return ProductClassificationResult(
        labels: labels,
        suggestedName: top.hasArabic ? top.labelAr : top.labelEn,
        suggestedCategory: _categoryForLabel(top.labelEn),
      );
    } on PlatformException {
      // المنصة غير مدعومة (ويب/سطح المكتب) — نُعيد نتيجة فارغة بدل الانهيار.
      return const ProductClassificationResult(
        labels: [],
        suggestedName: '',
        suggestedCategory: '',
      );
    } catch (_) {
      return const ProductClassificationResult(
        labels: [],
        suggestedName: '',
        suggestedCategory: '',
      );
    }
  }

  /// تحرير الموارد.
  Future<void> dispose() async {
    await _labeler?.close();
    _labeler = null;
  }

  /// خريطة ترجمة التصنيفات الإنجليزية الشائعة (نموذج ML Kit الأساسي) لعربية.
  /// تشمل المنتجات التجارية الأكثر شيوعاً في المتاجر الصغيرة.
  static const Map<String, String> _labelTranslations = {
    // أطعمة ومشروبات.
    'Food': 'طعام',
    'Beverage': 'مشروب',
    'Snack': 'وجبة خفيفة',
    'Fruit': 'فاكهة',
    'Vegetable': 'خضار',
    'Apple': 'تفاح',
    'Banana': 'موز',
    'Orange': 'برتقال',
    'Tomato': 'طماطم',
    'Carrot': 'جزر',
    'Potato': 'بطاطس',
    'Onion': 'بصل',
    'Bread': 'خبز',
    'Rice': 'أرز',
    'Pasta': 'معكرونة',
    'Cheese': 'جبن',
    'Milk': 'حليب',
    'Yogurt': 'لبن',
    'Egg': 'بيض',
    'Meat': 'لحم',
    'Chicken': 'دجاج',
    'Fish': 'سمك',
    'Coffee': 'قهوة',
    'Tea': 'شاي',
    'Juice': 'عصير',
    'Water': 'ماء',
    'Soda': 'مشروب غازي',
    'Chocolate': 'شوكولاتة',
    'Candy': 'حلوى',
    'Cookie': 'بسكويت',
    'Cake': 'كيك',
    // ملابس وأقمشة.
    'Clothing': 'ملابس',
    'Shirt': 'قميص',
    'Pants': 'سروال',
    'Trousers': 'سروال',
    'Dress': 'فستان',
    'Jacket': 'سترة',
    'Coat': 'معطف',
    'Shoe': 'حذاء',
    'Footwear': 'أحذية',
    'Sandal': 'صندل',
    'Sock': 'جوارب',
    'Hat': 'قبعة',
    'Cap': 'كاب',
    'Fabric': 'قماش',
    'Textile': 'نسيج',
    // إلكترونيات.
    'Electronics': 'إلكترونيات',
    'Phone': 'هاتف',
    'Mobile phone': 'هاتف محمول',
    'Smartphone': 'هاتف ذكي',
    'Tablet': 'جهاز لوحي',
    'Laptop': 'حاسوب محمول',
    'Computer': 'حاسوب',
    'Camera': 'كاميرا',
    'Headphone': 'سماعة',
    'Earphone': 'سماعة أذن',
    'Speaker': 'مكبر صوت',
    'Television': 'تلفاز',
    'Monitor': 'شاشة',
    'Charger': 'شاحن',
    'Cable': 'كابل',
    'Battery': 'بطارية',
    // أثاث ومنزل.
    'Furniture': 'أثاث',
    'Chair': 'كرسي',
    'Table': 'طاولة',
    'Desk': 'مكتب',
    'Bed': 'سرير',
    'Sofa': 'أريكة',
    'Couch': 'أريكة',
    'Cabinet': 'خزانة',
    'Shelf': 'رف',
    'Home appliance': 'جهاز منزلي',
    'Refrigerator': 'ثلاجة',
    'Washing machine': 'غسالة',
    'Microwave': 'ميكروويف',
    'Oven': 'فرن',
    'Stove': 'موقد',
    'Blender': 'خلاط',
    'Kettle': 'إبريق',
    'Cookware': 'أواني طبخ',
    'Dish': 'طبق',
    'Cup': 'كوب',
    'Glass': 'كأس',
    'Bottle': 'زجاجة',
    'Plate': 'صحن',
    'Bowl': 'وعاء',
    // مستحضرات تجميل وعناية.
    'Cosmetics': 'مستحضرات تجميل',
    'Perfume': 'عطر',
    'Lotion': 'لوشن',
    'Soap': 'صابون',
    'Shampoo': 'شامبو',
    'Toothpaste': 'معجون أسنان',
    'Skincare': 'عناية بالبشرة',
    // أدوات ومكتبية.
    'Tool': 'أداة',
    'Hardware': 'عدد',
    'Screwdriver': 'مفك',
    'Hammer': 'مطرقة',
    'Wrench': 'مفتاح ربط',
    'Office supplies': 'مستلزمات مكتبية',
    'Pen': 'قلم',
    'Pencil': 'قلم رصاص',
    'Paper': 'ورق',
    'Notebook': 'دفتر',
    'Book': 'كتاب',
    'Scissors': 'مقص',
    // أطفال وألعاب.
    'Toy': 'لعبة',
    'Game': 'لعبة',
    'Puzzle': 'أحجية',
    'Doll': 'دمية',
    // عام.
    'Product': 'منتج',
    'Package': 'عبوة',
    'Box': 'صندوق',
    'Container': 'حاوية',
    'Jar': 'برطمان',
    'Bag': 'كيس',
  };

  /// ترجمة تصنيف إنجليزي لعربي (فارغ إن لم يُعرف). عمومي للاختبار.
  static String translateLabel(String en) => _translateLabel(en);

  /// ترجمة تصنيف إنجليزي لعربي (فارغ إن لم يُعرف).
  static String _translateLabel(String en) {
    final key = en.trim();
    if (key.isEmpty) return '';
    // مطابقة مباشرة أولاً.
    final exact = _labelTranslations[key];
    if (exact != null) return exact;
    // مطابقة غير حساسة للحالة.
    final lower = key.toLowerCase();
    for (final entry in _labelTranslations.entries) {
      if (entry.key.toLowerCase() == lower) return entry.value;
    }
    // مطابقة جزئية: إن كان التصنيف يحوي كلمة معروفة.
    for (final entry in _labelTranslations.entries) {
      if (lower.contains(entry.key.toLowerCase()) && entry.key.length > 3) {
        return entry.value;
      }
    }
    return '';
  }

  /// خريطة التصنيف الأعلى لتصنيف المتجر الأنسب (لمساعدة التصفية).
  static const Map<String, String> _categoryMap = {
    // أطعمة.
    'Food': 'أغذية',
    'Beverage': 'مشروبات',
    'Snack': 'أغذية',
    'Fruit': 'أغذية',
    'Vegetable': 'أغذية',
    'Apple': 'أغذية',
    'Banana': 'أغذية',
    'Orange': 'أغذية',
    'Tomato': 'أغذية',
    'Carrot': 'أغذية',
    'Potato': 'أغذية',
    'Onion': 'أغذية',
    'Bread': 'أغذية',
    'Rice': 'أغذية',
    'Pasta': 'أغذية',
    'Cheese': 'ألبان',
    'Milk': 'ألبان',
    'Yogurt': 'ألبان',
    'Egg': 'ألبان',
    'Meat': 'لحوم',
    'Chicken': 'لحوم',
    'Fish': 'لحوم',
    'Coffee': 'مشروبات',
    'Tea': 'مشروبات',
    'Juice': 'مشروبات',
    'Water': 'مشروبات',
    'Soda': 'مشروبات',
    'Chocolate': 'حلويات',
    'Candy': 'حلويات',
    'Cookie': 'حلويات',
    'Cake': 'حلويات',
    // ملابس.
    'Clothing': 'ملابس',
    'Shirt': 'ملابس',
    'Pants': 'ملابس',
    'Trousers': 'ملابس',
    'Dress': 'ملابس',
    'Jacket': 'ملابس',
    'Coat': 'ملابس',
    'Shoe': 'أحذية',
    'Footwear': 'أحذية',
    'Sandal': 'أحذية',
    'Sock': 'ملابس',
    'Hat': 'ملابس',
    'Cap': 'ملابس',
    'Fabric': 'أقمشة',
    'Textile': 'أقمشة',
    // إلكترونيات.
    'Electronics': 'إلكترونيات',
    'Phone': 'إلكترونيات',
    'Mobile phone': 'إلكترونيات',
    'Smartphone': 'إلكترونيات',
    'Tablet': 'إلكترونيات',
    'Laptop': 'إلكترونيات',
    'Computer': 'إلكترونيات',
    'Camera': 'إلكترونيات',
    'Headphone': 'إلكترونيات',
    'Earphone': 'إلكترونيات',
    'Speaker': 'إلكترونيات',
    'Television': 'إلكترونيات',
    'Monitor': 'إلكترونيات',
    'Charger': 'إلكترونيات',
    'Cable': 'إلكترونيات',
    'Battery': 'إلكترونيات',
    // أثاث ومنزل.
    'Furniture': 'أثاث',
    'Chair': 'أثاث',
    'Table': 'أثاث',
    'Desk': 'أثاث',
    'Bed': 'أثاث',
    'Sofa': 'أثاث',
    'Couch': 'أثاث',
    'Cabinet': 'أثاث',
    'Shelf': 'أثاث',
    'Home appliance': 'أجهزة منزلية',
    'Refrigerator': 'أجهزة منزلية',
    'Washing machine': 'أجهزة منزلية',
    'Microwave': 'أجهزة منزلية',
    'Oven': 'أجهزة منزلية',
    'Stove': 'أجهزة منزلية',
    'Blender': 'أجهزة منزلية',
    'Kettle': 'أجهزة منزلية',
    'Cookware': 'أواني منزلية',
    'Dish': 'أواني منزلية',
    'Cup': 'أواني منزلية',
    'Glass': 'أواني منزلية',
    'Bottle': 'أواني منزلية',
    'Plate': 'أواني منزلية',
    'Bowl': 'أواني منزلية',
    // مستحضرات.
    'Cosmetics': 'مستحضرات تجميل',
    'Perfume': 'عطور',
    'Lotion': 'عناية شخصية',
    'Soap': 'عناية شخصية',
    'Shampoo': 'عناية شخصية',
    'Toothpaste': 'عناية شخصية',
    'Skincare': 'عناية شخصية',
    // أدوات ومكتبية.
    'Tool': 'أدوات',
    'Hardware': 'أدوات',
    'Screwdriver': 'أدوات',
    'Hammer': 'أدوات',
    'Wrench': 'أدوات',
    'Office supplies': 'مستلزمات مكتبية',
    'Pen': 'مستلزمات مكتبية',
    'Pencil': 'مستلزمات مكتبية',
    'Paper': 'مستلزمات مكتبية',
    'Notebook': 'مستلزمات مكتبية',
    'Book': 'مستلزمات مكتبية',
    'Scissors': 'مستلزمات مكتبية',
    // أطفال.
    'Toy': 'ألعاب',
    'Game': 'ألعاب',
    'Puzzle': 'ألعاب',
    'Doll': 'ألعاب',
  };

  /// تصنيف المتجر الأنسب لتسمية إنجليزية (فارغ = أخرى). عمومي للاختبار.
  static String categoryForLabel(String en) => _categoryForLabel(en);

  /// تصنيف المتجر الأنسب لتسمية إنجليزية (فارغ = أخرى).
  static String _categoryForLabel(String en) {
    final key = en.trim();
    if (key.isEmpty) return '';
    final exact = _categoryMap[key];
    if (exact != null) return exact;
    final lower = key.toLowerCase();
    for (final entry in _categoryMap.entries) {
      if (entry.key.toLowerCase() == lower) return entry.value;
    }
    for (final entry in _categoryMap.entries) {
      if (lower.contains(entry.key.toLowerCase()) && entry.key.length > 3) {
        return entry.value;
      }
    }
    return '';
  }
}
