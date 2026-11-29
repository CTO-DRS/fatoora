/// نموذج الدفعة المسجلة على فاتورة (نقي دون Flutter).
///
/// الفاتورة الواحدة قد تحمل عدة دفعات بتواريخ وطرق مختلفة
/// (نقد، تحويل بنكي، شيك...)، ومجموعها يغذي المبلغ المدفوع تلقائياً.
library;

import '../utils/formatters.dart';

/// طرق السداد المدعومة.
enum PaymentMethod { cash, bankTransfer, cheque, card, other }

extension PaymentMethodX on PaymentMethod {
  /// الاسم المعروض بالعربية.
  String get label {
    switch (this) {
      case PaymentMethod.cash:
        return 'نقداً';
      case PaymentMethod.bankTransfer:
        return 'تحويل بنكي';
      case PaymentMethod.cheque:
        return 'شيك';
      case PaymentMethod.card:
        return 'شبكة/بطاقة';
      case PaymentMethod.other:
        return 'أخرى';
    }
  }

  /// مفتاح أيقونة Material تفسّره الواجهة.
  String get iconKey {
    switch (this) {
      case PaymentMethod.cash:
        return 'payments';
      case PaymentMethod.bankTransfer:
        return 'account_balance';
      case PaymentMethod.cheque:
        return 'receipt';
      case PaymentMethod.card:
        return 'credit_card';
      case PaymentMethod.other:
        return 'more_horiz';
    }
  }

  static PaymentMethod fromName(String value) {
    for (final m in PaymentMethod.values) {
      if (m.name == value) return m;
    }
    return PaymentMethod.other;
  }
}

/// دفعة واحدة مسجلة على فاتورة.
class PaymentRecord {
  PaymentRecord({
    this.id,
    required this.amount,
    required this.dateIso,
    this.method = PaymentMethod.cash,
    this.note = '',
    this.createdAtIso,
  }) : assert(amount >= 0, 'مبلغ الدفعة لا يكون سالباً'),
       reference = PaymentRecord.newId();

  static int _seq = 0;

  /// معرف فريد يستخدم كمفتاح في الواجهة (لا يُخزن في القاعدة).
  static String newId() =>
      'p${DateTime.now().microsecondsSinceEpoch}_${_seq++}';

  /// معرف قاعدة البيانات (null للدفعة الجديدة).
  final int? id;

  /// معرف مرجعي للواجهة.
  final String reference;

  /// مبلغ الدفعة.
  double amount;

  /// تاريخ الدفعة بصيغة ISO.
  String dateIso;

  PaymentMethod method;

  String note;

  String? createdAtIso;

  DateTime get date => DateTime.tryParse(dateIso) ?? DateTime.now();

  PaymentRecord clone() => PaymentRecord(
    amount: amount,
    dateIso: dateIso,
    method: method,
    note: note,
    createdAtIso: createdAtIso,
  );

  Map<String, Object?> toMap({required int invoiceId}) => {
    'invoice_id': invoiceId,
    'amount': amount,
    'date_iso': dateIso,
    'method': method.name,
    'note': note,
    'created_at': createdAtIso ?? nowIso(),
  };

  factory PaymentRecord.fromMap(Map<String, Object?> map) => PaymentRecord(
    id: map['id'] as int?,
    amount: (map['amount'] as num?)?.toDouble() ?? 0.0,
    dateIso: '${map['date_iso'] ?? ''}',
    method: PaymentMethodX.fromName('${map['method'] ?? ''}'),
    note: '${map['note'] ?? ''}',
    createdAtIso: map['created_at'] as String?,
  );

  factory PaymentRecord.fromJsonMap(Map<String, Object?> map) => PaymentRecord(
    amount: (map['amount'] as num?)?.toDouble() ?? 0.0,
    dateIso: '${map['date_iso'] ?? ''}',
    method: PaymentMethodX.fromName('${map['method'] ?? ''}'),
    note: '${map['note'] ?? ''}',
    createdAtIso: map['created_at'] as String?,
  );

  Map<String, Object?> toJson() => {
    'amount': amount,
    'date_iso': dateIso,
    'method': method.name,
    'note': note,
    'created_at': createdAtIso ?? nowIso(),
  };
}

/// أدوات حسابية على قائمة الدفعات (نقية قابلة للاختبار).
class PaymentMath {
  PaymentMath._();

  /// مجموع الدفعات الصالح (يرفض القيم غير المنتهية).
  static double total(Iterable<PaymentRecord> payments) {
    var sum = 0.0;
    for (final p in payments) {
      final v = p.amount;
      if (v.isFinite && v > 0) sum += v;
    }
    return sum;
  }

  /// آخر دفعة بالتاريخ (null إن لم توجد دفعات).
  static PaymentRecord? last(Iterable<PaymentRecord> payments) {
    PaymentRecord? latest;
    for (final p in payments) {
      final pd = p.date;
      if (latest == null || pd.isAfter(latest.date)) latest = p;
    }
    return latest;
  }

  /// توزيع الدفعات حسب الطريقة (طريقة -> مجموع).
  static Map<PaymentMethod, double> byMethod(Iterable<PaymentRecord> payments) {
    final out = <PaymentMethod, double>{};
    for (final p in payments) {
      if (p.amount.isFinite && p.amount > 0) {
        out[p.method] = (out[p.method] ?? 0) + p.amount;
      }
    }
    return out;
  }
}
