/// محرك التقسيط: جدولة دفعات آجلة لفاتورة على عدة دفعات مؤجلة (نقي).
///
/// يقسّم إجمالي الفاتورة إلى عدد من الدفعات بأشرطة تاريخ استحقاق متباعدة
/// (افتراضياً شهرية)، ويتحمل الفارق السنت على الدفعة الأخيرة تفادياً لفقد
/// أو زيادة مئوية. لا يُخزن شيئاً — الناتج نموذج يُحفظ في جدول installments.
library;

import '../models/invoice.dart';

class Installment {
  const Installment({
    this.id,
    this.invoiceId,
    required this.sequence,
    required this.amount,
    this.dueDateIso,
    this.paid = false,
    this.paidDateIso = '',
    this.createdAtIso = '',
    this.updatedAtIso = '',
  });

  final int? id;
  final int? invoiceId;
  final int sequence;
  final double amount;
  final String? dueDateIso;
  final bool paid;
  final String paidDateIso;
  final String createdAtIso;
  final String updatedAtIso;

  Map<String, Object?> toMap({required String nowIso}) => {
    if (id != null) 'id': id,
    'invoice_id': invoiceId,
    'sequence': sequence,
    'amount': amount,
    'due_date_iso': dueDateIso,
    'paid': paid ? 1 : 0,
    'paid_date_iso': paidDateIso,
    'created_at': createdAtIso.isEmpty ? nowIso : createdAtIso,
    'updated_at': nowIso,
  };

  factory Installment.fromMap(Map<String, Object?> m) => Installment(
    id: m['id'] as int?,
    invoiceId: m['invoice_id'] as int?,
    sequence: (m['sequence'] as num?)?.toInt() ?? 0,
    amount: (m['amount'] as num?)?.toDouble() ?? 0,
    dueDateIso: m['due_date_iso'] as String?,
    paid: (m['paid'] as num?)?.toInt() == 1,
    paidDateIso: '${m['paid_date_iso'] ?? ''}',
    createdAtIso: '${m['created_at'] ?? ''}',
    updatedAtIso: '${m['updated_at'] ?? ''}',
  );

  /// هل الدفعة متأخرة عن الاستحقاق وغير مدفوعة؟
  bool isOverdue({DateTime? now}) {
    if (paid) return false;
    final due = DateTime.tryParse(dueDateIso ?? '');
    if (due == null) return false;
    final at = now ?? DateTime.now();
    return at.isAfter(due);
  }
}

class InstallmentSchedule {
  const InstallmentSchedule({
    required this.invoiceId,
    required this.installments,
    required this.totalAmount,
    required this.currency,
  });

  final int invoiceId;
  final List<Installment> installments;
  final double totalAmount;
  final String currency;

  double get totalPaid =>
      installments.where((i) => i.paid).fold(0.0, (s, i) => s + i.amount);

  double get totalRemaining => totalAmount - totalPaid;

  int get paidCount => installments.where((i) => i.paid).length;

  bool get isFullyPaid => totalRemaining <= 0.005;

  /// الدفعة المستحقة التالية (أقدم غير مدفوعة) أو null.
  Installment? get nextDue =>
      installments.where((i) => !i.paid).fold<Installment?>(null, (a, b) {
        if (a == null) return b;
        final ad = DateTime.tryParse(a.dueDateIso ?? '');
        final bd = DateTime.tryParse(b.dueDateIso ?? '');
        if (ad == null) return b;
        if (bd == null) return a;
        return bd.isBefore(ad) ? b : a;
      });
}

class InstallmentEngine {
  InstallmentEngine._();

  /// يبني جدول دفعات لفاتورة: يقسّم المبلغ على [count] دفعات متباعدة
  /// بفاصل [intervalDays] يبدأ من تاريخ الإصدار + [firstDueAfterDays].
  /// الفارق السنت يُحمَّل على الدفعة الأخيرة.
  static InstallmentSchedule build({
    required InvoiceDoc doc,
    required int count,
    int intervalDays = 30,
    int firstDueAfterDays = 30,
  }) {
    assert(count > 0);
    assert(doc.id != null);
    final total = doc.grandTotal;
    final base = total / count;
    final baseRounded = (base * 100).floorToDouble() / 100;
    final start = DateTime.tryParse(doc.dateIso) ?? DateTime.now();
    final installments = <Installment>[];
    var allocated = 0.0;
    for (var i = 1; i <= count; i++) {
      final due = start.add(
        Duration(days: firstDueAfterDays + (i - 1) * intervalDays),
      );
      double amount;
      if (i == count) {
        amount = total - allocated; // الدفعة الأخيرة تحمل الفارق.
      } else {
        amount = baseRounded;
        allocated += amount;
      }
      installments.add(
        Installment(
          invoiceId: doc.id,
          sequence: i,
          amount: amount,
          dueDateIso: due.toIso8601String(),
        ),
      );
    }
    return InstallmentSchedule(
      invoiceId: doc.id!,
      installments: installments,
      totalAmount: total,
      currency: doc.currency,
    );
  }

  /// يعلّم دفعة كمدفوعة ويعيد الجدول المحدث.
  static InstallmentSchedule markPaid(
    InstallmentSchedule schedule,
    int sequence, {
    required String paidDateIso,
  }) {
    final updated = [
      for (final i in schedule.installments)
        if (i.sequence == sequence)
          Installment(
            id: i.id,
            invoiceId: i.invoiceId,
            sequence: i.sequence,
            amount: i.amount,
            dueDateIso: i.dueDateIso,
            paid: true,
            paidDateIso: paidDateIso,
            createdAtIso: i.createdAtIso,
            updatedAtIso: i.updatedAtIso,
          )
        else
          i,
    ];
    return InstallmentSchedule(
      invoiceId: schedule.invoiceId,
      installments: updated,
      totalAmount: schedule.totalAmount,
      currency: schedule.currency,
    );
  }

  /// الدفعات المتأخرة غير المدفوعة.
  static List<Installment> overdueInstallments(
    InstallmentSchedule schedule, {
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    return schedule.installments
        .where((i) => !i.paid && i.isOverdue(now: at))
        .toList();
  }
}
