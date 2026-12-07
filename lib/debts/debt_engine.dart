/// محرك الديون: يجمع الفواتير غير المسددة (لي)، ومشتريات الموردين (عليّ)،
/// والديون اليدوية في صورة موحدة، ثم يحسب الأطراف والإجماليات والتأخر والأعمار.
/// نقي بلا Flutter ولا قاعدة بيانات.
library;

import '../intelligence/notification_schedule_engine.dart';
import '../inventory/inventory_models.dart';
import '../intelligence/text_utils.dart';
import '../models/debt.dart';
import '../models/invoice.dart';
import '../models/journal.dart';
import '../models/payment_voucher.dart';
import '../models/receipt_voucher.dart';

enum DebtSide { receivable, payable }

enum DebtSource { invoice, purchase, manual }

extension DebtSourceX on DebtSource {
  String get label => switch (this) {
    DebtSource.invoice => 'فاتورة',
    DebtSource.purchase => 'مشتريات',
    DebtSource.manual => 'دين يدوي',
  };
}

/// عمر الدين من تاريخ الاستحقاق (أو من تاريخ الإنشاء عند غياب الاستحقاق).
enum DebtBucket { notDue, d1to30, d31to60, d61to90, over90 }

extension DebtBucketX on DebtBucket {
  String get label => switch (this) {
    DebtBucket.notDue => 'غير مستحق بعد',
    DebtBucket.d1to30 => 'متأخر 1-30 يوماً',
    DebtBucket.d31to60 => 'متأخر 31-60 يوماً',
    DebtBucket.d61to90 => 'متأخر 61-90 يوماً',
    DebtBucket.over90 => 'متأخر أكثر من 90 يوماً',
  };
}

class DebtItem {
  DebtItem({
    required this.side,
    required this.source,
    required this.sourceId,
    required this.party,
    required this.currency,
    required this.ref,
    required this.dateIso,
    required this.due,
    required this.total,
    required this.paid,
    this.phone = '',
    this.note = '',
  });

  final DebtSide side;
  final DebtSource source;
  final int? sourceId;
  final String party;
  final String phone;
  final String currency;
  final String ref;
  final String dateIso;

  /// تاريخ الاستحقاق، أو null بلا موعد.
  final DateTime? due;
  final double total;
  final double paid;
  final String note;

  double get remaining {
    final r = total - paid;
    return r < 0.005 ? 0 : r;
  }

  /// أيام التأخر (>0 متأخر)، 0 عند عدم الاستحقاق بعد أو بلا موعد.
  int overdueDays(DateTime now) {
    if (due == null) return 0;
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(due!.year, due!.month, due!.day);
    final diff = today.difference(d).inDays;
    return diff > 0 ? diff : 0;
  }

  bool isOverdue(DateTime now) => remaining > 0 && overdueDays(now) > 0;

  /// أيام حتى الاستحقاق (سالب = متأخر). null بلا موعد.
  int? daysUntilDue(DateTime now) {
    if (due == null) return null;
    final today = DateTime(now.year, now.month, now.day);
    return DateTime(due!.year, due!.month, due!.day).difference(today).inDays;
  }

  DebtBucket bucket(DateTime now) {
    final d = overdueDays(now);
    if (d <= 0) return DebtBucket.notDue;
    if (d <= 30) return DebtBucket.d1to30;
    if (d <= 60) return DebtBucket.d31to60;
    if (d <= 90) return DebtBucket.d61to90;
    return DebtBucket.over90;
  }
}

/// دفعة «على الحساب» غير مربوطة بفاتورة/مشتريات (سند قبض أو صرف).
class DebtCredit {
  const DebtCredit({
    required this.ref,
    required this.dateIso,
    required this.amount,
  });
  final String ref;
  final String dateIso;
  final double amount;
}

/// رصيد طرف واحد بعملة واحدة.
class PartyDebt {
  PartyDebt({
    required this.side,
    required this.party,
    required this.currency,
    required this.items,
    required this.credits,
    this.phone = '',
  });
  final DebtSide side;
  final String party;
  final String phone;
  final String currency;
  final List<DebtItem> items;
  final List<DebtCredit> credits;

  double get gross => items.fold(0.0, (s, i) => s + i.remaining);
  double get creditTotal => credits.fold(0.0, (s, c) => s + c.amount);

  /// الرصيد الصافي (سالب = دفعة مقدّمة زائدة).
  double get balance => _r(gross - creditTotal);

