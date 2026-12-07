/// أسئلة قراءة فقط يجيب عنها المساعد محلياً من بيانات التاجر: الديون، المخزون،
/// الأرباح والمبيعات. لا كتابة ولا تأكيد مطلوب؛ تعيد null لأي نص آخر.
library;

import '../debts/debt_engine.dart';
import '../intelligence/profit_dashboard_engine.dart';
import '../intelligence/text_utils.dart';
import '../inventory/stock_engine.dart';
import '../models/invoice.dart';

enum QueryKind {
  partyBalance,
  debtsToMe,
  debtsIOwe,
  overdue,
  stockItem,
  lowStock,
  profit,
  sales,
}

class QueryIntent {
  const QueryIntent(this.kind, {this.item = '', this.month = false});
  final QueryKind kind;
  final String item;

  /// الفترة: هذا الشهر (وإلا اليوم للمبيعات، والكل للأرباح).
  final bool month;
}

class QueryAnswerer {
  QueryAnswerer._();

  static QueryIntent? parse(String raw) {
    final t = normalizeArabic(normalizeDigits(raw.trim()));
    if (t.isEmpty || t.length > 120) return null;
    bool has(List<String> w) => w.any(t.contains);
    final month = has(['الشهر', 'شهري']);

    final pb = RegExp(
      r'(?:كم|رصيد|حساب|كشف)\s+(?:لي\s+|علي\s+)?(?:عند|مع|عن)\s+(.+)$',
    ).firstMatch(t);
    if (pb != null) {
      final who = pb.group(1)!.replaceAll(RegExp(r'[؟?!.،,]+$'), '').trim();
      const generic = {
        'الناس',
        'الجميع',
        'الكل',
        'العملاء',
        'الزبائن',
        'الموردين',
      };
      if (who.isNotEmpty &&
          !generic.contains(who) &&
          who.split(' ').length <= 4) {
        return QueryIntent(QueryKind.partyBalance, item: who);
      }
    }
    if (has(['متاخر', 'متأخر', 'تاخر']) &&
        has(['دين', 'ديون', 'مستحق', 'عملاء', 'عميل', 'فواتير'])) {
      return const QueryIntent(QueryKind.overdue);
    }
    if (RegExp(r'كم\s+(لي|الي|إلي)(?![\u0600-\u06FF])').hasMatch(t) ||
        has(['مستحقاتي', 'ديوني لي', 'كم يطلبون', 'كم لي عند'])) {
      return const QueryIntent(QueryKind.debtsToMe);
    }
    if (RegExp(r'كم\s+(علي|عليّ)(?![\u0600-\u06FF])').hasMatch(t) ||
        has(['التزاماتي', 'ديوني علي', 'كم اطلب'])) {
      return const QueryIntent(QueryKind.debtsIOwe);
    }
    if (has(['نقص', 'ناقص', 'اوشك', 'خلص', 'منخفض']) &&
        has(['مخزون', 'اصناف', 'صنف'])) {
      return const QueryIntent(QueryKind.lowStock);
    }
    final st = RegExp(
      r'(?:كم\s+(?:باقي|بقي|متبقي|رصيد|مخزون)|مخزون|رصيد)\s+(?:من\s+|ال)?(.+)$',
    ).firstMatch(t);
    if (st != null && has(['باقي', 'مخزون', 'رصيد', 'متبقي'])) {
      final item = st
          .group(1)!
          .replaceAll(RegExp(r'^(?:صنف|منتج)\s+'), '')
          .trim();
      if (item.isNotEmpty && item.split(' ').length <= 4) {
        return QueryIntent(QueryKind.stockItem, item: item);
      }
    }
    if (has(['ربح', 'ارباح', 'أرباح', 'صافي الربح'])) {
      return QueryIntent(QueryKind.profit, month: month);
    }
    if (has(['مبيعات', 'بعت كم', 'كم بعت'])) {
      return QueryIntent(QueryKind.sales, month: month);
    }
    return null;
  }

  static String _m(double v, String cur) {
    final s = v == v.roundToDouble()
        ? v.toStringAsFixed(0)
        : v.toStringAsFixed(2);
    return '$s $cur'.trim();
  }

