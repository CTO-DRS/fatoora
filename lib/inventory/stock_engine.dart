import '../models/catalog_item.dart';
import '../models/invoice.dart';
import 'inventory_models.dart';

/// حالة مخزون صنف واحد (تقديرات للمساعدة لا حقائق مؤكدة).
class StockStatus {
  const StockStatus({
    required this.key,
    required this.name,
    required this.onHand,
    required this.soldInWindow,
    required this.ratePerDay,
    required this.daysCover,
    required this.minStock,
    required this.leadDays,
    required this.packSize,
    required this.lastCost,
    required this.isLow,
    required this.reorderQty,
  });

  final String key;
  final String name;
  final double onHand;
  final double soldInWindow;
  final double ratePerDay;

  /// عدد الأيام التي يكفيها الرصيد بمعدل البيع الحالي (null إن لم توجد مبيعات).
  final double? daysCover;
  final double minStock;
  final int leadDays;
  final double packSize;
  final double? lastCost;
  final bool isLow;
  final double reorderQty;
}

class StockEngine {
  const StockEngine._();

  /// مدة التوريد الافتراضية إن لم تُحدَّد للصنف.
  static const int defaultLeadDays = 7;

  /// أيام أمان تُضاف لمدة التوريد عند اقتراح كمية إعادة الطلب.
  static const int safetyDays = 14;

  /// يحسب أرصدة الأصناف المتتبَّعة فقط (التي لها حركة مخزون واحدة على الأقل).
  /// الرصيد = مجموع الحركات − مبيعات الفواتير (دون المسودات) + مرتجعات الإشعارات الدائنة.
  static List<StockStatus> compute({
    required List<StockMovement> movements,
    required List<InvoiceDoc> docs,
    List<CatalogItemRecord> records = const [],
    DateTime? now,
    int windowDays = 30,
  }) {
    final at = now ?? DateTime.now();
    final from = DateTime(
      at.year,
      at.month,
      at.day,
    ).subtract(Duration(days: windowDays));

    final names = <String, String>{};
    final moveSum = <String, double>{};
    for (final m in movements) {
      if (m.itemKey.isEmpty || !m.qty.isFinite) continue;
      final movementDate = DateTime.tryParse(m.dateIso);
      if (movementDate != null && movementDate.isAfter(at)) continue;
      names[m.itemKey] = m.itemName;
      moveSum[m.itemKey] = (moveSum[m.itemKey] ?? 0) + m.qty;
    }

    final sold = <String, double>{};
    final returned = <String, double>{};
    final soldWin = <String, double>{};
    for (final d in docs) {
      final isSale =
          d.docType == DocType.invoice &&
          !d.isDraft &&
          d.docStatus != DocStatus.cancelled;
      final isReturn =
          d.docType == DocType.creditNote &&
          !d.isDraft &&
          d.docStatus != DocStatus.cancelled;
      if (!isSale && !isReturn) continue;
      if (d.date.isAfter(at)) continue;
      final inWindow = !d.date.isBefore(from) && !d.date.isAfter(at);
      for (final e in d.items) {
        if (e.isEmpty) continue;
        final k = stockKeyFor(name: e.type, code: e.code);
        if (k.isEmpty || !moveSum.containsKey(k)) continue;
        final q = e.quantity ?? e.wholesaleQty ?? 0;
        if (!q.isFinite || q <= 0) continue;
        if (isSale) {
          sold[k] = (sold[k] ?? 0) + q;
          if (inWindow) soldWin[k] = (soldWin[k] ?? 0) + q;
        } else {
          returned[k] = (returned[k] ?? 0) + q;
          if (inWindow) soldWin[k] = (soldWin[k] ?? 0) - q;
        }
      }
    }

    final out = <StockStatus>[];
    moveSum.forEach((key, moved) {
      final onHand = moved - (sold[key] ?? 0) + (returned[key] ?? 0);
      final win = (soldWin[key] ?? 0) < 0 ? 0.0 : (soldWin[key] ?? 0);
      final rate = win / windowDays;
      CatalogItemRecord? rec;
      for (final r in records) {
        if (r.key == key) {
          rec = r;
          break;
        }
      }
      final minStock = rec?.minStock ?? 0;
      final lead = (rec != null && rec.leadDays > 0)
          ? rec.leadDays
          : defaultLeadDays;
      final pack = rec?.packSize ?? 0;
      final cover = rate > 0 ? onHand / rate : null;
      final low =
          onHand <= 0 ||
          (minStock > 0 && onHand <= minStock) ||
          (cover != null && cover <= lead);

      var want = rate * (lead + safetyDays);
      if (minStock > want) want = minStock;
      var need = want - onHand;
      if (need < 0) need = 0;
      double reorder;
      if (need <= 0) {
        reorder = 0;
      } else if (pack > 0) {
        reorder = (need / pack).ceil() * pack;
      } else {
        reorder = need.ceilToDouble();
      }

      out.add(
        StockStatus(
          key: key,
          name: names[key] ?? key,
          onHand: onHand,
          soldInWindow: win,
          ratePerDay: rate,
          daysCover: cover,
          minStock: minStock,
          leadDays: lead,
          packSize: pack,
          lastCost: rec?.lastCost,
          isLow: low,
          reorderQty: reorder,
        ),
      );
    });
    // الأحرج أولاً: المنخفض ثم الأقل تغطية.
    out.sort((a, b) {
      if (a.isLow != b.isLow) return a.isLow ? -1 : 1;
      final ac = a.daysCover ?? double.infinity;
      final bc = b.daysCover ?? double.infinity;
      return ac.compareTo(bc);
    });
    return out;
  }

  /// نص قائمة إعادة التموين للمشاركة (واتساب أو غيره).
  static String reorderListText(
    List<StockStatus> items, {
    String title = 'قائمة إعادة التموين',
  }) {
    final lines = items.where((s) => s.reorderQty > 0).toList();
    if (lines.isEmpty) return '';
    final sb = StringBuffer('$title\n');
    for (var i = 0; i < lines.length; i++) {
      final s = lines[i];
      final q = s.reorderQty == s.reorderQty.roundToDouble()
          ? s.reorderQty.toStringAsFixed(0)
          : s.reorderQty.toStringAsFixed(1);
      sb.writeln('${i + 1}. ${s.name} — $q');
    }
    return sb.toString().trimRight();
  }
}
