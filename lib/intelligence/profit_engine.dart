/// محرك الربحية: تكلفة متوسطة، ربح السطر، والهوامش (نقي قابل للاختبار).
///
/// التمييز الجوهري: إجمالي المبيعات ليس ربحاً محاسبياً، والمبالغ
/// المحصلة ليست أرباحاً — الربح يُحسب من سعر البيع مقابل التكلفة
/// الفعلية للصنف (متوسط التكلفة المرجّح إن عُرف، وإلا آخر تكلفة).
library;

import '../models/invoice.dart';
import '../models/invoice_item.dart';

/// ربح سطر واحد.
class LineProfit {
  const LineProfit({
    required this.item,
    required this.revenue,
    required this.cost,
    required this.profit,
  });

  final InvoiceItem item;

  /// إيراد السطر (الإجمالي الفعلي).
  final double revenue;

  /// تكلفة السطر الكاملة (كمية × تكلفة الوحدة).
  final double cost;

  /// ربح السطر (إيراد − تكلفة) — قد يكون سالباً عند البيع بأقل من التكلفة.
  final double profit;

  /// هامش الربح 0..1 (أو سالب) — صفر عندما الإيراد صفر.
  double get margin => revenue <= 0 ? 0 : profit / revenue;
}

/// ملخص ربحية فترة أو عميل أو صنف.
class ProfitSummary {
  const ProfitSummary({
    required this.revenue,
    required this.cost,
    required this.unknownCostRevenue,
    required this.lines,
  });

  /// الإيراد الكلي المعروف التكلفة + غير المعروف.
  final double revenue;

  /// التكلفة الكلية المعروفة.
  final double cost;

  /// الإيراد الذي بلا تكلفة معروفة (يظهر كتحذير — لا يُفترض ربحاً منه).
  final double unknownCostRevenue;

  final List<LineProfit> lines;

  /// الربح المحاسبي (من الأسطر ذات التكلفة المعروفة فقط).
  double get profit => lines.fold(0.0, (s, l) => s + l.profit);

  /// الهامش الكلي على الإيراد المعروف التكلفة.
  double get margin {
    final known = revenue - unknownCostRevenue;
    return known <= 0 ? 0 : profit / known;
  }
}

/// محرك الربحية.
class ProfitEngine {
  ProfitEngine._();

  /// تكلفة وحدة الصنف: متوسط التكلفة أولاً ثم آخر تكلفة ثم قيمة السطر.
  static double unitCostFor(
    InvoiceItem item, {
    double? avgCost,
    double? lastCost,
  }) {
    if (item.cost != null && item.cost! > 0) return item.cost!;
    if (avgCost != null && avgCost > 0) return avgCost;
    if (lastCost != null && lastCost > 0) return lastCost;
    return 0;
  }

  /// ربح أسطر مستند واحد.
  static ProfitSummary docProfit(
    InvoiceDoc doc, {
    double Function(InvoiceItem item)? costResolver,
  }) {
    var revenue = 0.0;
    var cost = 0.0;
    var unknown = 0.0;
    final lines = <LineProfit>[];
    for (final item in doc.items) {
      if (item.isEmpty) continue;
      final rev = item.effectiveTotal;
      // الافتراضي: تكلفة السطر نفسها (تدعم متوسط/آخر تكلفة خارجياً
      // عبر costResolver عند توفر الكتالوج).
      final c = costResolver == null ? (item.cost ?? 0) : costResolver(item);
      revenue += rev;
      if (c > 0) {
        final lineCost = c * (item.quantity ?? item.wholesaleQty ?? 0.0);
        cost += lineCost;
        lines.add(
          LineProfit(
            item: item,
            revenue: rev,
            cost: lineCost,
            profit: rev - lineCost,
          ),
        );
      } else {
        unknown += rev;
      }
    }
    return ProfitSummary(
      revenue: revenue,
      cost: cost,
      unknownCostRevenue: unknown,
      lines: lines,
    );
  }

  /// متوسط التكلفة المرجّح الجديد بعد دفعة شراء (نقية للاختبار).
  ///
  /// [oldAvg] متوسط قديم، [oldQty] الكمية المتراكمة سابقاً،
  /// [newQty] كمية الدفعة الجديدة، [newCost] تكلفة الوحدة الجديدة.
  static double movingAvgCost({
    required double oldAvg,
    required double oldQty,
    required double newQty,
    required double newCost,
  }) {
    final totalQty = oldQty + newQty;
    if (totalQty <= 0) return newCost > 0 ? newCost : oldAvg;
    if (oldQty <= 0) return newCost;
    if (newQty <= 0) return oldAvg;
    if (oldAvg <= 0) return newCost;
    if (newCost <= 0) return oldAvg;
    return (oldAvg * oldQty + newCost * newQty) / totalQty;
  }

