import '../intelligence/notification_schedule_engine.dart'
    show Reminder, ReminderKind;
import '../intelligence/text_utils.dart';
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

/// سطر في بطاقة الصنف: حركة واحدة مع الرصيد الجاري بعدها.
class StockCardLine {
  const StockCardLine({
    required this.date,
    required this.label,
    required this.delta,
    required this.balance,
    this.ref = '',
  });
  final DateTime date;
  final String label;
  final double delta;
  final double balance;
  final String ref;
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

  // ---------- تحليلات المخزون (الدفعة 6) ----------

  /// أكثر الأصناف مبيعاً في النافذة (آخر `windowDays` يوماً)، مرتباً تنازلياً
  /// حسب الكمية المباعة. الفواتير المسودة والملغاة لا تُحسب؛ الإشعارات
  /// الدائنة تُطرح من الكمية. يُرجع `limit` عنصراً على الأكثر.
  static List<BestSeller> bestSellers({
    required List<InvoiceDoc> docs,
    List<CatalogItemRecord> records = const [],
    DateTime? now,
    int windowDays = 30,
    int limit = 10,
  }) {
    final at = now ?? DateTime.now();
    final from = DateTime(
      at.year,
      at.month,
      at.day,
    ).subtract(Duration(days: windowDays));
    final qty = <String, double>{};
    final revenue = <String, double>{};
    final docsCount = <String, int>{};
    final lastSold = <String, DateTime>{};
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
      if (!inWindow) continue; // المبيعات والمرتجعات داخل النافذة فقط.
      final seen = <String>{};
      for (final e in d.items) {
        if (e.isEmpty) continue;
        final k = stockKeyFor(name: e.type, code: e.code);
        if (k.isEmpty) continue;
        final q = e.quantity ?? e.wholesaleQty ?? 0;
        if (!q.isFinite || q <= 0) continue;
        if (isSale) {
          qty[k] = (qty[k] ?? 0) + q;
          revenue[k] = (revenue[k] ?? 0) + e.lineTotal;
          if (seen.add(k)) {
            docsCount[k] = (docsCount[k] ?? 0) + 1;
          }
        } else {
          qty[k] = (qty[k] ?? 0) - q;
          revenue[k] = (revenue[k] ?? 0) - e.lineTotal;
        }
        final dd = d.date;
        if (lastSold[k] == null || dd.isAfter(lastSold[k]!)) {
          lastSold[k] = dd;
        }
      }
    }
    // نُدمج اسم/كود/موديل الصنف من السجلات والباقي من المستندات.
    final keyToName = <String, String>{};
    final keyToCode = <String, String>{};
    final keyToModel = <String, String>{};
    for (final r in records) {
      if (r.key.isEmpty) continue;
      keyToName[r.key] ??= r.name;
      keyToCode[r.key] ??= r.code;
      if (r.modelNumber.isNotEmpty) keyToModel[r.key] ??= r.modelNumber;
    }
    // نكمل الاسم من المستندات إن لم يُوجَد في السجلات (لاحقاً عبر qty keys).
    // نمرّة ثانية: نأخذ الاسم من أول مستند يحوي الصنف إن لم يُغطَّ بالسجل.
    for (final d in docs) {
      for (final e in d.items) {
        if (e.isEmpty) continue;
        final k = stockKeyFor(name: e.type, code: e.code);
        if (k.isEmpty) continue;
        if (e.type.trim().isNotEmpty) keyToName[k] ??= e.type.trim();
        if (e.code.trim().isNotEmpty) keyToCode[k] ??= e.code.trim();
      }
    }

