/// دفتر الأستاذ المالي: سجل حركات مترابط لكل حركة مالية مع مصدرها.
///
/// الحركات تُسجل تلقائياً عند الدفعات والمصروفات والمشتريات، وكل سجل
/// يحمل نوع المصدر ومعرفه حتى يمكن التتبع العكسي. بنية القيد المزدوج
/// (مدين/دائن) مهيأة من الآن مع منع القيود غير المتوازنة عند اعتمادها
/// مستقبلاً — حالياً كل حركة تكون مدينة أو دائنة بمفردها.
library;

/// الحسابات المعروفة في الدفتر.
class LedgerAccount {
  static const String cash = 'cash';
  static const String bank = 'bank';
  static const String receivable = 'receivable';
  static const String payable = 'payable';
  static const String sales = 'sales';
  static const String purchases = 'purchases';
  static const String inventory = 'inventory';
  static const String expenses = 'expenses';

  static String label(String account) {
    switch (account) {
      case cash:
        return 'الصندوق';
      case bank:
        return 'البنك';
      case receivable:
        return 'ذمم العملاء';
      case payable:
        return 'ذمم الموردين';
      case sales:
        return 'المبيعات';
      case purchases:
        return 'المشتريات';
      case inventory:
        return 'المخزون';
      case expenses:
        return 'المصروفات';
      default:
        return account;
    }
  }
}

/// أنواع مصادر الحركة.
class JournalSource {
  static const String payment = 'payment';
  static const String expense = 'expense';
  static const String purchase = 'purchase';
  static const String sale = 'sale';
  static const String creditNote = 'credit_note';
  static const String manual = 'manual';

  /// سندا القبض والصرف لهما نوع مستقل: معرّفاهما يتقاطعان مع معرّفات الفواتير
  /// والمصروفات، فلا يجوز أن يحذف حفظ مستند قيود سند.
  static const String receiptVoucher = 'receipt_voucher';
  static const String paymentVoucher = 'payment_voucher';
}

/// توحيد مفتاح العملة عند الفحص والتجميع.
///
/// يزيل الفراغات الطرفية ويوحّد حالة الأحرف اللاتينية (`sar` و`SAR`
/// و`Sar` كلها مفتاح واحد)، فلا تظهر العملة الواحدة كعملتين في ميزان
/// المراجعة ولا في فحص توازن الدفتر. الرموز العربية (مثل `ر.س`) لا
/// تتأثر بحالة الأحرف وتُعاد كما هي بعد تنظيف الفراغات. العملة الفارغة
/// تبقى فارغة (مفتاح «بلا عملة» المستقل).
String normalizeCurrencyKey(String currency) => currency.trim().toUpperCase();

/// حركة دفتر واحدة.
class JournalEntry {
  JournalEntry({
    this.id,
    required this.dateIso,
    required this.account,
    this.debit = 0.0,
    this.credit = 0.0,
    this.currency = '',
    this.description = '',
    this.sourceType = JournalSource.manual,
    this.sourceId,
    this.entryGroup = '',
    this.costCenterId,
  }) : assert(debit >= 0 && credit >= 0, 'القيم لا تكون سالبة');

  int? id;

  String dateIso;

  /// الحساب المتأثر (من LedgerAccount أو نص مخصص).
  String account;

  /// الطرف المدين (الذي نحصّله / نخصم من الصندوق).
  double debit;

  /// الطرف الدائن (الذي ندين به / نورد إليه).
  double credit;

  String currency;
  String description;
  String sourceType;
  int? sourceId;

  /// معرف مجموعة القيد المزدوج: أسطر الطرفين لعملية واحدة تتشاركه،
  /// فيُعرض القيد كوحدة واحدة في التقارير. القيود القديمة تُصفر.
  String entryGroup;

  /// مركز التكلفة المرتبط بالحركة (اختياري).
  int? costCenterId;

  double get amount => debit > 0 ? debit : credit;
  bool get isDebit => debit > 0;

  Map<String, Object?> toMap({required String nowIso}) => {
    'date_iso': dateIso,
    'account': account,
    'debit': debit,
    'credit': credit,
    'currency': currency.trim(),
    'description': description,
    'source_type': sourceType,
    'source_id': sourceId,
    'entry_group': entryGroup,
    'cost_center_id': costCenterId,
    'created_at': nowIso,
  };

  factory JournalEntry.fromMap(Map<String, Object?> map) => JournalEntry(
    id: map['id'] as int?,
    dateIso: '${map['date_iso'] ?? ''}',
    account: '${map['account'] ?? ''}',
    debit: (map['debit'] as num?)?.toDouble() ?? 0,
    credit: (map['credit'] as num?)?.toDouble() ?? 0,
    currency: '${map['currency'] ?? ''}',
    description: '${map['description'] ?? ''}',
    sourceType: '${map['source_type'] ?? JournalSource.manual}',
    sourceId: map['source_id'] as int?,
    entryGroup: '${map['entry_group'] ?? ''}',
    costCenterId: map['cost_center_id'] as int?,
  );
}

/// رصيد حساب مجمّع (نقية قابلة للاختبار).
class LedgerBalance {
  const LedgerBalance({
    required this.account,
    required this.debitTotal,
    required this.creditTotal,
  });

  final String account;
  final double debitTotal;
  final double creditTotal;

  /// الرصيد المدين الصافي (موجب إذا تعادلت الحسابات تجارياً).
  double get net => debitTotal - creditTotal;
}

/// تجميع الحركات إلى أرصدة لكل حساب (نقية قابلة للاختبار).
/// العملات لا تُخلط: يفصل المستدعي القوائم حسب العملة.
Map<String, LedgerBalance> buildLedgerBalances(List<JournalEntry> entries) {
  final debitTot = <String, double>{};
  final creditTot = <String, double>{};
  for (final e in entries) {
    if (e.debit > 0) {
      debitTot[e.account] = (debitTot[e.account] ?? 0) + e.debit;
    }
    if (e.credit > 0) {
      creditTot[e.account] = (creditTot[e.account] ?? 0) + e.credit;
    }
  }
  final accounts = {...debitTot.keys, ...creditTot.keys};
  return {
    for (final a in accounts)
      a: LedgerBalance(
        account: a,
        debitTotal: debitTot[a] ?? 0,
        creditTotal: creditTot[a] ?? 0,
      ),
  };
}
