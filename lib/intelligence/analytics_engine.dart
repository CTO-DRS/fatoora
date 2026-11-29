/// محرك التحليلات: حساب المؤشرات الرئيسية والسلاسل الشهرية والعملاء
/// والأصناف الأعلى — خوارزميات تجميع وتطبيع على بيانات المستندات.
library;

import '../models/invoice.dart';
import '../models/invoice_item.dart';
import 'math_utils.dart';
import 'models.dart';
import 'text_utils.dart';

/// محرك التحليلات (دوال ثابتة بلا حالة).
class AnalyticsEngine {
  AnalyticsEngine._();

  /// حساب كل المؤشرات الرئيسية من قائمة المستندات.
  static Kpis computeKpis(List<InvoiceDoc> docs, DateTime now) {
    var invoicesCount = 0, quotationsCount = 0, inventoriesCount = 0;
    var revenue = 0.0, quotesValue = 0.0, collected = 0.0, outstanding = 0.0;
    var vat = 0.0, discounts = 0.0;
    var paid = 0, partial = 0, unpaid = 0;
    var overdueCount = 0, overdueAmount = 0.0;
    final clients = <String>{};
    final curMonthRevenue = <double>[];
    final prevMonthRevenue = <double>[];
    var docsThisMonth = 0;

    final monthStart = DateTime(now.year, now.month, 1);
    final prevMonthStart = DateTime(
      now.month == 1 ? now.year - 1 : now.year,
      now.month == 1 ? 12 : now.month - 1,
      1,
    );

    for (final d in docs) {
      switch (d.docType) {
        case DocType.invoice:
          invoicesCount++;
          final grand = d.grandTotal;
          revenue += grand;
          vat += d.vatAmount;
          discounts += d.discountAmount;
          // المحصّل محدود بالإجمالي حتى لو دُفع زيادة.
          final paidHere = d.paidAmount > grand ? grand : d.paidAmount;
          collected += paidHere < 0 ? 0 : paidHere;
          outstanding += d.remaining;
          switch (d.paymentStatus) {
            case PaymentStatus.paid:
              paid++;
              break;
            case PaymentStatus.partial:
              partial++;
              break;
            case PaymentStatus.unpaid:
              unpaid++;
              break;
            case PaymentStatus.none:
              break;
          }
          // المتأخرات: لم تُسدد نهائياً ومر على تاريخها أكثر من 30 يوماً.
          if (d.remaining > 0 && now.difference(d.date).inDays > 30) {
            overdueCount++;
            overdueAmount += d.remaining;
          }
          final name = normalizeArabic(d.clientName);
          if (name.isNotEmpty) clients.add(name);
          if (!d.date.isBefore(monthStart)) {
            curMonthRevenue.add(grand);
          } else if (!d.date.isBefore(prevMonthStart)) {
            prevMonthRevenue.add(grand);
          }
          break;
        case DocType.quotation:
          quotationsCount++;
          quotesValue += d.grandTotal;
          break;
        case DocType.inventory:
          inventoriesCount++;
          break;
        case DocType.creditNote:
          // الإشعار الدائن يخفض الإيراد والضريبة (لا يُحتسب فاتورة).
          revenue -= d.grandTotal;
          vat -= d.vatAmount;
          break;
        case DocType.debitNote:
          revenue += d.grandTotal;
          vat += d.vatAmount;
          break;
      }
      if (!d.date.isBefore(monthStart)) docsThisMonth++;
    }

    final billed = collected + outstanding;
    final collectionRate = billed <= 0 ? 1.0 : clamp01(collected / billed);
    final cur = curMonthRevenue.fold(0.0, (a, b) => a + b);
    final prev = prevMonthRevenue.fold(0.0, (a, b) => a + b);
    final growth = prev > 0 ? ((cur - prev) / prev) * 100 : null;

    return Kpis(
      docsCount: docs.length,
      invoicesCount: invoicesCount,
      quotationsCount: quotationsCount,
      inventoriesCount: inventoriesCount,
      revenueTotal: revenue,
      quotationsValue: quotesValue,
      collected: collected,
      outstanding: outstanding,
      collectionRate: collectionRate,
      avgInvoiceValue: invoicesCount == 0 ? 0 : revenue / invoicesCount,
      vatTotal: vat,
      discountsTotal: discounts,
      clientsCount: clients.length,
      currentMonthRevenue: cur,
      previousMonthRevenue: prev,
      momGrowthPct: growth,
      docsThisMonth: docsThisMonth,
      paidCount: paid,
      partialCount: partial,
      unpaidCount: unpaid,
      overdueCount: overdueCount,
      overdueAmount: overdueAmount,
    );
  }

