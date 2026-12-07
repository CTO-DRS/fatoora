/// دين يدوي (قرض أو سلفة أو دين خارج الفواتير) ودفعاته. نموذج نقي بلا Flutter.
library;

/// اتجاه الدين: «لي» عند الغير، أو «عليّ» لغيري.
enum DebtDirection { owedToMe, iOwe }

extension DebtDirectionX on DebtDirection {
  String get storage => this == DebtDirection.owedToMe ? 'owed_to_me' : 'i_owe';
  String get label => this == DebtDirection.owedToMe ? 'لي عند' : 'عليّ لـ';
  static DebtDirection parse(String s) =>
      s == 'i_owe' ? DebtDirection.iOwe : DebtDirection.owedToMe;
}

class DebtPayment {
  const DebtPayment({
    this.id,
    required this.debtId,
    required this.amount,
    required this.dateIso,
    this.note = '',
  });
  final int? id;
  final int debtId;
  final double amount;
  final String dateIso;
  final String note;

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'debt_id': debtId,
    'amount': amount,
    'date_iso': dateIso,
    'note': note.trim(),
  };

  factory DebtPayment.fromMap(Map<String, Object?> m) => DebtPayment(
    id: m['id'] as int?,
    debtId: (m['debt_id'] as num).toInt(),
    amount: (m['amount'] as num?)?.toDouble() ?? 0,
    dateIso: '${m['date_iso'] ?? ''}',
    note: '${m['note'] ?? ''}',
  );
}

class Debt {
  Debt({
    this.id,
    required this.direction,
    required this.party,
    required this.amount,
    required this.dateIso,
    this.phone = '',
    this.currency = '',
    this.dueIso = '',
    this.note = '',
    List<DebtPayment>? payments,
  }) : payments = payments ?? <DebtPayment>[];

  final int? id;
  final DebtDirection direction;
  final String party;
  final String phone;
  final double amount;
  final String currency;
  final String dateIso;

  /// تاريخ الاستحقاق (فارغ = بلا موعد).
  final String dueIso;
  final String note;
  final List<DebtPayment> payments;

  double get paid => payments.fold(0.0, (s, p) => s + p.amount);
  double get remaining {
    final r = amount - paid;
    return r < 0.005 ? 0 : r;
  }

  bool get isSettled => remaining <= 0;

  List<String> validate() => [
    if (party.trim().isEmpty) 'اسم الطرف مطلوب',
    if (!(amount > 0) || amount.isNaN || amount.isInfinite)
      'المبلغ يجب أن يكون أكبر من صفر',
    if (amount > 1e11) 'المبلغ كبير جداً',
    if (DateTime.tryParse(dateIso) == null) 'التاريخ غير صالح',
    if (dueIso.isNotEmpty && DateTime.tryParse(dueIso) == null)
      'تاريخ الاستحقاق غير صالح',
  ];

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'direction': direction.storage,
    'party': party.trim(),
    'phone': phone.trim(),
    'amount': amount,
    'currency': currency,
    'date_iso': dateIso,
    'due_iso': dueIso,
    'note': note.trim(),
  };

  factory Debt.fromMap(Map<String, Object?> m) => Debt(
    id: m['id'] as int?,
    direction: DebtDirectionX.parse('${m['direction']}'),
    party: '${m['party'] ?? ''}',
    phone: '${m['phone'] ?? ''}',
    amount: (m['amount'] as num?)?.toDouble() ?? 0,
    currency: '${m['currency'] ?? ''}',
    dateIso: '${m['date_iso'] ?? ''}',
    dueIso: '${m['due_iso'] ?? ''}',
    note: '${m['note'] ?? ''}',
  );
}
