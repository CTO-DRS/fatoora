/// لوحة الأرباح: تجميع ربح كل صنف عبر مجموعة فواتير (نقي دون Flutter).
///
/// يستخدم [ProfitEngine.docProfit] لكل مستند مع مُحلِّل تكلفة، ثم يجمع
/// الإيراد والتكلفة والربح والهامش لكل صنف (حسب مفتاح الوصف بعد
/// التطبيع)، ويرتّب النتائج تنازلياً بالربح. يكشف الأصناف الأقل ربحية
/// أو الخاسرة لمساعدة التاجر على ضبط التسعير.
library;

import '../models/catalog_item.dart';
import '../models/invoice.dart';
import '../models/invoice_item.dart';
import 'profit_engine.dart';
import 'text_utils.dart';

/// صف ربح صنف واحد في لوحة الأرباح.
class ProductProfitRow {
  const ProductProfitRow({
    required this.name,
    required this.revenue,
    required this.cost,
    required this.profit,
    required this.quantity,
  });

  final String name;
  final double revenue;
  final double cost;
  final double profit;

  /// إجمالي الكمية المباعة لهذا الصنف.
  final double quantity;

  /// هامش الربح 0..1 (أو سالب) — صفر عندما الإيراد صفر.
  double get margin => revenue <= 0 ? 0 : profit / revenue;

  bool get isLoss => profit < 0;
}

/// لوحة الأرباح الكاملة.
class ProfitDashboard {
  const ProfitDashboard({
    required this.rows,
    required this.totalRevenue,
    required this.totalCost,
    required this.totalProfit,
    required this.unknownCostRevenue,
  });

  final List<ProductProfitRow> rows;
  final double totalRevenue;
  final double totalCost;
  final double totalProfit;

  /// إيراد أسطر بلا تكلفة معروفة (تحذير — لا يُحتسب ربحها).
  final double unknownCostRevenue;

  double get totalMargin =>
      (totalRevenue - unknownCostRevenue) <= 0 ? 0 : totalProfit / (totalRevenue - unknownCostRevenue);

  bool get isEmpty => rows.isEmpty && totalRevenue == 0;

  /// أكثر الأصناف ربحاً.
  ProductProfitRow? get topProfit => rows.isEmpty
      ? null
      : rows.reduce((a, b) => a.profit >= b.profit ? a : b);

  /// الأصناف الخاسرة (بيع بأقل من التكلفة).
  List<ProductProfitRow> get losses => rows.where((r) => r.isLoss).toList();
}

/// محرك لوحة الأرباح (نقي قابل للاختبار).
class ProfitDashboardEngine {
  ProfitDashboardEngine._();

  /// يبني لوحة الأرباح من الفواتير، مع مُحلِّل تكلفة اختياري يربط الصنف
  /// بمتوسط/آخر تكلفة من الكتالوج. إن لم يُقدَّم [costResolver] تُستخدم
  /// تكلفة السطر نفسها (item.cost).
  static ProfitDashboard build({
    required List<InvoiceDoc> invoices,
    double Function(InvoiceItem item)? costResolver,
  }) {
    final byName = <String, _ProductAcc>{};
    var totalRev = 0.0;
    var totalCost = 0.0;
    var unknown = 0.0;
    for (final doc in invoices) {
      if (doc.docType != DocType.invoice) continue;
      if (doc.isDraft) continue;
      if (doc.docStatus == DocStatus.cancelled) continue;
      final summary = ProfitEngine.docProfit(doc, costResolver: costResolver);
      totalRev += summary.revenue;
      totalCost += summary.cost;
      unknown += summary.unknownCostRevenue;
      for (final line in summary.lines) {
        final name = line.item.type.trim();
        final key = name.isEmpty ? 'صنف' : normalizeArabic(name);
        final acc = byName.putIfAbsent(key, () => _ProductAcc(name: name));
        final qty = line.item.quantity ?? line.item.wholesaleQty ?? 0.0;
        acc.revenue += line.revenue;
        acc.cost += line.cost;
        acc.profit += line.profit;
        acc.quantity += qty;
      }
    }
    final rows = [
      for (final e in byName.entries)
        ProductProfitRow(
          name: e.value.name.isEmpty ? 'صنف' : e.value.name,
          revenue: e.value.revenue,
          cost: e.value.cost,
          profit: e.value.profit,
          quantity: e.value.quantity,
        ),
    ]..sort((a, b) => b.profit.compareTo(a.profit));

    return ProfitDashboard(
      rows: rows,
      totalRevenue: totalRev,
      totalCost: totalCost,
      totalProfit: rows.fold(0.0, (s, r) => s + r.profit),
      unknownCostRevenue: unknown,
    );
  }

  /// مُحلِّل تكلفة يربط الصنف بالكتالوج: متوسط التكلفة ثم آخر تكلفة.
  static double Function(InvoiceItem item) catalogResolver(
    List<CatalogItemRecord> catalog,
  ) {
    final byKey = <String, CatalogItemRecord>{
      for (final c in catalog) normalizeArabic(c.name.trim()): c,
    };
    return (item) {
      final key = normalizeArabic(item.type.trim());
      final c = byKey[key];
      if (c == null) return item.cost ?? 0;
      if (c.avgCost != null && c.avgCost! > 0) return c.avgCost!;
      if (c.lastCost != null && c.lastCost! > 0) return c.lastCost!;
      return item.cost ?? 0;
    };
  }
}

class _ProductAcc {
  _ProductAcc({required this.name});
  final String name;
  double revenue = 0;
  double cost = 0;
  double profit = 0;
  double quantity = 0;
}
