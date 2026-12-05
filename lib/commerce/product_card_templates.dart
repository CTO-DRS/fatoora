/// قوالب بطاقات المنتج وخياراتها — يختار المستخدم القالب ويعدّله من قسم
/// الأصناف قبل حفظ الصنف، فتولد البطاقة جاهزة للمشاركة بهوية متجره.
///
/// الألوان تأتي دائماً من هوية المتجر (لوحة الشعار عبر BrandIdentityService
/// أو النعناعي/التيل الافتراضيان) — لا يوجد افتراض ذهبي ولا قالب يفرض لون
/// متجر بعينه. القوالب تختلف في التخطيط والمزاج فقط.
library;

import 'dart:convert';

/// قالب بطاقة منتج (تخطيط + مزاج بصري).
class ProductCardTemplate {
  const ProductCardTemplate({
    required this.id,
    required this.nameAr,
    required this.taglineAr,
    required this.dark,
  });

  /// معرف ثابت يُخزَّن في التفضيلات (لا يُعاد تسميته أبداً).
  final String id;

  /// اسم القالب المعروض للمستخدم.
  final String nameAr;

  /// وصف قصير يظهر تحت الاسم في منتقي القوالب.
  final String taglineAr;

  /// هل القالب داكن الخلفية (يؤثر على لون النصوص).
  final bool dark;
}

/// سجل القوالب المدمجة. الإضافة مستقبلاً باللاحق فقط (لا حذف ولا إعادة تسمية)
/// حتى تبقى التفضيلات المخزنة صالحة.
class ProductCardTemplates {
  ProductCardTemplates._();

  /// معرف القالب الافتراضي (يُستخدم كقيمة افتراضية في الخيارات).
  static const String mintLightId = 'mint_light';

  /// القالب الافتراضي — نفس تخطيط البطاقة الأصلي (فاتح بإطار بلون المتجر).
  static const ProductCardTemplate mintLight = ProductCardTemplate(
    id: mintLightId,
    nameAr: 'فاتح أنيق',
    taglineAr: 'خلفية بيضاء وإطار بلون متجرك',
    dark: false,
  );

  static const ProductCardTemplate darkLuxe = ProductCardTemplate(
    id: 'dark_luxe',
    nameAr: 'داكن فاخر',
    taglineAr: 'خلفية داكنة ولمعة بلون متجرك',
    dark: true,
  );

  static const ProductCardTemplate priceBadge = ProductCardTemplate(
    id: 'price_badge',
    nameAr: 'شارة السعر',
    taglineAr: 'السعر نجم البطاقة بشارة كبيرة',
    dark: false,
  );

  static const ProductCardTemplate minimal = ProductCardTemplate(
    id: 'minimal',
    nameAr: 'بسيط',
    taglineAr: 'مساحة بيضاء ونصوص خفيفة',
    dark: false,
  );

  static const List<ProductCardTemplate> all = [
    mintLight,
    darkLuxe,
    priceBadge,
    minimal,
  ];

  /// يعيد القالب بمعرفه، أو الافتراضي إن لم يوجد (تسامح مع تفضيلات قديمة).
  static ProductCardTemplate byId(String? id) {
    for (final t in all) {
      if (t.id == id) return t;
    }
    return mintLight;
  }
}

/// خيارات بطاقة منتج قابلة للتعديل من قسم الأصناف.
class ProductCardOptions {
  const ProductCardOptions({
    this.templateId = ProductCardTemplates.mintLightId,
    this.showPrice = true,
    this.showCode = true,
    this.showCategory = true,
    this.showPhone = true,
    this.enhanceImage = false,
  });

  final String templateId;
  final bool showPrice;
  final bool showCode;
  final bool showCategory;
  final bool showPhone;

  /// تحسين صورة المنتج تلقائياً (رفع التباين والتشبع بلطف) قبل التركيب.
  final bool enhanceImage;

  ProductCardTemplate get template => ProductCardTemplates.byId(templateId);

  ProductCardOptions copyWith({
    String? templateId,
    bool? showPrice,
    bool? showCode,
    bool? showCategory,
    bool? showPhone,
    bool? enhanceImage,
  }) {
    return ProductCardOptions(
      templateId: templateId ?? this.templateId,
      showPrice: showPrice ?? this.showPrice,
      showCode: showCode ?? this.showCode,
      showCategory: showCategory ?? this.showCategory,
      showPhone: showPhone ?? this.showPhone,
      enhanceImage: enhanceImage ?? this.enhanceImage,
    );
  }

  Map<String, Object?> toJson() => {
    't': templateId,
    'p': showPrice,
    'c': showCode,
    'g': showCategory,
    'h': showPhone,
    'e': enhanceImage,
  };

  static ProductCardOptions fromJson(Object? o) {
    if (o is! Map) return const ProductCardOptions();
    bool b(Object? v, bool d) => v is bool ? v : d;
    return ProductCardOptions(
      templateId: o['t'] is String
          ? o['t'] as String
          : ProductCardTemplates.mintLightId,
      showPrice: b(o['p'], true),
      showCode: b(o['c'], true),
      showCategory: b(o['g'], true),
      showPhone: b(o['h'], true),
      enhanceImage: b(o['e'], false),
    );
  }

  static String encodeMap(Map<String, ProductCardOptions> m) =>
      jsonEncode(m.map((k, v) => MapEntry(k, v.toJson())));

  /// يفك الخريطة كاملة؛ السجل التالف يسقط وحده.
  static Map<String, ProductCardOptions> decodeMap(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final j = jsonDecode(raw);
      if (j is! Map) return {};
      return {
        for (final e in j.entries)
          if (e.key is String && e.value is Map)
            e.key as String: ProductCardOptions.fromJson(e.value),
      };
    } catch (_) {
      return {};
    }
  }
}
