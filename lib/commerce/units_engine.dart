/// محرك الوحدات التجارية الذكية (نقي دون Flutter وقابل للاختبار).
///
/// يدعم الوحدات الشائعة في السوق العربي: حبة، قطعة، كرتون، باكت،
/// كيس، درزن، صندوق، متر، كيلو، لتر — ووحدات مخصصة يكتبها المستخدم.
///
/// سلسلة التحويل: كل وحدة كبيرة تعرف «كم تحتوي من وحدتها الأساسية»،
/// والتحويل يمر عبر وحدة الأساس (مثال: 1 كرتون = 12 باكت، 1 باكت =
/// 6 حبات، إذن 1 كرتون = 72 حبة).
library;

import '../intelligence/text_utils.dart';

/// وحدة تجارية معروفة مع عامل التحويل إلى وحدة الأساس.
class CommercialUnit {
  const CommercialUnit({
    required this.name,
    required this.baseFactor,
    this.kind = UnitKind.countable,
  });

  /// الاسم المعروض.
  final String name;

  /// كم وحدة أساس (حبة/قطعة) تعادلها الوحدة — 1 للوحدات الأساسية.
  /// الوحدات الكبيرة (كرتون/باكت/صندوق) تعامل كعبوات محتواها يُدخل
  /// لكل صنف، فالعامل هنا = 0 دلالةً على «يحتاج محتوى معلناً».
  final double baseFactor;

  final UnitKind kind;

  bool get isBase => baseFactor == 1;

  bool get needsPackContent => baseFactor <= 0;
}

enum UnitKind { countable, measurable, custom }

/// كتالوج الوحدات الافتراضي (مرتب للاختيار في الواجهة).
const List<CommercialUnit> kDefaultUnits = <CommercialUnit>[
  CommercialUnit(name: 'حبة', baseFactor: 1),
  CommercialUnit(name: 'قطعة', baseFactor: 1),
  CommercialUnit(name: 'كرتون', baseFactor: 0),
  CommercialUnit(name: 'باكت', baseFactor: 0),
  CommercialUnit(name: 'كيس', baseFactor: 0),
  CommercialUnit(name: 'درزن', baseFactor: 12),
  CommercialUnit(name: 'صندوق', baseFactor: 0),
  CommercialUnit(name: 'متر', baseFactor: 1, kind: UnitKind.measurable),
  CommercialUnit(name: 'كيلو', baseFactor: 1, kind: UnitKind.measurable),
  CommercialUnit(name: 'لتر', baseFactor: 1, kind: UnitKind.measurable),
];

/// سلسلة تحويل صريحة يبنيها المستخدم لكل صنف:
/// «كرتون = 12 باكت» و«باكت = 6 حبات».
class UnitChain {
  const UnitChain({
    required this.unit,
    required this.perUnit,
    this.next,
  });

  /// اسم الوحدة (كرتون).
  final String unit;

  /// كم من الوحدة التالية تحتويها (12).
  final double perUnit;

  /// الوحدة التالية في السلسلة (باكت) — null تعني وحدة الأساس.
  final UnitChain? next;

  /// العامل الكلي إلى وحدة الأساس: يضرب كل حلقات السلسلة.
  double get totalFactor {
    if (next == null) return perUnit;
    return perUnit * next!.totalFactor;
  }
}

/// نتيجة الحسابات التجارية لسطر بيع/شراء.
class CommercialResult {
  const CommercialResult({
    required this.baseQuantity,
    required this.commercialQuantity,
    required this.totalUnits,
    required this.unitPrice,
    required this.packPrice,
    required this.unitCost,
  });

  /// الكمية الأساسية (حبات) بعد التحويل.
  final double baseQuantity;

  /// الكمية التجارية المُدخلة (كراتين مثلاً).
  final double commercialQuantity;

  /// إجمالي الوحدات النهائية (حبات).
  final double totalUnits;

  /// سعر وحدة الأساس الفعلي (سعر الكرتون ÷ محتوى الكرتون).
  final double unitPrice;

  /// سعر العبوة الكبيرة (كرتون) الكامل.
  final double packPrice;

  /// تكلفة العبوة الكاملة (من تكلفة وحدة الأساس المعروفة).
  final double unitCost;
}

/// أدوات الوحدات.
class UnitsEngine {
  UnitsEngine._();

  /// التطبيع الخفيف لاسم الوحدة (مطابقة الذكاء العربي الموجود).
  static String norm(String unit) => normalizeArabic(unit.trim());

  /// البحث عن وحدة معروفة بالاسم (مع تحمّل مرادفات شائعة).
  static CommercialUnit? findKnown(String unit) {
    final n = norm(unit);
    if (n.isEmpty) return null;
    for (final u in kDefaultUnits) {
      if (norm(u.name) == n) return u;
    }
    const synonyms = <String, String>{
      'كراتين': 'كرتون',
      'علبة': 'باكت',
      'علب': 'باكت',
      'دزينة': 'درزن',
      'طن': 'كيلو',
      'غرام': 'كيلو',
      'جرام': 'كيلو',
    };
    final syn = synonyms[unit.trim()];
    if (syn != null) {
      for (final u in kDefaultUnits) {
        if (norm(u.name) == norm(syn)) return u;
      }
    }
    return null;
  }

