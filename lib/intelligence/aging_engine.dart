/// محرك أعمار الديون (نقي دون Flutter).
///
/// يوزع المبالغ غير المسددة على شرائح زمنية (حالية، 30، 60، 90،
/// وأكثر من 90 يوماً) إجمالياً ولكل عميل ولكل عملة، ويحسب
/// التأخير المتوسط لتحصيل كل عميل من سجل دفعاته.
library;

import '../models/invoice.dart';
import '../models/payment.dart';
import 'text_utils.dart';

/// شريحة عمر دين واحدة.
enum AgingBucket { current, d30, d60, d90, d90plus }

extension AgingBucketX on AgingBucket {
  /// التسمية المعروضة.
  String get label {
    switch (this) {
      case AgingBucket.current:
        return 'غير مستحق بعد';
      case AgingBucket.d30:
        return '1 - 30 يوماً';
      case AgingBucket.d60:
        return '31 - 60 يوماً';
      case AgingBucket.d90:
        return '61 - 90 يوماً';
      case AgingBucket.d90plus:
        return 'أكثر من 90 يوماً';
    }
  }

  /// تسمية قصيرة للرسوم.
  String get shortLabel {
    switch (this) {
      case AgingBucket.current:
        return 'حالية';
      case AgingBucket.d30:
        return '30-';
      case AgingBucket.d60:
        return '60-';
      case AgingBucket.d90:
        return '90-';
      case AgingBucket.d90plus:
        return '+90';
    }
  }

  /// الترتيب من الأسوأ للأفضل (الأكبر عمراً أولاً في العرض).
  int get order {
    switch (this) {
      case AgingBucket.d90plus:
        return 0;
      case AgingBucket.d90:
        return 1;
      case AgingBucket.d60:
        return 2;
      case AgingBucket.d30:
        return 3;
      case AgingBucket.current:
        return 4;
    }
  }
}

/// مبلغ داخل شريحة داخل عملة معينة.
class AgingEntry {
  const AgingEntry({
    required this.bucket,
    required this.currency,
    required this.amount,
    required this.docsCount,
  });

  final AgingBucket bucket;
  final String currency;
  final double amount;
  final int docsCount;
}

/// تصنيف فاتورة متأخرة واحدة.
class AgingDocEntry {
  const AgingDocEntry({
    required this.doc,
    required this.bucket,
    required this.remaining,
    required this.ageDays,
  });

  final InvoiceDoc doc;
  final AgingBucket bucket;
  final double remaining;
  final int ageDays;
}

/// نتيجة أعمار الديون الكاملة.
class AgingReport {
  const AgingReport({
    required this.entries,
    required this.docs,
    required this.totalOutstanding,
    required this.generatedAt,
  });

  /// كل الخلايا (شريحة × عملة).
  final List<AgingEntry> entries;

  /// الفواتير غير المسددة مرتبة من الأقدم والأشد خطراً.
  final List<AgingDocEntry> docs;

  /// إجمالي المتبقي (بكل العملات مجتمعة رقمياً — للعرض المفصل
  /// استخدم التقسيم حسب العملة من [entries]).
  final double totalOutstanding;
  final DateTime generatedAt;

  bool get isEmpty => docs.isEmpty;

  /// مبالغ شريحة معينة مقسمة حسب العملة (عملة -> مبلغ).
  Map<String, double> amountsForBucket(AgingBucket bucket) {
    final out = <String, double>{};
    for (final e in entries) {
      if (e.bucket == bucket && e.amount > 0) {
        out[e.currency] = (out[e.currency] ?? 0) + e.amount;
      }
    }
    return out;
  }

  /// العملات الموجودة في التقرير مرتبة.
  List<String> get currencies {
    final set = <String>{};
    for (final e in entries) {
      if (e.amount > 0) set.add(e.currency);
    }
    final list = set.toList()..sort();
    return list;
  }
}

