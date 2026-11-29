/// نموذج سجل العميل في سجل العملاء الدائم (نقي دون Flutter).
///
/// السجل يبني نفسه تلقائياً: عند حفظ أي مستند باسم عميل يُحدَّث
/// سجلُّه (الاسم بعد التطبيع هو المفتاح)، وتُحفظ بيانات التواصل
/// الإضافية التي يدخلها المستخدم يدوياً.
library;

/// سجل عميل واحد.
class CustomerRecord {
  CustomerRecord({
    this.id,
    required this.name,
    this.phone = '',
    this.address = '',
    this.note = '',
    this.taxNumber = '',
    this.preferredCurrency = '',
    this.creditDays = 0,
    this.defaultVat = 0,
    this.createdAtIso,
    this.updatedAtIso,
  });

  /// معرف قاعدة البيانات (null قبل أول حفظ).
  int? id;

  /// الاسم المعروض (يُحفظ مقصوصاً).
  String name;

  String phone;

  String address;

  String note;

  /// الرقم الضريبي للعميل (للفواتير الضريبية).
  String taxNumber;

  /// العملة المفضلة للتعامل (رمز نصي، فارغ = الافتراضية العامة).
  String preferredCurrency;

  /// أيام السماح في السداد (0 = الافتراضي 30 يوماً).
  int creditDays;

  /// نسبة الضريبة الافتراضية لهذا العميل (0 = الافتراضية العامة).
  double defaultVat;

  String? createdAtIso;
  String? updatedAtIso;

  /// الحرف الأول لصورة العميل الرمزية في الواجهة.
  String get initial {
    final t = name.trim();
    if (t.isEmpty) return '؟';
    final first = t.runes.first;
    return String.fromCharCode(first).toUpperCase();
  }

  bool get hasContactInfo =>
      phone.trim().isNotEmpty || address.trim().isNotEmpty;

  Map<String, Object?> toMap({required String nowIso}) => {
    'name': name.trim(),
    'phone': phone,
    'address': address,
    'note': note,
    'tax_number': taxNumber,
    'preferred_currency': preferredCurrency,
    'credit_days': creditDays,
    'default_vat': defaultVat,
    'created_at': createdAtIso ?? nowIso,
    'updated_at': nowIso,
  };

  factory CustomerRecord.fromMap(Map<String, Object?> map) => CustomerRecord(
    id: map['id'] as int?,
    name: '${map['name'] ?? ''}',
    phone: '${map['phone'] ?? ''}',
    address: '${map['address'] ?? ''}',
    note: '${map['note'] ?? ''}',
    taxNumber: '${map['tax_number'] ?? ''}',
    preferredCurrency: '${map['preferred_currency'] ?? ''}',
    creditDays: (map['credit_days'] as num?)?.toInt() ?? 0,
    defaultVat: (map['default_vat'] as num?)?.toDouble() ?? 0,
    createdAtIso: map['created_at'] as String?,
    updatedAtIso: map['updated_at'] as String?,
  );

  /// نسخة للعرض المجمّع: سجل + إحصاءاته المحسوبة من المستندات.
  CustomerStats stats({
    required int docsCount,
    required double totalBilled,
    required double totalPaid,
    required String lastActivityIso,
    required List<String> currencies,
  }) => CustomerStats(
    customer: this,
    docsCount: docsCount,
    totalBilled: totalBilled,
    totalPaid: totalPaid,
    lastActivityIso: lastActivityIso,
    currencies: currencies,
  );
}

/// إحصاءات عميل مجمّعة من مستنداته (نقية قابلة للاختبار).
class CustomerStats {
  const CustomerStats({
    required this.customer,
    required this.docsCount,
    required this.totalBilled,
    required this.totalPaid,
    required this.lastActivityIso,
    required this.currencies,
  });

  final CustomerRecord customer;
  final int docsCount;
  final double totalBilled;
  final double totalPaid;
  final String lastActivityIso;

  /// العملات التي تعامل بها العميل (رموز نصية).
  final List<String> currencies;

  double get outstanding =>
      totalBilled > totalPaid ? totalBilled - totalPaid : 0.0;

  /// نسبة السداد 0..1.
  double get paymentRate =>
      totalBilled <= 0 ? 1 : (totalPaid / totalBilled).clamp(0, 1);

  DateTime get lastActivity =>
      DateTime.tryParse(lastActivityIso) ?? DateTime(1970);
}