  /// هل الوحدة عبوة تحتاج تعريف محتواها (كرتون/باكت/صندوق/مخصص)؟
  static bool isPackUnit(String unit) {
    final known = findKnown(unit);
    if (known == null) {
      final n = norm(unit);
      return n.isNotEmpty &&
          n != norm('حبة') &&
          n != norm('قطعة') &&
          n != norm('متر') &&
          n != norm('كيلو') &&
          n != norm('لتر');
    }
    return known.needsPackContent;
  }

  /// حساب السلسلة الكاملة لسطر بيع.
  ///
  /// [commercialQty]: الكمية المدخلة بوحدة البيع (مثلاً 10 كراتين).
  /// [unit]: وحدة البيع.
  /// [packContent]: محتوى العبوة بوحدة الأساس (عدد الحبات في الكرتون).
  /// [pricePerUnit]: سعر وحدة البيع المُدخلة (سعر الكرتون).
  /// [knownCost]: تكلفة وحدة الأساس إن عُرفت.
  static CommercialResult compute({
    required double commercialQty,
    required String unit,
    required double packContent,
    required double pricePerUnit,
    double knownCost = 0,
  }) {
    final q = commercialQty <= 0 ? 0.0 : commercialQty;
    final isPack = isPackUnit(unit);
    if (!isPack || packContent <= 0) {
      return CommercialResult(
        baseQuantity: q,
        commercialQuantity: q,
        totalUnits: q,
        unitPrice: pricePerUnit,
        packPrice: pricePerUnit,
        unitCost: knownCost,
      );
    }
    final baseQty = q * packContent;
    final effectiveUnitPrice =
        packContent > 0 ? pricePerUnit / packContent : pricePerUnit;
    return CommercialResult(
      baseQuantity: baseQty,
      commercialQuantity: q,
      totalUnits: baseQty,
      unitPrice: effectiveUnitPrice,
      packPrice: pricePerUnit,
      unitCost: knownCost > 0 ? knownCost * packContent : 0,
    );
  }

  /// اقتراح الوحدة المناسبة من نص حر (يُستخدم في المحلل العربي والمسح).
  static String suggestUnit(String text) {
    final t = text.trim();
    for (final u in kDefaultUnits) {
      if (t.contains(u.name)) return u.name;
    }
    const synonyms = <String, String>{
      'كراتين': 'كرتون',
      'علبة': 'باكت',
      'علب': 'باكت',
      'دزينة': 'درزن',
    };
    for (final e in synonyms.entries) {
      if (t.contains(e.key)) return e.value;
    }
    return '';
  }

  /// تقريب كمية الشراء إلى حجم العبوة (70 حبة مع كرتون 12 حبة → 6 كراتين).
  static int roundToPack(double baseQty, double packContent) {
    if (baseQty <= 0) return 0;
    if (packContent <= 0) return baseQty.ceil();
    return (baseQty / packContent).ceil();
  }
}

/// شريحة سعر حسب الكمية (نقية قابلة للاختبار).
class TierPrice {
  const TierPrice({
    required this.minQty,
    required this.maxQty,
    required this.price,
  });

  /// الحد الأدنى للشريحة (شامل).
  final double minQty;

  /// الحد الأعنى للشريحة (شامل، أو double.infinity للشريحة النهائية).
  final double maxQty;

  /// سعر الوحدة داخل الشريحة.
  final double price;

  bool contains(double qty) => qty >= minQty && qty <= maxQty;
}

/// محرك التسعير الشرائحي حسب الكميات.
class PricingEngine {
  PricingEngine._();

  /// الشرائح الافتراضية الشائعة: 1–10، 11–50، +50.
  static List<TierPrice> defaultTiers({
    required double retail,
    required double wholesale,
    required double bulk,
  }) => [
    TierPrice(minQty: 1, maxQty: 10, price: retail),
    TierPrice(minQty: 11, maxQty: 50, price: wholesale),
    TierPrice(minQty: 51, maxQty: double.infinity, price: bulk),
  ];

  /// سعر الوحدة النهائي حسب الكمية (يتحمل شرائح غير مرتبة أو متداخلة).
  static double priceFor(List<TierPrice> tiers, double qty) {
    if (tiers.isEmpty || qty <= 0) return 0;
    final sorted = List<TierPrice>.of(tiers)
      ..sort((a, b) => b.minQty.compareTo(a.minQty));
    for (final t in sorted) {
      if (t.contains(qty)) return t.price;
    }
    final below = sorted.where((t) => t.minQty <= qty).toList();
    if (below.isNotEmpty) return below.first.price;
    return sorted.last.price;
  }

  /// سعر الجملة النهائي للوحدة: الأفضل بين سعر الجملة المباشر
  /// والسعر المشتق من سعر العبوة، ويسقط إلى التجزئة عند غيابهما.
  static double finalWholesaleUnitPrice({
    required double qty,
    required double retail,
    required double wholesale,
    double packContent = 0,
    double packPrice = 0,
  }) {
    if (qty <= 0) return 0;
    double best = retail;
    if (wholesale > 0) best = wholesale;
    if (packContent > 0 && packPrice > 0) {
      final perUnit = packPrice / packContent;
      if (perUnit > 0 && (best <= 0 || perUnit < best)) best = perUnit;
    }
    return best;
  }
}