/// محرك أعمار الديون (دوال ثابتة بلا حالة).
class AgingEngine {
  AgingEngine._();

  /// شريحة العمر لعدد أيام التأخير.
  static AgingBucket bucketFor(int ageDays) {
    if (ageDays <= 0) return AgingBucket.current;
    if (ageDays <= 30) return AgingBucket.d30;
    if (ageDays <= 60) return AgingBucket.d60;
    if (ageDays <= 90) return AgingBucket.d90;
    return AgingBucket.d90plus;
  }

  /// بناء تقرير أعمار الديون من الفواتير.
  /// [now] يُمرر للاختبارات وإلا اللحظة الحالية.
  static AgingReport build(List<InvoiceDoc> docs, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final counters = <String, Map<AgingBucket, (double, int)>>{};
    final docEntries = <AgingDocEntry>[];
    double total = 0;

    for (final d in docs) {
      // الفواتير فقط لها تحصيل، وبقية الأنواع إذا أُدخل مدفوع.
      if (!d.paymentTracked) continue;
      final remaining = d.remaining;
      if (remaining <= 0) continue;
      final age = at.difference(d.date).inDays;
      final bucket = bucketFor(age);
      docEntries.add(
        AgingDocEntry(
          doc: d,
          bucket: bucket,
          remaining: remaining,
          ageDays: age,
        ),
      );
      total += remaining;
      final key = _currencyKey(d.currency);
      final perBucket = counters[key] ??= {};
      final prev = perBucket[bucket] ?? (0.0, 0);
      perBucket[bucket] = (prev.$1 + remaining, prev.$2 + 1);
    }

    // الفواتير الأقدم أولاً (الأشد استحقاقاً).
    docEntries.sort((a, b) => b.ageDays.compareTo(a.ageDays));

    final entries = <AgingEntry>[];
    counters.forEach((currency, perBucket) {
      for (final bucket in AgingBucket.values) {
        final v = perBucket[bucket];
        if (v == null) continue;
        if (v.$1 <= 0) continue;
        entries.add(
          AgingEntry(
            bucket: bucket,
            currency: currency,
            amount: v.$1,
            docsCount: v.$2,
          ),
        );
      }
    });
    // الترتيب: الأسوأ أولاً ثم العملة.
    entries.sort((a, b) {
      final c = a.bucket.order.compareTo(b.bucket.order);
      return c != 0 ? c : a.currency.compareTo(b.currency);
    });

    return AgingReport(
      entries: entries,
      docs: docEntries,
      totalOutstanding: total,
      generatedAt: at,
    );
  }

  /// متوسط أيام التأخير حتى السداد لكل عميل (من سجل الدفعات).
  /// يعيد خريطة: اسم العميل المطبع -> متوسط الأيام.
  /// العملاء بلا دفعات مسجلة لا يظهرون.
  static Map<String, double> collectionDelayByCustomer(List<InvoiceDoc> docs) {
    final sums = <String, (double, int)>{};
    for (final d in docs) {
      if (d.docType != DocType.invoice) continue;
      for (final p in d.payments) {
        final payDate = DateTime.tryParse(p.dateIso);
        if (payDate == null) continue;
        final delay = payDate.difference(d.date).inDays.clamp(0, 3650);
        final key = normalizeArabic(d.clientName.trim());
        if (key.isEmpty) continue;
        final prev = sums[key] ?? (0.0, 0);
        sums[key] = (prev.$1 + delay, prev.$2 + 1);
      }
    }
    final out = <String, double>{};
    sums.forEach((key, v) {
      if (v.$2 > 0) out[key] = v.$1 / v.$2;
    });
    return out;
  }

