import '../models/invoice.dart';

/// ملخص مبيعات اليوم (نقي): عدد الفواتير والإجمالي والمحصّل والمتبقي.
/// يستثني المسودات والملغاة وعروض الأسعار والجرد والإشعارات. لا يجمع
/// عملات مختلفة؛ يعرض عملة الأكثر استخداماً اليوم فقط.
class TodaySummary {
  const TodaySummary({
    required this.count,
    required this.total,
    required this.collected,
    required this.currency,
    required this.mixedCurrencies,
  });
  final int count;
  final double total;
  final double collected;
  final String currency;
  final bool mixedCurrencies;
  double get remaining => (total - collected) < 0 ? 0 : total - collected;

  static TodaySummary of(Iterable<InvoiceDoc> docs, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final today = docs.where((d) {
      if (d.docType != DocType.invoice) return false;
      if (d.isDraft || d.docStatus == DocStatus.cancelled) return false;
      final t = d.date;
      return t.year == n.year && t.month == n.month && t.day == n.day;
    }).toList();
    final freq = <String, int>{};
    for (final d in today) {
      freq[d.currency] = (freq[d.currency] ?? 0) + 1;
    }
    String cur = '';
    int best = 0;
    freq.forEach((k, v) {
      if (v > best) {
        best = v;
        cur = k;
      }
    });
    final same = today.where((d) => d.currency == cur).toList();
    return TodaySummary(
      count: today.length,
      total: same.fold(0.0, (s, d) => s + d.grandTotal),
      collected: same.fold(0.0, (s, d) => s + d.paidAmount),
      currency: cur,
      mixedCurrencies: freq.length > 1,
    );
  }
}
