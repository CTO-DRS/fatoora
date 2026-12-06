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

  static bool isPoster(String id) =>
      id == royalPosterId || id == marblePosterId;

  static const String royalPosterId = 'royal_poster';
  static const String marblePosterId = 'marble_poster';

  /// بوستر تسويقي فاخر داكن: منصة وإضاءة وشارات وشريط اسم وصف مزايا.
  static const ProductCardTemplate royalPoster = ProductCardTemplate(
    id: royalPosterId,
    nameAr: 'بوستر ملكي',
    taglineAr: 'منصة وإضاءة وشارات بلون هوية متجرك',
    dark: true,
  );

  /// بوستر رخامي فاتح: بطاقة سعر معلقة وإطارات وأيقونات مزايا.
  static const ProductCardTemplate marblePoster = ProductCardTemplate(
    id: marblePosterId,
    nameAr: 'بوستر رخامي',
    taglineAr: 'أرضية رخام وبطاقة سعر معلقة وإطارات',
    dark: false,
  );

  static const List<ProductCardTemplate> all = [
    mintLight,
    darkLuxe,
    priceBadge,
    minimal,
    royalPoster,
    marblePoster,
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
    this.quantity = '',
    this.tagline = '',
    this.badgeText = 'اختيارك الأفضل',
    this.highlights = const [],
    this.features = const [],
    this.offerText = '',
    this.livingBg = true,
  });

  final String templateId;
  final bool showPrice;
  final bool showCode;
  final bool showCategory;
  final bool showPhone;

  /// تحسين صورة المنتج تلقائياً (رفع التباين والتشبع بلطف) قبل التركيب.
  final bool enhanceImage;

  /// العدد/الكمية المعروضة على البوستر (فارغ = تُخفى الشارة).
  final String quantity;

  /// الشعار اللفظي تحت اسم المتجر (فارغ = التصنيف إن وُجد).
  final String tagline;

  /// نص الوسام العلوي (فارغ = بلا وسام).
  final String badgeText;

  /// حتى 3 مزايا قصيرة على الشارات الدائرية (فارغ = افتراضية محايدة).
  final List<String> highlights;

  /// حتى 4 مزايا في صف الأيقونات السفلي (فارغ = افتراضية محايدة).
  final List<String> features;

  /// نص شريط العرض على زاوية البطاقة (جديد / خصم 20%)؛ فارغ = بلا شريط.
  final String offerText;

  /// خلفية حيّة بلون المتجر للقوالب الأربعة الكلاسيكية.
  final bool livingBg;

  static const _defaultHighlights = ['جودة عالية', 'سعر مميز', 'متوفر الآن'];
  static const _defaultFeatures = [
    'جودة ومتانة عالية',
    'تصميم عصري',
    'خامة مميزة',
    'سهل الاستخدام',
  ];

  List<String> get highlightsOrDefault =>
      highlights.isEmpty ? _defaultHighlights : highlights;
  List<String> get featuresOrDefault =>
      features.isEmpty ? _defaultFeatures : features;

  ProductCardTemplate get template => ProductCardTemplates.byId(templateId);

  ProductCardOptions copyWith({
    String? templateId,
    bool? showPrice,
    bool? showCode,
    bool? showCategory,
    bool? showPhone,
    bool? enhanceImage,
    String? quantity,
    String? tagline,
    String? badgeText,
    List<String>? highlights,
    List<String>? features,
    String? offerText,
    bool? livingBg,
  }) {
    return ProductCardOptions(
      quantity: quantity ?? this.quantity,
      tagline: tagline ?? this.tagline,
      badgeText: badgeText ?? this.badgeText,
      highlights: highlights ?? this.highlights,
      features: features ?? this.features,
      offerText: offerText ?? this.offerText,
      livingBg: livingBg ?? this.livingBg,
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
    'q': quantity,
    'tl': tagline,
    'bt': badgeText,
    'hl': highlights,
    'ft': features,
    'of': offerText,
    'lv': livingBg,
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
      quantity: o['q'] is String ? o['q'] as String : '',
      tagline: o['tl'] is String ? o['tl'] as String : '',
      badgeText: o['bt'] is String ? o['bt'] as String : 'اختيارك الأفضل',
      highlights: _strList(o['hl'], 3),
      features: _strList(o['ft'], 4),
      offerText: o['of'] is String ? (o['of'] as String).trim() : '',
      livingBg: b(o['lv'], true),
    );
  }

  static List<String> _strList(Object? v, int max) {
    if (v is! List) return const [];
    return [
      for (final e in v)
        if (e is String && e.trim().isNotEmpty) e.trim(),
    ].take(max).toList();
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