  /// المتأخر لا يتجاوز الرصيد الصافي (الدفعات على الحساب تُخصم منه).
  double overdueAmount(DateTime now) {
    final raw = items
        .where((i) => i.isOverdue(now))
        .fold(0.0, (s, i) => s + i.remaining);
    final cap = balance > 0 ? balance : 0.0;
    return _r(raw < cap ? raw : cap);
  }

  int maxOverdueDays(DateTime now) => items.fold(
    0,
    (m, i) =>
        i.isOverdue(now) && i.overdueDays(now) > m ? i.overdueDays(now) : m,
  );

  /// أقرب استحقاق قادم (أو null).
  DateTime? nextDue(DateTime now) {
    DateTime? best;
    for (final i in items) {
      if (i.remaining <= 0 || i.due == null) continue;
      if (i.isOverdue(now)) continue;
      if (best == null || i.due!.isBefore(best)) best = i.due;
    }
    return best;
  }
}

double _r(double v) => (v * 100).round() / 100;

class CurrencyTotals {
  CurrencyTotals(this.currency);
  final String currency;
  double receivable = 0;
  double payable = 0;
  double receivableOverdue = 0;
  double payableOverdue = 0;
  double dueSoonReceivable = 0;
  double dueSoonPayable = 0;

  double get net => _r(receivable - payable);
}

class DebtSummary {
  DebtSummary({required this.byCurrency});
  final Map<String, CurrencyTotals> byCurrency;
  bool get isEmpty => byCurrency.isEmpty;
}

/// تنبيه مجدول لموعد استحقاق (يُعرض في وقته حتى لو التطبيق مغلق).
class DebtAlert {
  const DebtAlert({
    required this.id,
    required this.when,
    required this.title,
    required this.body,
  });
  final int id;
  final DateTime when;
  final String title;
  final String body;
}

class DebtEngine {
  DebtEngine._();

  static String partyKey(String name) => normalizeArabic(name.trim());

  /// فواتير المبيعات غير المسددة. تُستبعد المسودات والملغاة وعروض الأسعار.
  static List<DebtItem> fromInvoices(
    List<InvoiceDoc> docs, {
    int creditDays = 30,
  }) {
    final out = <DebtItem>[];
    for (final d in docs) {
      if (d.docType != DocType.invoice && d.docType != DocType.debitNote) {
        continue;
      }
      if (d.isDraft || d.docStatus == DocStatus.cancelled) continue;
      if (d.clientName.trim().isEmpty) continue;
      final total = d.grandTotal;
      if (total - d.paidAmount < 0.005) continue;
      out.add(
        DebtItem(
          side: DebtSide.receivable,
          source: DebtSource.invoice,
          sourceId: d.id,
          party: d.clientName.trim(),
          currency: d.currency,
          ref: d.docNumber,
          dateIso: d.dateIso,
          due: d.effectiveDueDate(creditDays),
          total: total,
          paid: d.paidAmount,
        ),
      );
    }
    return out;
  }

  /// مشتريات غير مسددة. المورد بلا موعد استحقاق صريح.
  static List<DebtItem> fromPurchases(List<PurchaseDoc> list) => [
    for (final p in list)
      if (p.supplierName.trim().isNotEmpty && p.remaining > 0.004)
        DebtItem(
          side: DebtSide.payable,
          source: DebtSource.purchase,
          sourceId: p.id,
          party: p.supplierName.trim(),
          currency: p.currency,
          ref: p.docNumber.isNotEmpty ? p.docNumber : p.refNumber,
          dateIso: p.dateIso,
          due: null,
          total: p.total,
          paid: p.paidAmount,
        ),
  ];

  static List<DebtItem> fromManual(List<Debt> list) => [
    for (final d in list)
      if (!d.isSettled)
        DebtItem(
          side: d.direction == DebtDirection.owedToMe
              ? DebtSide.receivable
              : DebtSide.payable,
          source: DebtSource.manual,
          sourceId: d.id,
          party: d.party.trim(),
          phone: d.phone,
          currency: d.currency,
          ref: '#${d.id ?? ''}',
          dateIso: d.dateIso,
          due: d.dueIso.isEmpty ? null : DateTime.tryParse(d.dueIso),
          total: d.amount,
          paid: d.paid,
          note: d.note,
        ),
  ];

