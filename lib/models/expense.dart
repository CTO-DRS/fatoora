/// نموذج المصروف التجاري (نقي دون Flutter) — وحدة المصروفات الكاملة.
///
/// يدعم التصنيف التلقائي الذي يتعلم من تصحيحات المستخدم عبر جدول
/// `expense_learn` في قاعدة البيانات.
library;

/// التصنيفات الافتراضية للمصروفات (قابلة للتعديل من الإعدادات مستقبلاً).
const List<String> kExpenseCategories = <String>[
  'رواتب وأجور',
  'إيجارات',
  'كهرباء ومياه',
  'اتصالات وإنترنت',
  'نقل ومواصلات',
  'وقود',
  'صيانة',
  'قرطاسية ومستلزمات',
  'تغليف وتعبئة',
  'ضيافة',
  'دعاية وإعلان',
  'رسوم حكومية',
  'ضرائب',
  'شحن وتوصيل',
  'أخرى',
];

/// طريقة دفع المصروف (تطابق طرق السداد في الفواتير).
enum ExpenseMethod { cash, bankTransfer, cheque, card, other }

extension ExpenseMethodX on ExpenseMethod {
  String get label {
    switch (this) {
      case ExpenseMethod.cash:
        return 'نقداً';
      case ExpenseMethod.bankTransfer:
        return 'تحويل بنكي';
      case ExpenseMethod.cheque:
        return 'شيك';
      case ExpenseMethod.card:
        return 'شبكة';
      case ExpenseMethod.other:
        return 'أخرى';
    }
  }

  String get storage => name;
}

ExpenseMethod parseExpenseMethod(String value) {
  for (final m in ExpenseMethod.values) {
    if (m.name == value) return m;
  }
  return ExpenseMethod.cash;
}

/// سجل مصروف واحد.
class ExpenseRecord {
  ExpenseRecord({
    this.id,
    required this.title,
    this.category = 'أخرى',
    required this.amount,
    required this.dateIso,
    this.method = ExpenseMethod.cash,
    this.currency = '',
    this.note = '',
    this.receiptPath = '',
    this.isAiClassified = false,
    this.costCenterId,
    this.createdAtIso,
    this.updatedAtIso,
  });

  int? id;

  /// وصف المصروف (مثال: «فاتورة كهرباء شهر يناير»).
  String title;

  /// التصنيف (من القائمة الافتراضية أو نص مخصص).
  String category;

  /// المبلغ (موجب دائماً؛ الاتجاه معروف من نوع السجل).
  double amount;

  /// تاريخ المصروف ISO.
  String dateIso;

  ExpenseMethod method;

  /// العملة (فارغة = الافتراضية) — لا تُجمع عملات مختلفة دون تحويل.
  String currency;

  String note;

  /// مسار صورة الإيصال على الجهاز (اختياري).
  String receiptPath;

  /// هل تم التصنيف تلقائياً (لتمييزه في الواجهة عن اليدوي)؟
  bool isAiClassified;

  /// مركز التكلفة المرتبط بالمصروف (اختياري — فارغ = بلا مركز).
  /// يُحمل على سطر المصروف المدين في القيد الدفتري لينتقل إلى
  /// تقارير مراكز التكلفة دون أي تحويل.
  int? costCenterId;

  String? createdAtIso;
  String? updatedAtIso;

  DateTime get date => DateTime.tryParse(dateIso) ?? DateTime.now();

  bool get isEmpty => title.trim().isEmpty || amount <= 0;

  ExpenseRecord clone() => ExpenseRecord(
    id: id,
    title: title,
    category: category,
    amount: amount,
    dateIso: dateIso,
    method: method,
    currency: currency,
    note: note,
    receiptPath: receiptPath,
    isAiClassified: isAiClassified,
    costCenterId: costCenterId,
    createdAtIso: createdAtIso,
    updatedAtIso: updatedAtIso,
  );

  Map<String, Object?> toMap({required String nowIso}) => {
    'title': title.trim(),
    'category': category,
    'amount': amount,
    'date_iso': dateIso,
    'method': method.storage,
    'currency': currency.trim(),
    'note': note,
    'receipt_path': receiptPath,
    'ai_classified': isAiClassified ? 1 : 0,
    'cost_center_id': costCenterId,
    'created_at': createdAtIso ?? nowIso,
    'updated_at': nowIso,
  };

  factory ExpenseRecord.fromMap(Map<String, Object?> map) => ExpenseRecord(
    id: map['id'] as int?,
    title: '${map['title'] ?? ''}',
    category: '${map['category'] ?? 'أخرى'}',
    amount: (map['amount'] as num?)?.toDouble() ?? 0,
    dateIso: '${map['date_iso'] ?? ''}',
    method: parseExpenseMethod('${map['method'] ?? 'cash'}'),
    currency: '${map['currency'] ?? ''}',
    note: '${map['note'] ?? ''}',
    receiptPath: '${map['receipt_path'] ?? ''}',
    isAiClassified: ((map['ai_classified'] as num?)?.toInt() ?? 0) == 1,
    costCenterId: map['cost_center_id'] as int?,
    createdAtIso: map['created_at'] as String?,
    updatedAtIso: map['updated_at'] as String?,
  );
}

/// إحصاءات المصروفات لفترة (نقية قابلة للاختبار).
class ExpenseStats {
  const ExpenseStats({
    required this.total,
    required this.byCategory,
    required this.count,
  });

  /// الإجمالي (بالداخل يفترض عملة واحدة — الاستدعاء يفصل حسب العملة).
  final double total;

  /// المجموع لكل تصنيف.
  final Map<String, double> byCategory;

  final int count;

  /// أعلى تصنيف مصروف (فارغ إن لا مصروفات).
  String get topCategory {
    String? best;
    double bestV = 0;
    byCategory.forEach((k, v) {
      if (v > bestV) {
        bestV = v;
        best = k;
      }
    });
    return best ?? '';
  }
}

/// بناء إحصاءات المصروفات من قائمة سجلات (نقية قابلة للاختبار).
ExpenseStats buildExpenseStats(List<ExpenseRecord> expenses) {
  var total = 0.0;
  final byCategory = <String, double>{};
  var count = 0;
  for (final e in expenses) {
    if (e.isEmpty) continue;
    total += e.amount;
    count++;
    byCategory[e.category] = (byCategory[e.category] ?? 0) + e.amount;
  }
  return ExpenseStats(total: total, byCategory: byCategory, count: count);
}