  /// سلسلة الإيرادات الشهرية لآخر [months] شهر (فواتير فقط).
  /// الأشهر الفارغة تظهر بقيمة صفر حتى تظل الصورة كاملة.
  static List<MonthlyPoint> monthlySeries(
    List<InvoiceDoc> invoices,
    DateTime now, {
    int months = 6,
  }) {
    final start = DateTime(now.year, now.month, 1);
    final buckets = <String, MonthlyPoint>{};
    final order = <String>[];
    for (var i = months - 1; i >= 0; i--) {
      final m = DateTime(start.year, start.month - i, 1);
      final key = '${m.year}-${m.month.toString().padLeft(2, '0')}';
      buckets[key] = MonthlyPoint(
        year: m.year,
        month: m.month,
        revenue: 0,
        invoices: 0,
      );
      order.add(key);
    }
    for (final d in invoices) {
      final date = d.date;
      final key = '${date.year}-${date.month.toString().padLeft(2, '0')}';
      final bucket = buckets[key];
      if (bucket == null) continue; // خارج النافذة الزمنية.
      buckets[key] = MonthlyPoint(
        year: bucket.year,
        month: bucket.month,
        revenue: bucket.revenue + d.grandTotal,
        invoices: bucket.invoices + 1,
      );
    }
    return [for (final k in order) buckets[k]!];
  }

  /// أعلى العملاء حسب إجمالي الفواتير (بدمج الأسماء المتشابهة بعد التطبيع).
  static List<TopClientStats> topClients(
    List<InvoiceDoc> invoices, {
    int limit = 5,
  }) {
    final totals = <String, double>{};
    final counts = <String, int>{};
    final outstanding = <String, double>{};
    final display = <String, String>{};
    for (final d in invoices) {
      final raw = d.clientName.trim();
      if (raw.isEmpty) continue;
      final key = normalizeArabic(raw);
      totals[key] = (totals[key] ?? 0) + d.grandTotal;
      counts[key] = (counts[key] ?? 0) + 1;
      outstanding[key] = (outstanding[key] ?? 0) + d.remaining;
      display[key] ??= raw;
    }
    final entries = totals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final out = <TopClientStats>[];
    for (final e in entries.take(limit)) {
      out.add(
        TopClientStats(
          name: display[e.key] ?? e.key,
          docsCount: counts[e.key] ?? 0,
          total: e.value,
          outstanding: outstanding[e.key] ?? 0,
        ),
      );
    }
    return out;
  }

  /// أعلى الأصناف حسب الإيراد (المفتاح: النوع المطبع، أو الكود عند غيابه).
  static List<TopItemStats> topItems(
    List<InvoiceDoc> invoices, {
    int limit = 5,
  }) {
    final revenue = <String, double>{};
    final qty = <String, double>{};
    final docsCount = <String, int>{};
    final prices = <String, List<double>>{};
    final lastPrice = <String, double>{};
    final display = <String, String>{};
    final codeOf = <String, String>{};
    // المستندات مرتبة من الأحدث عادة؛ نمرر بترتيب معكوس حتى يكون
    // آخر سعر مسجل هو الأخير المكتوب.
    for (final d in invoices) {
      for (final item in d.items) {
        final key = _itemKey(item);
        if (key.isEmpty) continue;
        final line = item.lineTotal;
        revenue[key] = (revenue[key] ?? 0) + line;
        qty[key] = (qty[key] ?? 0) + (item.quantity ?? 0);
        docsCount[key] = (docsCount[key] ?? 0) + 1;
        (prices[key] ??= []).add(item.unitPrice ?? 0);
        lastPrice[key] = item.unitPrice ?? 0;
        display[key] ??= item.type.trim().isNotEmpty
            ? item.type.trim()
            : (item.code.trim().isNotEmpty ? item.code.trim() : key);
        codeOf[key] ??= item.code.trim();
      }
    }
    final entries = revenue.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final out = <TopItemStats>[];
    for (final e in entries.take(limit)) {
      out.add(
        TopItemStats(
          label: display[e.key] ?? e.key,
          code: codeOf[e.key] ?? '',
          quantity: qty[e.key] ?? 0,
          revenue: e.value,
          avgPrice: meanOf(prices[e.key] ?? const []),
          lastPrice: lastPrice[e.key] ?? 0,
          docsCount: docsCount[e.key] ?? 0,
        ),
      );
    }
    return out;
  }

  /// مفتاح تجميع الصنف.
  static String itemKey(InvoiceItem item) => _itemKey(item);

  static String _itemKey(InvoiceItem item) {
    final type = normalizeArabic(item.type);
    if (type.isNotEmpty) return type;
    return normalizeArabic(item.code);
  }
}
