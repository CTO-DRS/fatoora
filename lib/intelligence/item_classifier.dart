/// مصنف الأصناف ABC بمبدأ باريتو: يقسم أصناف المستخدم إلى ثلاث فئات
/// حسب حصتها التراكمية من الإيراد، ويقيس سرعة دوران كل صنف، ويكشف
/// الأصناف الراكدة التي لم تُبع منذ مدة — Dart خالص بلا أي اعتماد.
///
/// الخوارزمية:
/// 1) تجميع الأسطر حسب مفتاح الصنف المطبع (نفس مفتاح محرك التحليلات).
/// 2) ترتيب تنازلي حسب الإيراد وحساب الحصة التراكمية.
/// 3) الفئة A حتى 80% من الإيراد، وB حتى 95%، وC ما تبقى،
///    مع حارس يمنع التصنيف عندما يكون عدد الأصناف أقل من ثلاثة.
/// 4) سرعة الدوران من متوسط الأسطر في الشهر المفعل:
///    سريع >= 2.0، متوسط >= 0.8، وإلا بطيء؛ وراكد إذا مضى على آخر
///    بيع أكثر من [deadDays] يوماً.
library;

import '../models/invoice.dart';
import 'analytics_engine.dart';
import 'models.dart';

/// مصنف الأصناف (دوال ثابتة بلا حالة).
class ItemClassifier {
  ItemClassifier._();

  /// عتبة الحصة التراكمية للفئة A.
  static const double abcACut = 0.80;

  /// عتبة الحصة التراكمية للفئة B.
  static const double abcBCut = 0.95;

  /// أقل عدد أصناف لتطبيق التصنيف (تحته كل الأصناف فئة A).
  static const int minItemsForAbc = 3;

  /// عدد الأيام بعد آخر بيع لتصنيف الصنف راكداً.
  static const int deadDays = 45;

  /// عتبة سرعة الدوران السريع (سطر/شهر مفعل).
  static const double fastThreshold = 2.0;

  /// عتبة الدوران المتوسط (سطر/شهر مفعل).
  static const double mediumThreshold = 0.8;

  /// تصنيف كل أصناف [invoices] (فواتير فقط؛ الأنواع الأخرى تُتجاهل).
  /// [now] يمرر للاختبارات لثبات كشف الراكد.
  static ItemClassReport classify(List<InvoiceDoc> invoices, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final invoicesOnly = invoices
        .where((d) => d.docType == DocType.invoice)
        .toList();
    if (invoicesOnly.isEmpty) {
      return const ItemClassReport(
        items: [],
        countA: 0,
        countB: 0,
        countC: 0,
        shareA: 0,
        shareB: 0,
        shareC: 0,
        deadLabels: [],
      );
    }

    // 1) التجميع لكل صنف.
    final revenue = <String, double>{};
    final qty = <String, double>{};
    final lines = <String, int>{};
    final docs = <String, Set<int>>{};
    final months = <String, Set<String>>{};
    final lastSold = <String, DateTime>{};
    final display = <String, String>{};
    final codeOf = <String, String>{};

    for (final d in invoicesOnly) {
      for (final item in d.items) {
        final key = AnalyticsEngine.itemKey(item);
        if (key.isEmpty) continue;
        final line = item.lineTotal;
        revenue[key] = (revenue[key] ?? 0) + line;
        qty[key] = (qty[key] ?? 0) + (item.quantity ?? 0);
        lines[key] = (lines[key] ?? 0) + 1;
        (docs[key] ??= <int>{}).add(d.id ?? d.docNumber.hashCode);
        final date = d.date;
        (months[key] ??= <String>{}).add(
          '${date.year}-${date.month.toString().padLeft(2, '0')}',
        );
        final prev = lastSold[key];
        if (prev == null || date.isAfter(prev)) lastSold[key] = date;
        display[key] ??= item.type.trim().isNotEmpty
            ? item.type.trim()
            : (item.code.trim().isNotEmpty ? item.code.trim() : key);
        codeOf[key] ??= item.code.trim();
      }
    }

    var grand = 0.0;
    for (final v in revenue.values) {
      grand += v;
    }

    // 2) ترتيب تنازلي حسب الإيراد.
    final entries = revenue.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    // 3) بناء السجلات مع الحصص التراكمية والفئات.
    final out = <ItemClassEntry>[];
    var cumulative = 0.0;
    final applyAbc = entries.length >= minItemsForAbc && grand > 0;
    var sumA = 0.0, sumB = 0.0, sumC = 0.0;
    var countA = 0, countB = 0, countC = 0;

    for (final e in entries) {
      final key = e.key;
      final rev = e.value;
      cumulative += rev;
      final share = grand > 0 ? rev / grand : 0.0;
      final cumShare = grand > 0 ? cumulative / grand : 0.0;

      ItemAbcClass abc;
      if (!applyAbc) {
        abc = ItemAbcClass.a;
      } else if (cumShare <= abcACut || cumulative - rev <= abcACut * grand) {
        abc = ItemAbcClass.a;
      } else if (cumShare <= abcBCut || cumulative - rev <= abcBCut * grand) {
        abc = ItemAbcClass.b;
      } else {
        abc = ItemAbcClass.c;
      }
      switch (abc) {
        case ItemAbcClass.a:
          sumA += rev;
          countA++;
          break;
        case ItemAbcClass.b:
          sumB += rev;
          countB++;
          break;
        case ItemAbcClass.c:
          sumC += rev;
          countC++;
          break;
      }

      final activeMonths = months[key]?.length ?? 1;
      final lineCount = lines[key] ?? 0;
      final perMonth = lineCount / activeMonths;
      final last = lastSold[key];
      final daysSince = last == null ? 0 : at.difference(last).inDays;
      final speed = daysSince > deadDays
          ? TurnoverSpeed.dead
          : (perMonth >= fastThreshold
                ? TurnoverSpeed.fast
                : (perMonth >= mediumThreshold
                      ? TurnoverSpeed.medium
                      : TurnoverSpeed.slow));

      out.add(
        ItemClassEntry(
          key: key,
          label: display[key] ?? key,
          code: codeOf[key] ?? '',
          abc: abc,
          revenue: rev,
          revenueShare: share,
          cumulativeShare: cumShare,
          quantity: qty[key] ?? 0,
          lineCount: lineCount,
          activeMonths: activeMonths,
          linesPerActiveMonth: perMonth,
          speed: speed,
          lastSold: last,
        ),
      );
    }

    // 4) الملخص.
    final deadLabels = <String>[
      for (final e in out)
        if (e.speed == TurnoverSpeed.dead)
          e.label.length <= 24 ? e.label : '${e.label.substring(0, 24)}…',
    ];
    final g = grand > 0 ? grand : 1.0;
    return ItemClassReport(
      items: out,
      countA: countA,
      countB: countB,
      countC: countC,
      shareA: sumA / g,
      shareB: sumB / g,
      shareC: sumC / g,
      deadLabels: deadLabels.length > 3 ? deadLabels.sublist(0, 3) : deadLabels,
    );
  }
}
