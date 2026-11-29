/// ملخص فترة محاسبية (نقي دون Flutter): إيراد وتحصيل وضريبة
/// وخصومات وتوزيع طرق السداد لفترة زمنية مختارة، مقسماً حسب العملة.
library;

import '../models/invoice.dart';
import '../models/payment.dart';

/// نطاق فترة جاهز.
enum PeriodRange { thisMonth, lastMonth, last30, last90, thisYear, all }

extension PeriodRangeX on PeriodRange {
  String get label {
    switch (this) {
      case PeriodRange.thisMonth:
        return 'هذا الشهر';
      case PeriodRange.lastMonth:
        return 'الشهر الماضي';
      case PeriodRange.last30:
        return 'آخر 30 يوماً';
      case PeriodRange.last90:
        return 'آخر 90 يوماً';
      case PeriodRange.thisYear:
        return 'هذه السنة';
      case PeriodRange.all:
        return 'كل الفترات';
    }
  }

  /// حدود الفترة [من، إلى).
  (DateTime, DateTime) bounds(DateTime now) {
    switch (this) {
      case PeriodRange.thisMonth:
        return (
          DateTime(now.year, now.month, 1),
          DateTime(now.year, now.month + 1, 1),
        );
      case PeriodRange.lastMonth:
        return (
          DateTime(now.year, now.month - 1, 1),
          DateTime(now.year, now.month, 1),
        );
      case PeriodRange.last30:
        return (now.subtract(const Duration(days: 30)), now);
      case PeriodRange.last90:
        return (now.subtract(const Duration(days: 90)), now);
      case PeriodRange.thisYear:
        return (DateTime(now.year, 1, 1), DateTime(now.year + 1, 1, 1));
      case PeriodRange.all:
        return (DateTime(2000), DateTime(2200));
    }
  }
}

/// أرقام فترة واحدة لعملة واحدة.
class PeriodStats {
  const PeriodStats({
    required this.currency,
    required this.invoicesCount,
    required this.revenue,
    required this.collected,
    required this.vatCollected,
    required this.discounts,
    required this.quotationsValue,
    required this.quotationsCount,
    required this.paymentsByMethod,
  });

  final String currency;
  final int invoicesCount;
  final double revenue;
  final double collected;
  final double vatCollected;
  final double discounts;
  final double quotationsValue;
  final int quotationsCount;

  /// توزيع الدفعات المسجلة خلال الفترة حسب الطريقة.
  final Map<PaymentMethod, double> paymentsByMethod;

  double get outstanding => revenue > collected ? revenue - collected : 0;

  double get avgInvoice => invoicesCount > 0 ? revenue / invoicesCount : 0;

  double get collectionRate =>
      revenue <= 0 ? 0 : (collected / revenue).clamp(0, 1);
}

/// ملخص فترة كامل مقسم حسب العملة.
class PeriodReport {
  const PeriodReport({
    required this.range,
    required this.from,
    required this.to,
    required this.statsByCurrency,
    required this.generatedAt,
  });

  final PeriodRange range;
  final DateTime from;
  final DateTime to;

  /// مفتاح العملة (نص فارغ = بلا عملة محددة) -> أرقام الفترة.
  final Map<String, PeriodStats> statsByCurrency;
  final DateTime generatedAt;

  bool get isEmpty => statsByCurrency.isEmpty;

  /// العملات الحاضرة في الفترة مرتبة.
  List<String> get currencies {
    final keys = statsByCurrency.keys.where((k) => k.isNotEmpty).toList()
      ..sort();
    if (keys.isEmpty && statsByCurrency.containsKey('')) return [''];
    return keys;
  }
}

/// محرك ملخص الفترة (دوال ثابتة بلا حالة).
class PeriodEngine {
  PeriodEngine._();

  /// بناء ملخص فترة من كل المستندات.
  /// التحصيل يُنسب للفترة التي سُددت فيها الدفعة (أساس نقدي)
  /// للدفعات المسجلة، وللفواتير بلا سجل دفعات يُنسب مدفوعها
  /// لتاريخ الفاتورة (توافقاً مع الأسلوب القديم).
  static PeriodReport build(
    List<InvoiceDoc> docs, {
    required PeriodRange range,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final (from, to) = range.bounds(at);

    final builders = <String, _StatsBuilder>{};
    PeriodStatsBuilderFor(String currency) =>
        builders[currency] ??= _StatsBuilder(currency);

    for (final d in docs) {
      final inRange = !d.date.isBefore(from) && d.date.isBefore(to);
      final key = d.currency.trim();
      if (d.docType == DocType.quotation) {
        if (inRange) {
          PeriodStatsBuilderFor(key)
            ..quotationsValue += d.grandTotal
            ..quotationsCount += 1;
        }
        continue;
      }
      if (d.docType == DocType.creditNote || d.docType == DocType.debitNote) {
        if (inRange) {
          final sign = d.docType == DocType.creditNote ? -1.0 : 1.0;
          PeriodStatsBuilderFor(key)
            ..revenue += sign * d.grandTotal
            ..vatCollected += sign * d.vatAmount;
        }
        continue;
      }
      if (d.docType != DocType.invoice) continue;
      if (inRange) {
        final b = PeriodStatsBuilderFor(key)
          ..invoicesCount += 1
          ..revenue += d.grandTotal
          ..vatCollected += d.vatAmount
          ..discounts += d.discountAmount;
        // للفاتورة بلا دفعات مسجلة: نُنسب مدفوعها لتاريخها (توافق قديم).
        if (d.payments.isEmpty && d.paidAmount > 0) {
          b.collected += d.paidAmount;
        }
      }
      // الدفعات المسجلة تُنسب لتاريخ الدفعة (أساس نقدي حقيقي).
      for (final p in d.payments) {
        final pd = DateTime.tryParse(p.dateIso) ?? p.date;
        if (pd.isBefore(from) || !pd.isBefore(to)) continue;
        if (p.amount <= 0) continue;
        PeriodStatsBuilderFor(key).collected += p.amount;
        final byMethod = PeriodStatsBuilderFor(key).paymentsByMethod;
        byMethod[p.method] = (byMethod[p.method] ?? 0) + p.amount;
      }
    }

    final out = <String, PeriodStats>{};
    builders.forEach((key, b) => out[key] = b.build());
    return PeriodReport(
      range: range,
      from: from,
      to: to,
      statsByCurrency: out,
      generatedAt: at,
    );
  }
}

/// مجمّع داخلي لأرقام فترة عملة واحدة.
class _StatsBuilder {
  _StatsBuilder(this.currency);

  final String currency;
  final Map<PaymentMethod, double> paymentsByMethod = {};
  int invoicesCount = 0;
  double revenue = 0;
  double collected = 0;
  double vatCollected = 0;
  double discounts = 0;
  double quotationsValue = 0;
  int quotationsCount = 0;

  PeriodStats build() => PeriodStats(
    currency: currency,
    invoicesCount: invoicesCount,
    revenue: revenue,
    collected: collected,
    vatCollected: vatCollected,
    discounts: discounts,
    quotationsValue: quotationsValue,
    quotationsCount: quotationsCount,
    paymentsByMethod: Map.of(paymentsByMethod),
  );
}