  /// يجمع العناصر في أرصدة أطراف، مع خصم دفعات «على الحساب» غير المربوطة.
  static List<PartyDebt> parties(
    List<DebtItem> items, {
    List<ReceiptVoucher> receipts = const [],
    List<PaymentVoucher> payments = const [],
  }) {
    final map = <String, PartyDebt>{};
    String k(DebtSide s, String party, String cur) =>
        '${s.name}|${partyKey(party)}|${normalizeCurrencyKey(cur)}';
    for (final i in items) {
      if (i.remaining <= 0) continue;
      final key = k(i.side, i.party, i.currency);
      final p = map[key] ??= PartyDebt(
        side: i.side,
        party: i.party,
        currency: i.currency,
        items: [],
        credits: [],
        phone: i.phone,
      );
      p.items.add(i);
    }
    for (final v in receipts) {
      if (v.invoiceId != null) continue; // مطبّق أصلاً كدفعة على الفاتورة.
      final p = map[k(DebtSide.receivable, v.payerName, v.currency)];
      p?.credits.add(
        DebtCredit(ref: v.number, dateIso: v.dateIso, amount: v.amount),
      );
    }
    for (final v in payments) {
      if (v.account != 'payable') continue;
      final p = map[k(DebtSide.payable, v.payeeName, v.currency)];
      p?.credits.add(
        DebtCredit(ref: v.number, dateIso: v.dateIso, amount: v.amount),
      );
    }
    final list = map.values.where((p) => p.balance > 0.004).toList();
    list.sort((a, b) => b.balance.compareTo(a.balance));
    return list;
  }

  static DebtSummary summarize(
    List<PartyDebt> parties, {
    DateTime? now,
    int soonDays = 7,
  }) {
    final at = now ?? DateTime.now();
    final by = <String, CurrencyTotals>{};
    for (final p in parties) {
      final key = normalizeCurrencyKey(p.currency);
      final t = by[key] ??= CurrencyTotals(p.currency);
      final overdue = p.overdueAmount(at);
      var soon = 0.0;
      for (final i in p.items) {
        final d = i.daysUntilDue(at);
        if (d != null && d >= 0 && d <= soonDays) soon += i.remaining;
      }
      if (p.side == DebtSide.receivable) {
        t.receivable = _r(t.receivable + p.balance);
        t.receivableOverdue = _r(t.receivableOverdue + overdue);
        t.dueSoonReceivable = _r(t.dueSoonReceivable + soon);
      } else {
        t.payable = _r(t.payable + p.balance);
        t.payableOverdue = _r(t.payableOverdue + overdue);
        t.dueSoonPayable = _r(t.dueSoonPayable + soon);
      }
    }
    return DebtSummary(byCurrency: by);
  }

