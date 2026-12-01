import '../models/invoice.dart';
import 'formatters.dart';

/// ملخص أسبوعي (آخر 7 أيام مقابل 7 أيام قبلها) لعملة واحدة (الأكثر
/// استخداماً). يستثني المسودات والملغاة وغير الفواتير.
class WeeklySummary {
  const WeeklySummary({
    required this.count,
    required this.total,
    required this.collected,
    required this.previousTotal,
    required this.currency,
    required this.topItems,
  });
  final int count;
  final double total;
  final double collected;
  final double previousTotal;
  final String currency;
  final List<MapEntry<String, double>> topItems;

  /// نسبة التغير مقابل الأسبوع السابق (null إن لم يكن سابق).
  double? get changePct =>
      previousTotal > 0 ? (total - previousTotal) / previousTotal * 100 : null;

  static WeeklySummary of(Iterable<InvoiceDoc> docs, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final end = DateTime(n.year, n.month, n.day).add(const Duration(days: 1));
    final start = end.subtract(const Duration(days: 7));
    final prevStart = start.subtract(const Duration(days: 7));
    bool ok(InvoiceDoc d) =>
        d.docType == DocType.invoice &&
        !d.isDraft &&
        d.docStatus != DocStatus.cancelled;
    final valid = docs.where(ok).toList();
    final cur = valid
        .where((d) => !d.date.isBefore(start) && d.date.isBefore(end))
        .toList();
    final freq = <String, int>{};
    for (final d in cur) {
      freq[d.currency] = (freq[d.currency] ?? 0) + 1;
    }
    var currency = '';
    var best = 0;
    freq.forEach((k, v) {
      if (v > best) {
        best = v;
        currency = k;
      }
    });
    final week = cur.where((d) => d.currency == currency).toList();
    final prev = valid
        .where(
          (d) =>
              d.currency == currency &&
              !d.date.isBefore(prevStart) &&
              d.date.isBefore(start),
        )
        .toList();
    final byItem = <String, double>{};
    for (final d in week) {
      for (final i in d.items) {
        final name = i.type.trim();
        if (name.isEmpty) continue;
        byItem[name] = (byItem[name] ?? 0) + i.lineTotal;
      }
    }
    final top = byItem.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return WeeklySummary(
      count: week.length,
      total: week.fold(0.0, (s, d) => s + d.grandTotal),
      collected: week.fold(0.0, (s, d) => s + d.paidAmount),
      previousTotal: prev.fold(0.0, (s, d) => s + d.grandTotal),
      currency: currency,
      topItems: top.take(3).toList(),
    );
  }

  /// نص عربي جاهز للمشاركة.
  String toText({String orgName = ''}) {
    final b = StringBuffer('ملخص آخر 7 أيام');
    if (orgName.trim().isNotEmpty) b.write(' — ${orgName.trim()}');
    b.writeln();
    if (count == 0) {
      b.write('لا فواتير في هذه الفترة.');
      return b.toString();
    }
    b.writeln('الفواتير: ${fmtInt(count)}');
    b.writeln('المبيعات: ${fmtMoney(total)} $currency'.trimRight());
    b.writeln('المحصّل: ${fmtMoney(collected)} $currency'.trimRight());
    final c = changePct;
    if (c != null) {
      final dir = c >= 0 ? 'ارتفاع' : 'انخفاض';
      b.writeln('مقارنة بالأسبوع السابق: $dir ${c.abs().toStringAsFixed(0)}%');
    }
    if (topItems.isNotEmpty) {
      b.writeln('الأكثر مبيعاً:');
      for (final e in topItems) {
        b.writeln('• ${e.key}: ${fmtMoney(e.value)}');
      }
    }
    return b.toString().trimRight();
  }
}