    final out = <BestSeller>[];
    qty.forEach((k, q) {
      if (q <= 0) return; // لا نُظهر أصنافاً صافي بيعها ≤ 0 (مرتجعات أكثر).
      out.add(
        BestSeller(
          key: k,
          name: keyToName[k] ?? k,
          code: keyToCode[k] ?? '',
          modelNumber: keyToModel[k] ?? '',
          quantity: q,
          revenue: revenue[k] ?? 0,
          docsCount: docsCount[k] ?? 0,
          lastSoldIso: (lastSold[k] ?? DateTime(1970)).toIso8601String(),
        ),
      );
    });
    out.sort((a, b) {
      final byQty = b.quantity.compareTo(a.quantity);
      if (byQty != 0) return byQty;
      return b.revenue.compareTo(a.revenue);
    });
    if (limit > 0 && out.length > limit) out.length = limit;
    return out;
  }

  /// إشعار واحد بالأصناف المنخفضة أو النافدة، أو null إن لم يوجد شيء.
  static Reminder? lowStockReminder(List<StockStatus> low) {
    if (low.isEmpty) return null;
    final out = low.where((s) => s.onHand <= 0).length;
    final names = low.take(3).map((s) => s.name).join('، ');
    final more = low.length > 3 ? ' ...' : '';
    final head = out > 0
        ? '${low.length} أصناف تحتاج إعادة طلب (منها $out نافد)'
        : '${low.length} أصناف رصيدها منخفض';
    return Reminder(
      kind: ReminderKind.lowStock,
      title: 'تنبيه المخزون',
      body: '$head: $names$more',
      id: 105,
    );
  }

  /// تنبيهات النقص: الأصناف ذات الرصيد المنخفض أو النافد أو التي تغطيتها
  /// أقل من مدة التوريد، مرتباً الأحرج أولاً. تُحسب من `compute` نفسها.
  static List<StockStatus> lowStockAlerts({
    required List<StockMovement> movements,
    required List<InvoiceDoc> docs,
    List<CatalogItemRecord> records = const [],
    DateTime? now,
    int windowDays = 30,
  }) {
    final all = compute(
      movements: movements,
      docs: docs,
      records: records,
      now: now,
      windowDays: windowDays,
    );
    return all.where((s) => s.isLow).toList(growable: false);
  }

  /// توقع إعادة الطلب على مستوى رقم الموديل: يجمع الأرصدة والمبيعات
  /// لكل أصناف الموديل الواحد، ثم يقترح كمية طلب إجمالية للموديل.
  /// الأصناف بلا رقم موديل تُستثنى (لها اقتراحها على مستوى الصنف في `compute`).
  static List<ModelReorderSuggestion> reorderByModel({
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

    // رصيد كل صنف (حركة − مبيعات + مرتجعات) والمبيعات في النافذة.
    final moveSum = <String, double>{};
    for (final m in movements) {
      if (m.itemKey.isEmpty || !m.qty.isFinite) continue;
      final md = DateTime.tryParse(m.dateIso);
      if (md != null && md.isAfter(at)) continue;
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

    // ربط الأصناف بأرقام الموديل: فقط أصناف لها موديل ولها حركة مخزون.
    final modelToKeys = <String, List<String>>{};
    final keyToRecord = <String, CatalogItemRecord>{};
    for (final r in records) {
      if (r.key.isEmpty || r.modelNumber.trim().isEmpty) continue;
      if (!moveSum.containsKey(r.key)) continue;
      keyToRecord[r.key] = r;
      final mn = normalizeArabic(r.modelNumber.trim());
      (modelToKeys[mn] ??= <String>[]).add(r.key);
    }
    if (modelToKeys.isEmpty) return const [];

    final out = <ModelReorderSuggestion>[];
    modelToKeys.forEach((mn, keys) {
      double onHand = 0;
      double win = 0;
      double minStock = 0;
      int lead = 0;
      double pack = 0;
      String displayName = '';
      String rawModel = '';
      for (final k in keys) {
        final h = moveSum[k]! - (sold[k] ?? 0) + (returned[k] ?? 0);
        onHand += h;
        final w = (soldWin[k] ?? 0) < 0 ? 0.0 : (soldWin[k] ?? 0);
        win += w;
        final r = keyToRecord[k]!;
        minStock += r.minStock;
        if (r.leadDays > lead) lead = r.leadDays;
        if (r.packSize > 0 && (pack == 0 || r.packSize < pack))
          pack = r.packSize;
        if (displayName.isEmpty) displayName = r.name.trim();
        if (rawModel.isEmpty) rawModel = r.modelNumber.trim();
      }
      if (lead <= 0) lead = defaultLeadDays;
      final rate = win / windowDays;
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
        ModelReorderSuggestion(
          modelNumber: rawModel,
          displayName: displayName.isEmpty ? mn : displayName,
          onHand: onHand,
          soldInWindow: win,
          ratePerDay: rate,
          daysCover: cover,
          minStock: minStock,
          leadDays: lead,
          packSize: pack,
          reorderQty: reorder,
          isLow: low,
          skuCount: keys.length,
          itemKeys: List<String>.unmodifiable(keys),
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

  /// نص قائمة إعادة الطلب على مستوى الموديل للمشاركة.
  static String modelReorderListText(
    List<ModelReorderSuggestion> items, {
    String title = 'قائمة إعادة الطلب حسب الموديل',
  }) {
    final lines = items.where((s) => s.reorderQty > 0).toList();
    if (lines.isEmpty) return '';
    final sb = StringBuffer('$title\n');
    for (var i = 0; i < lines.length; i++) {
      final s = lines[i];
      final q = s.reorderQty == s.reorderQty.roundToDouble()
          ? s.reorderQty.toStringAsFixed(0)
          : s.reorderQty.toStringAsFixed(1);
      final skus = s.skuCount > 1 ? ' (${s.skuCount} أصناف)' : '';
      sb.writeln(
        '${i + 1}. ${s.displayName} — موديل ${s.modelNumber} — $q$skus',
      );
    }
    return sb.toString().trimRight();
  }

  /// نص قائمة أكثر المنتجات مبيعاً للمشاركة.
  static String bestSellersListText(
    List<BestSeller> items, {
    String title = 'الأكثر مبيعاً',
  }) {
    if (items.isEmpty) return '';
    final sb = StringBuffer('$title\n');
    for (var i = 0; i < items.length; i++) {
      final s = items[i];
      final q = s.quantity == s.quantity.roundToDouble()
          ? s.quantity.toStringAsFixed(0)
          : s.quantity.toStringAsFixed(1);
      sb.writeln('${i + 1}. ${s.name} — $q');
    }
    return sb.toString().trimRight();
  }

  static String _kindLabel(String k) => switch (k) {
    'purchase' => 'شراء',
    'adjust' => 'تسوية جرد',
    'purchase_return' => 'مرتجع مشتريات',
    'opening' => 'رصيد افتتاحي',
    _ => k,
  };

  /// بطاقة صنف: كل الحركات (مشتريات/تسويات) ومبيعات الفواتير ومرتجعات الإشعارات
  /// الدائنة بترتيب زمني مع رصيد جارٍ. تطابق قواعد [compute] (بلا مسودات/ملغاة/مستقبل).
  static List<StockCardLine> card({
    required String itemKey,
    required List<StockMovement> movements,
    required List<InvoiceDoc> docs,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final raw = <(DateTime, int, String, double, String)>[];
    var seq = 0;
    for (final m in movements) {
      if (m.itemKey != itemKey || !m.qty.isFinite) continue;
      final d = DateTime.tryParse(m.dateIso) ?? at;
      if (d.isAfter(at)) continue;
      raw.add((d, seq++, _kindLabel(m.kind), m.qty, m.note));
    }
    for (final d in docs) {
      final sale =
          d.docType == DocType.invoice &&
          !d.isDraft &&
          d.docStatus != DocStatus.cancelled;
      final ret =
          d.docType == DocType.creditNote &&
          !d.isDraft &&
          d.docStatus != DocStatus.cancelled;
      if ((!sale && !ret) || d.date.isAfter(at)) continue;
      var q = 0.0;
      for (final e in d.items) {
        if (e.isEmpty) continue;
        if (stockKeyFor(name: e.type, code: e.code) != itemKey) continue;
        final v = e.quantity ?? e.wholesaleQty ?? 0;
        if (v.isFinite && v > 0) q += v;
      }
      if (q <= 0) continue;
      raw.add((
        d.date,
        seq++,
        sale ? 'بيع' : 'مرتجع مبيعات',
        sale ? -q : q,
        d.docNumber,
      ));
    }
    raw.sort((a, b) {
      final c = a.$1.compareTo(b.$1);
      return c != 0 ? c : a.$2.compareTo(b.$2);
    });
    var bal = 0.0;
    return [
      for (final r in raw)
        StockCardLine(
          date: r.$1,
          label: r.$3,
          delta: r.$4,
          balance: bal += r.$4,
          ref: r.$5,
        ),
    ];
  }
}