  /// أعمار الدين لجهة واحدة حسب العملة.
  static Map<DebtBucket, double> aging(
    List<PartyDebt> parties,
    DebtSide side,
    String currency, {
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final out = {for (final b in DebtBucket.values) b: 0.0};
    final key = normalizeCurrencyKey(currency);
    for (final p in parties) {
      if (p.side != side || normalizeCurrencyKey(p.currency) != key) continue;
      for (final i in p.items) {
        out[i.bucket(at)] = _r(out[i.bucket(at)]! + i.remaining);
      }
    }
    return out;
  }

  /// نص رسالة تذكير (واتساب) مهذب لطرف مدين لي.
  static String reminderText(
    PartyDebt p, {
    required String senderName,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final overdue = p.overdueAmount(at);
    final b = StringBuffer()
      ..writeln('السلام عليكم ${p.party}،')
      ..writeln(
        'تذكير ودّي بأن رصيدكم المستحق لدينا ${_fmt(p.balance)} ${p.currency}'
        '${overdue > 0 ? ' (منه ${_fmt(overdue)} متأخر السداد)' : ''}.',
      );
    final lines = p.items.where((i) => i.remaining > 0).take(8).toList();
    if (lines.isNotEmpty) b.writeln('التفاصيل:');
    for (final i in lines) {
      final due = i.due == null ? '' : ' - الاستحقاق ${_d(i.due!)}';
      b.writeln(
        '• ${i.ref.isEmpty ? i.source.label : i.ref}: ${_fmt(i.remaining)}$due',
      );
    }
    if (p.items.length > 8) b.writeln('• و${p.items.length - 8} بنود أخرى');
    b.writeln('نرجو التكرم بالسداد في أقرب وقت، وشكراً لتعاونكم.');
    if (senderName.trim().isNotEmpty) b.writeln(senderName.trim());
    return b.toString().trimRight();
  }

  /// إشعار يومي واحد بالديون المستحقة: ما استحق اليوم أو تأخر (لي وعليّ).
  /// null عند عدم وجود شيء.
  static Reminder? dueReminder(List<PartyDebt> parties, {DateTime? now}) {
    final at = now ?? DateTime.now();
    var myOverdue = 0, myDueToday = 0, iOweDue = 0;
    for (final p in parties) {
      for (final i in p.items) {
        if (i.remaining <= 0 || i.due == null) continue;
        final d = i.daysUntilDue(at)!;
        if (p.side == DebtSide.receivable) {
          if (d < 0) myOverdue++;
          if (d == 0) myDueToday++;
        } else if (d <= 0) {
          iOweDue++;
        }
      }
    }
    if (myOverdue + myDueToday + iOweDue == 0) return null;
    final parts = [
      if (myOverdue > 0) '$myOverdue مستحقات متأخرة لك',
      if (myDueToday > 0) '$myDueToday مستحقات تستحق اليوم',
      if (iOweDue > 0) '$iOweDue التزامات عليك مستحقة',
    ];
    return Reminder(
      kind: ReminderKind.debtsDue,
      title: 'تنبيه الديون',
      body: parts.join(' • '),
      id: 104,
    );
  }

  static String _fmt(double v) => v.toStringAsFixed(2);
  static String _d(DateTime d) =>
      '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';

  /// CSV لكل الأطراف.
  static String toCsv(List<PartyDebt> parties, {DateTime? now}) {
    final at = now ?? DateTime.now();
    String c(Object? v) {
      var s = '${v ?? ''}';
      if (s.isNotEmpty && '=+-@'.contains(s[0]) && double.tryParse(s) == null) {
        s = "'$s";
      }
      if (s.contains(',') || s.contains('"') || s.contains('\n')) {
        s = '"${s.replaceAll('"', '""')}"';
      }
      return s;
    }

    final b = StringBuffer(
      'الجهة,الطرف,العملة,الرصيد,المتأخر,أقصى تأخر (يوم)\r\n',
    );
    for (final p in parties) {
      b.write(
        '${p.side == DebtSide.receivable ? 'لي' : 'عليّ'},${c(p.party)},${c(p.currency)},'
        '${p.balance.toStringAsFixed(2)},${p.overdueAmount(at).toStringAsFixed(2)},'
        '${p.maxOverdueDays(at)}\r\n',
      );
    }
    return b.toString();
  }

  /// نطاق معرّفات التنبيهات المجدولة للديون.
  static const int alertIdBase = 7000;
  static const int alertMax = 40;

  /// تنبيهات المواعيد القادمة: الساعة [hour] صباحاً قبل الاستحقاق بيوم وفي يومه.
  /// الأقرب أولاً وبحد أقصى [alertMax]؛ ما فات وقته يُتجاهل.
  static List<DebtAlert> upcomingAlerts(
    List<PartyDebt> parties, {
    DateTime? now,
    int hour = 9,
  }) {
    final at = now ?? DateTime.now();
    final raw = <(DateTime, String, String)>[];
    for (final p in parties) {
      for (final i in p.items) {
        if (i.remaining <= 0 || i.due == null) continue;
        final day = DateTime(i.due!.year, i.due!.month, i.due!.day);
        final amount = '${_fmt(i.remaining)} ${p.currency}'.trim();
        final recv = p.side == DebtSide.receivable;
        final who = p.party;
        final today = DateTime(day.year, day.month, day.day, hour);
        final before = today.subtract(const Duration(days: 1));
        final dueLine = recv
            ? 'يستحق اليوم لك عند $who: $amount'
            : 'يستحق اليوم عليك لـ $who: $amount';
        final soonLine = recv
            ? 'غداً يستحق لك عند $who: $amount'
            : 'غداً يستحق عليك لـ $who: $amount';
        raw.add((today, 'موعد استحقاق', dueLine));
        raw.add((before, 'استحقاق غداً', soonLine));
      }
    }
    final future = raw.where((r) => r.$1.isAfter(at)).toList()
      ..sort((a, b) => a.$1.compareTo(b.$1));
    return [
      for (var k = 0; k < future.length && k < alertMax; k++)
        DebtAlert(
          id: alertIdBase + k,
          when: future[k].$1,
          title: future[k].$2,
          body: future[k].$3,
        ),
    ];
  }
}