  /// التاريخ المتوقع لسداد فاتورة غير مسددة بناء على متوسط تأخير
  /// العميل (أو 30 يوماً الافتراضية). يعيد null إذا كانت مسددة.
  static DateTime? expectedSettlement(
    InvoiceDoc doc, {
    double? customerAvgDelay,
  }) {
    if (doc.remaining <= 0) return null;
    final days = (customerAvgDelay != null && customerAvgDelay > 0)
        ? customerAvgDelay.round().clamp(1, 365)
        : 30;
    return doc.date.add(Duration(days: days));
  }

  static String _currencyKey(String currency) {
    final t = currency.trim();
    return t.isEmpty ? '' : t;
  }
}

/// كشف حساب عميل: حركات زمنية مع رصيد متراكم (نقي دون Flutter).
class StatementLine {
  const StatementLine({
    required this.doc,
    required this.direction,
    required this.amount,
    required this.balanceAfter,
    this.payment,
  });

  /// المستند المصدر (فاتورة مدينة أو فاتورة تحمل الدفعة الدائنة).
  final InvoiceDoc doc;

  /// 'debit' (فاتورة تزيد الرصيد) أو 'credit' (دفعة تخفض الرصيد).
  final String direction;

  final double amount;

  /// الرصيد بعد الحركة.
  final double balanceAfter;

  /// الدفعة المرتبطة إن كانت الحركة دفعة.
  final PaymentRecord? payment;

  bool get isDebit => direction == 'debit';
}

/// كشف حساب عميل كامل.
class CustomerStatement {
  const CustomerStatement({
    required this.customerName,
    required this.currency,
    required this.lines,
    required this.closingBalance,
    required this.generatedAt,
  });

  final String customerName;
  final String currency;
  final List<StatementLine> lines;
  final double closingBalance;
  final DateTime generatedAt;

  double get totalBilled =>
      lines.fold(0, (s, l) => l.direction == 'debit' ? s + l.amount : s);

  double get totalPaid =>
      lines.fold(0, (s, l) => l.direction == 'credit' ? s + l.amount : s);

  bool get isEmpty => lines.isEmpty;
}

/// بناء كشف حساب عميل واحد بعملة واحدة (نقي قابل للاختبار).
class StatementBuilder {
  StatementBuilder._();

  static CustomerStatement build({
    required String customerName,
    required List<InvoiceDoc> docs,
    String currency = '',
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final target = normalizeArabic(customerName.trim());
    final currencyKey = currency.trim();

    // الحركات: فواتير (مدين) ودفعات (دائن).
    final movements =
        <(DateTime, String, double, InvoiceDoc, PaymentRecord?)>[];
    for (final d in docs) {
      if (d.docType != DocType.invoice) continue;
      if (normalizeArabic(d.clientName.trim()) != target) continue;
      final docCur = d.currency.trim();
      // كشف بعملة محددة يعرض فواتير تلك العملة فقط؛
      // والكشف بلا عملة يعرض كل العملات (بأرصدة منفصلة لاحقاً إن لزم).
      if (currencyKey.isNotEmpty && docCur != currencyKey) continue;
      if (d.grandTotal > 0) {
        movements.add((d.date, 'debit', d.grandTotal, d, null));
        for (final p in d.payments) {
          final pd = DateTime.tryParse(p.dateIso);
          if (pd == null || p.amount <= 0) continue;
          movements.add((pd, 'credit', p.amount, d, p));
        }
      }
    }
    movements.sort((a, b) => a.$1.compareTo(b.$1));

    var balance = 0.0;
    final lines = <StatementLine>[];
    for (final m in movements) {
      // الفاتورة تزيد الرصيد (مدين)، والدفعة تخفضه (دائن).
      balance += m.$2 == 'debit' ? m.$3 : -m.$3;
      lines.add(
        StatementLine(
          doc: m.$4,
          direction: m.$2,
          amount: m.$3,
          balanceAfter: balance,
          payment: m.$5,
        ),
      );
    }

    return CustomerStatement(
      customerName: customerName.trim(),
      currency: currencyKey,
      lines: lines,
      closingBalance: balance,
      generatedAt: at,
    );
  }
}