  /// الإجابة. [parties] من DebtEngine.parties، و[stock] من StockEngine.compute.
  static String answer(
    QueryIntent q, {
    required List<PartyDebt> parties,
    required List<StockStatus> stock,
    required List<InvoiceDoc> docs,
    required String currency,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    switch (q.kind) {
      case QueryKind.partyBalance:
        final key = normalizeArabic(q.item);
        final hits = parties.where((p) {
          final n = normalizeArabic(p.party);
          return n == key || n.contains(key) || key.contains(n);
        }).toList();
        if (hits.isEmpty) return 'ما لقيت رصيداً مفتوحاً باسم «${q.item}».';
        return hits
            .take(3)
            .map(
              (p) => p.side == DebtSide.receivable
                  ? '${p.party} عليه لك ${_m(p.balance, p.currency.isEmpty ? currency : p.currency)}${p.overdueAmount(at) > 0 ? ' (المتأخر ${_m(p.overdueAmount(at), p.currency.isEmpty ? currency : p.currency)})' : ''}.'
                  : 'لـ ${p.party} عليك ${_m(p.balance, p.currency.isEmpty ? currency : p.currency)}.',
            )
            .join('\n');
      case QueryKind.debtsToMe:
      case QueryKind.debtsIOwe:
        final side = q.kind == QueryKind.debtsToMe
            ? DebtSide.receivable
            : DebtSide.payable;
        final list = parties.where((p) => p.side == side).toList();
        if (list.isEmpty) {
          return side == DebtSide.receivable
              ? 'ما عندك مستحقات عند أحد.'
              : 'ما عليك التزامات.';
        }
        final total = <String, double>{};
        for (final p in list) {
          total[p.currency] = (total[p.currency] ?? 0) + p.balance;
        }
        final head = total.entries
            .map((e) => _m(e.value, e.key.isEmpty ? currency : e.key))
            .join(' + ');
        final top = list
            .take(3)
            .map((p) => '${p.party} ${_m(p.balance, p.currency)}')
            .join('، ');
        return side == DebtSide.receivable
            ? 'لك عند الناس $head (${list.length} طرف). الأكبر: $top.'
            : 'عليك $head (${list.length} طرف). الأكبر: $top.';
      case QueryKind.overdue:
        final late =
            parties
                .where(
                  (p) =>
                      p.side == DebtSide.receivable && p.overdueAmount(at) > 0,
                )
                .toList()
              ..sort(
                (a, b) => b.overdueAmount(at).compareTo(a.overdueAmount(at)),
              );
        if (late.isEmpty) return 'ما عندك مستحقات متأخرة. 👌';
        final top = late
            .take(4)
            .map(
              (p) =>
                  '${p.party} ${_m(p.overdueAmount(at), p.currency)} (${p.maxOverdueDays(at)} يوم)',
            )
            .join('، ');
        return 'متأخر عليك السداد من ${late.length} طرف: $top.';
      case QueryKind.stockItem:
        final key = normalizeArabic(q.item);
        final hits = stock.where((s) {
          final n = normalizeArabic(s.name);
          return n == key || n.contains(key) || key.contains(n);
        }).toList();
        if (hits.isEmpty)
          return 'ما لقيت صنف باسم «${q.item}» في المخزون المتتبَّع.';
        final s = hits.first;
        final cover = s.daysCover == null
            ? ''
            : '، يكفي تقريباً ${s.daysCover!.round()} يوم';
        return 'الباقي من ${s.name}: ${s.onHand == s.onHand.roundToDouble() ? s.onHand.toStringAsFixed(0) : s.onHand.toStringAsFixed(1)}$cover${s.isLow ? ' ⚠️ قارب النفاد' : ''}.';
      case QueryKind.lowStock:
        final low = stock.where((s) => s.isLow).take(6).toList();
        if (low.isEmpty) return 'ما في أصناف ناقصة الحين.';
        return 'أصناف قاربت النفاد: ${low.map((s) => '${s.name} (${s.onHand.toStringAsFixed(0)})').join('، ')}.';
      case QueryKind.profit:
      case QueryKind.sales:
        final from = q.month
            ? DateTime(at.year, at.month, 1)
            : (q.kind == QueryKind.sales
                  ? DateTime(at.year, at.month, at.day)
                  : null);
        final scope = q.month
            ? 'هذا الشهر'
            : (q.kind == QueryKind.sales ? 'اليوم' : 'إجمالاً');
        final sel = docs
            .where(
              (d) =>
                  from == null ||
                  (DateTime.tryParse(d.dateIso) ?? from).isBefore(from) ==
                      false,
            )
            .toList();
        final dash = ProfitDashboardEngine.build(invoices: sel);
        if (dash.isEmpty) return 'ما في فواتير مبيعات $scope.';
        if (q.kind == QueryKind.sales) {
          return 'مبيعاتك $scope: ${_m(dash.totalRevenue, currency)}.';
        }
        final warn = dash.unknownCostRevenue > 0
            ? ' (بدون احتساب ${_m(dash.unknownCostRevenue, currency)} لأصناف تكلفتها غير معروفة)'
            : '';
        return 'ربحك $scope: ${_m(dash.totalProfit, currency)} من مبيعات ${_m(dash.totalRevenue, currency)}$warn.';
    }
  }
}
