/// سند قبض: وثيقة استلام مبلغ من عميل (نقد، تحويل، شيك...). نموذج نقي بلا Flutter.
library;

import 'payment.dart';

class ReceiptVoucher {
  ReceiptVoucher({
    this.id,
    required this.number,
    required this.dateIso,
    required this.payerName,
    required this.amount,
    this.currency = 'ر.س',
    this.method = PaymentMethod.cash,
    this.purpose = '',
    this.invoiceRef = '',
    this.invoiceId,
    this.createdAtIso,
  });

  final int? id;

  /// رقم السند (RV-0001).
  final String number;
  final String dateIso;

  /// اسم الدافع (العميل).
  final String payerName;
  final double amount;
  final String currency;
  final PaymentMethod method;

  /// البيان: سبب القبض.
  final String purpose;

  /// مرجع نصي اختياري لرقم فاتورة (لا يعدّل الفاتورة).
  final String invoiceRef;

  /// معرّف الفاتورة التي سُجّل عليها السند كدفعة (null = سند مستقل).
  final int? invoiceId;
  final String? createdAtIso;

  /// أخطاء التحقق بالعربية (فارغة = السند صالح للحفظ).
  List<String> validate() => [
    if (payerName.trim().isEmpty) 'اسم الدافع مطلوب',
    if (!(amount > 0) || amount.isNaN || amount.isInfinite)
      'المبلغ يجب أن يكون أكبر من صفر',
    if (amount > 1e11) 'المبلغ كبير جداً',
    if (DateTime.tryParse(dateIso) == null) 'التاريخ غير صالح',
  ];

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'number': number,
    'date_iso': dateIso,
    'payer_name': payerName.trim(),
    'amount': amount,
    'currency': currency,
    'method': method.name,
    'purpose': purpose.trim(),
    'invoice_ref': invoiceRef.trim(),
    'invoice_id': invoiceId,
    'created_at': createdAtIso ?? DateTime.now().toIso8601String(),
  };

  static ReceiptVoucher fromMap(Map<String, Object?> m) => ReceiptVoucher(
    id: m['id'] as int?,
    number: '${m['number'] ?? ''}',
    dateIso: '${m['date_iso'] ?? ''}',
    payerName: '${m['payer_name'] ?? ''}',
    amount: (m['amount'] as num?)?.toDouble() ?? 0,
    currency: '${m['currency'] ?? 'ر.س'}',
    method: PaymentMethodX.fromName('${m['method'] ?? 'cash'}'),
    purpose: '${m['purpose'] ?? ''}',
    invoiceRef: '${m['invoice_ref'] ?? ''}',
    invoiceId: (m['invoice_id'] as num?)?.toInt(),
    createdAtIso: m['created_at'] as String?,
  );
}
