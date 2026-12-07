/// سند صرف: وثيقة دفع مبلغ لجهة (مورد أو مصروف). نموذج نقي بلا Flutter.
library;

import 'payment.dart';

class PaymentVoucher {
  PaymentVoucher({
    this.id,
    required this.number,
    required this.dateIso,
    required this.payeeName,
    required this.amount,
    this.currency = 'ر.س',
    this.method = PaymentMethod.cash,
    this.purpose = '',
    this.account = 'expenses',
    this.createdAtIso,
  });

  final int? id;

  /// رقم السند (PV-0001).
  final String number;
  final String dateIso;

  /// اسم المستفيد.
  final String payeeName;
  final double amount;
  final String currency;
  final PaymentMethod method;

  /// البيان: سبب الصرف.
  final String purpose;

  /// حساب الطرف المدين: 'expenses' مصروف، أو 'payable' سداد لمورد.
  final String account;
  final String? createdAtIso;

  /// أخطاء التحقق بالعربية (فارغة = السند صالح للحفظ).
  List<String> validate() => [
    if (payeeName.trim().isEmpty) 'اسم المستفيد مطلوب',
    if (!(amount > 0) || amount.isNaN || amount.isInfinite)
      'المبلغ يجب أن يكون أكبر من صفر',
    if (account != 'expenses' && account != 'payable') 'نوع الصرف غير صالح',
    if (amount > 1e11) 'المبلغ كبير جداً',
    if (DateTime.tryParse(dateIso) == null) 'التاريخ غير صالح',
  ];

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'number': number,
    'date_iso': dateIso,
    'payee_name': payeeName.trim(),
    'amount': amount,
    'currency': currency,
    'method': method.name,
    'purpose': purpose.trim(),
    'account': account,
    'created_at': createdAtIso ?? DateTime.now().toIso8601String(),
  };

  static PaymentVoucher fromMap(Map<String, Object?> m) => PaymentVoucher(
    id: m['id'] as int?,
    number: '${m['number'] ?? ''}',
    dateIso: '${m['date_iso'] ?? ''}',
    payeeName: '${m['payee_name'] ?? ''}',
    amount: (m['amount'] as num?)?.toDouble() ?? 0,
    currency: '${m['currency'] ?? 'ر.س'}',
    method: PaymentMethodX.fromName('${m['method'] ?? 'cash'}'),
    purpose: '${m['purpose'] ?? ''}',
    account: '${m['account'] ?? 'expenses'}',
    createdAtIso: m['created_at'] as String?,
  );
}