  /// تحذير بيع بأقل من التكلفة (نقي للاختبار).
  static bool sellingBelowCost({
    required double sellPrice,
    required double unitCost,
    double tolerance = 0.0,
  }) {
    if (unitCost <= 0 || sellPrice <= 0) return false;
    return sellPrice < unitCost - tolerance;
  }
}

/// محرك إعادة الطلب: نقطة الطلب وكمية الشراء المقترحة (نقي قابل للاختبار).
class ReorderPlan {
  const ReorderPlan({
    required this.itemKey,
    required this.itemName,
    required this.avgDailySales,
    required this.leadDays,
    required this.availableQty,
    required this.minStock,
    required this.safetyStock,
    required this.reorderPoint,
    required this.suggestedQty,
    required this.packsNeeded,
    required this.packContent,
  });

  final String itemKey;
  final String itemName;

  /// متوسط معدل البيع اليومي (وحدة أساس).
  final double avgDailySales;

  /// مدة التوريد بالأيام.
  final int leadDays;

  /// الكمية المتوفرة حالياً (وحدة أساس).
  final double availableQty;

  final double minStock;

  /// مخزون الأمان = متوسط البيع × مدة التوريد × عامل احتياط.
  final double safetyStock;

  /// نقطة إعادة الطلب = (متوسط البيع × مدة التوريد) + مخزون الأمان.
  final double reorderPoint;

  /// الكمية المقترحة شراؤها (وحدة أساس) — صفر إن لا حاجة.
  final double suggestedQty;

  /// عدد العبوات بعد التقريب (كراتين) — صفر إن لا حاجة.
  final int packsNeeded;

  /// محتوى العبوة الواحدة (0 = بلا عبوات معلنة).
  final double packContent;

  bool get needsReorder => suggestedQty > 0;
}

class ReorderEngine {
  ReorderEngine._();

  /// احتساب خطة إعادة الطلب لصنف واحد.
  ///
  /// [soldLast30] الكمية المباعة في آخر 30 يوماً (وحدة أساس).
  /// [reservedQty] الكمية المحجوزة (فواتير غير مسلمة — افتراضي 0).
  static ReorderPlan plan({
    required String itemKey,
    required String itemName,
    required double soldLast30,
    required int leadDays,
    required double availableQty,
    double minStock = 0,
    double packContent = 0,
    double reservedQty = 0,
    double safetyFactor = 0.2,
  }) {
    final daily = soldLast30 <= 0 ? 0.0 : soldLast30 / 30.0;
    final effectiveLead = leadDays < 0 ? 0 : leadDays;
    final safety = daily * effectiveLead * safetyFactor;
    final rop = daily * effectiveLead + safety;
    final floor = rop > minStock ? rop : minStock;
    final netAvailable = (availableQty - reservedQty).clamp(
      0.0,
      double.infinity,
    );
    final gap = floor - netAvailable;
    if (gap <= 0 || daily <= 0) {
      return ReorderPlan(
        itemKey: itemKey,
        itemName: itemName,
        avgDailySales: daily,
        leadDays: effectiveLead,
        availableQty: netAvailable,
        minStock: minStock,
        safetyStock: safety,
        reorderPoint: rop,
        suggestedQty: 0,
        packsNeeded: 0,
        packContent: packContent,
      );
    }
    // اقتراح تغطية دورة توريد كاملة + احتياط: gap + (بيع الدورة).
    final suggested = gap + daily * effectiveLead * 0.5;
    final packs = packContent > 0
        ? (suggested / packContent).ceil()
        : suggested.ceil();
    return ReorderPlan(
      itemKey: itemKey,
      itemName: itemName,
      avgDailySales: daily,
      leadDays: effectiveLead,
      availableQty: netAvailable,
      minStock: minStock,
      safetyStock: safety,
      reorderPoint: rop,
      suggestedQty: suggested,
      packsNeeded: packs,
      packContent: packContent,
    );
  }

  /// تصنيف حركة الصنف: سريع/عادي/بطيء/راكد من الكمية المباعة.
  static String velocityClass({required double soldLast30, double? avgStock}) {
    if (soldLast30 <= 0) return 'راكد';
    if (avgStock == null || avgStock <= 0) {
      return soldLast30 >= 100 ? 'سريع الحركة' : 'عادي';
    }
    final turns = soldLast30 / avgStock;
    if (turns >= 1.5) return 'سريع الحركة';
    if (turns >= 0.3) return 'عادي';
    if (turns >= 0.05) return 'بطيء الحركة';
    return 'راكد';
  }
}
