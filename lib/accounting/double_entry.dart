/// محرك القيود المزدوجة المتوازنة: كل عملية مالية تُبنى كقيد متوازن
/// (مجموع المدين = مجموع الدائن داخل العملة الواحدة) قبل كتابته في الدفتر.
///
/// المحرك نقّي وقابل للاختبار: لا يلمس قاعدة البيانات ولا الواجهات.
/// القيود غير المتوازنة **ترفض بناءً** ولا تُسوّى صمتاً أبداً.
///
/// قواعد الترحيل المعتمدة (المحاسبة القياسية):
/// - بيع: مدين ذمم العملاء (بالإجمالي الكامل) — دائن المبيعات (بالصافي)
///   ودائن ضريبة المخرجات (بالضريبة). التحصيل اللاحق يسجل قيد تحصيل
///   مستقلاً (مدين صندوق/بنك — دائن ذمم) فلا يتكرر المبلغ أبداً.
/// - إشعار دائن: عكس البيع (مدين عوائد المبيعات + مدين الضريبة — دائن
///   الذمم أو الصندوق إذا رُدّ نقداً).
/// - شراء: مدين المخزون (بالصافي) وضريبة المدخلات — دائن الصندوق/الذمم.
/// - مصروف: مدين حساب المصروف — دائن الصندوق/البنك.
library;

import '../models/journal.dart';

/// نصف سنت للتسامح في فحص التوازن ومقارنة المبالغ.
const double kBalancedEpsilon = 0.005;

/// سطر واحد في مسودة قيد مزدوج.
class JournalLine {
  const JournalLine({
    required this.account,
    this.debit = 0.0,
    this.credit = 0.0,
    this.costCenterId,
    this.description = '',
  }) : assert(debit >= 0 && credit >= 0, 'القيم لا تكون سالبة');

  final String account;
  final double debit;
  final double credit;
  final int? costCenterId;
  final String description;

  bool get hasAmount => debit > kBalancedEpsilon || credit > kBalancedEpsilon;
  bool get isTwoSided => debit > kBalancedEpsilon && credit > kBalancedEpsilon;
}

/// نتيجة بناء القيد: إما قيد متوازن جاهز أو أخطاء عربية صريحة.
class EntryBuildResult {
  const EntryBuildResult({this.entry, this.errors = const []});

  /// القيد المتبادل الجاهز — null عند وجود أخطاء.
  final BalancedEntry? entry;

  /// الأخطاء المانعة للبناء (فارغة عند النجاح).
  final List<String> errors;

  bool get ok => entry != null && errors.isEmpty;
}

/// قيد مزدوج متوازن جاهز للكتابة.
class BalancedEntry {
  const BalancedEntry({
    required this.dateIso,
    required this.currency,
    required this.sourceType,
    required this.sourceId,
    required this.entryGroup,
    required this.description,
    required this.lines,
  });

  final String dateIso;
  final String currency;
  final String sourceType;
  final int? sourceId;

  /// معرف المجموعة المستقر: `source_sourceId` — إعادة الحفظ تحل محل
  /// الأسطر نفسها بلا تكرار ولا بقايا.
  final String entryGroup;
  final String description;
  final List<JournalLine> lines;

  /// مجموع المدين.
  double get debitTotal => lines.fold(0.0, (s, l) => s + l.debit);

  /// مجموع الدائن.
  double get creditTotal => lines.fold(0.0, (s, l) => s + l.credit);

  /// هل القيد متوازن فعلاً؟ (فحص مستقل عن مرحلة البناء).
  bool get isBalanced => (debitTotal - creditTotal).abs() <= kBalancedEpsilon;

  /// تحويل القيد إلى حركات دفتر جاهزة للإدخال — كل سطر يحمل المجموعة
  /// نفسها والعملة نفسها، والأسطر ذات المبلغ الصفر تُسقط.
  List<JournalEntry> flatten() {
    return [
      for (final l in lines)
        if (l.hasAmount)
          JournalEntry(
            dateIso: dateIso,
            account: l.account,
            debit: l.debit,
            credit: l.credit,
            currency: currency.trim(),
            description: l.description.isEmpty ? description : l.description,
            sourceType: sourceType,
            sourceId: sourceId,
            entryGroup: entryGroup,
            costCenterId: l.costCenterId,
          ),
    ];
  }
}

/// بناء قيد متوازن من أسطر خام مع تحقق كامل قبل القبول.
EntryBuildResult buildBalancedEntry({
  required String dateIso,
  required String currency,
  required String sourceType,
  int? sourceId,
  String? entryGroup,
  String description = '',
  required List<JournalLine> lines,
}) {
  final errors = <String>[];
  final group =
      entryGroup ??
      (sourceId == null ? sourceType : '${sourceType}_${sourceId}');

  if (lines.isEmpty) {
    errors.add('لا يمكن كتابة قيد بأسطر فارغة');
  }
  for (final l in lines) {
    if (l.isTwoSided) {
      errors.add(
        'السطر ${ChartLabel.of(l.account)} لا يجمع مديناً ودائناً معاً',
      );
    }
    if (l.debit < 0 || l.credit < 0) {
      errors.add('قيم القيد لا تكون سالبة');
    }
  }
  if (lines.any((l) => l.hasAmount)) {
    // يفحص التوازن فقط عندما يوجد مبلغ فعلاً — قيد أصفار مرفوض أعلاه.
  }

  final debitTotal = lines.fold(0.0, (s, l) => s + l.debit);
  final creditTotal = lines.fold(0.0, (s, l) => s + l.credit);
  final diff = debitTotal - creditTotal;
  if (lines.isNotEmpty && debitTotal <= kBalancedEpsilon) {
    errors.add('مجموع المدين صفر — لا يوجد قيد فعل');
  }
  if (lines.isNotEmpty && diff.abs() > kBalancedEpsilon) {
    errors.add(
      'القيد غير متوازن: المدين ${debitTotal.toStringAsFixed(2)} '
      'والدائن ${creditTotal.toStringAsFixed(2)} '
      '(الفرق ${diff.abs().toStringAsFixed(2)})',
    );
  }
  if (currency.trim().isEmpty) {
    // العملة الفارغة مسموح تاريخياً (مستندات قديمة) — ليست خطأ.
  }

  if (errors.isNotEmpty) return EntryBuildResult(errors: errors);
  return EntryBuildResult(
    entry: BalancedEntry(
      dateIso: dateIso,
      currency: currency.trim(),
      sourceType: sourceType,
      sourceId: sourceId,
      entryGroup: group,
      description: description,
      lines: lines.where((l) => l.hasAmount).toList(),
    ),
  );
}

/// أسماء عرض للحسابات داخل رسائل الأخطاء (تفادي تبعية دائرية مع الدليل).
class ChartLabel {
  ChartLabel._();

  static const Map<String, String> _labels = {
    'cash': 'الصندوق',
    'bank': 'البنك',
    'receivable': 'ذمم العملاء',
    'payable': 'ذمم الموردين',
    'sales': 'المبيعات',
    'purchases': 'المشتريات',
    'inventory': 'المخزون',
    'expenses': 'المصروفات',
    'vat_receivable': 'ضريبة المدخلات',
    'vat_payable': 'ضريبة المخرجات',
    'sales_returns': 'عوائد المبيعات',
    'capital': 'رأس المال',
    'retained_earnings': 'الأرباح المحتجزة',
    'owner_draws': 'المسحوبات الشخصية',
    'other_revenue': 'إيرادات أخرى',
    'other_expense': 'مصروفات أخرى',
    'cogs': 'تكلفة المبيعات',
    'salaries': 'الرواتب والأجور',
    'rent': 'الإيجارات',
    'utilities': 'الكهرباء والمياه',
    'transport': 'النقل والشحن',
    'marketing': 'التسويق والإعلان',
    'bank_fees': 'مصاريف بنكية',
    'depreciation_expense': 'مصروف الإهلاك',
    'loans': 'القروض والسلف',
    'accrued_expenses': 'مصروفات مستحقة',
    'prepaid': 'مصروفات مقدمة',
    'fixed_assets': 'الأصول الثابتة',
    'accum_depreciation': 'مجمع الإهلاك',
  };

  static String of(String key) => _labels[key] ?? key;
}

/// خطط الترحيل القياسية — تولّد أسطر القيد لكل نوع عملية.
class PostingPlans {
  PostingPlans._();

  /// قيد البيع: مدين الذمم بالإجمالي — دائن المبيعات بالصافي والضريبة.
  ///
  /// [paidAmount] لا يدخل القيد إطلاقاً: التحصيل قيد مستقل، وهذا ما يمنع
  /// الاحتساب المزدوج للنقدية والذمم معاً.
  static EntryBuildResult planSale({
    required String dateIso,
    required String currency,
    required int? sourceId,
    required double netTotal,
    required double vatAmount,
    required double grandTotal,
    double costOfGoods = 0,
    String description = '',
  }) {
    final errors = <String>[];
    if (grandTotal < 0 ||
        netTotal < 0 ||
        vatAmount < 0 ||
        !costOfGoods.isFinite ||
        costOfGoods < 0) {
      errors.add('قيم البيع لا تكون سالبة');
    }
    if ((netTotal + vatAmount - grandTotal).abs() > kBalancedEpsilon) {
      errors.add('الإجماليات غير متسقة: الصافي + الضريبة لا يساوي الإجمالي');
    }
    if (grandTotal <= kBalancedEpsilon) {
      errors.add('إجمالي البيع صفر — لا قيد');
    }
    if (errors.isNotEmpty) return EntryBuildResult(errors: errors);

    final lines = <JournalLine>[
      JournalLine(
        account: 'receivable',
        debit: grandTotal,
        description: description.isEmpty ? 'ذمم العميل' : description,
      ),
      JournalLine(
        account: 'sales',
        credit: netTotal,
        description: 'إيراد مبيعات',
      ),
      if (vatAmount > kBalancedEpsilon)
        JournalLine(
          account: 'vat_payable',
          credit: vatAmount,
          description: 'ضريبة القيمة المضافة على البيع',
        ),
      if (costOfGoods > kBalancedEpsilon) ...[
        JournalLine(
          account: 'cogs',
          debit: costOfGoods,
          description: 'تكلفة البضاعة المباعة',
        ),
        JournalLine(
          account: 'inventory',
          credit: costOfGoods,
          description: 'إخراج تكلفة البضاعة من المخزون',
        ),
      ],
    ];
    return buildBalancedEntry(
      dateIso: dateIso,
      currency: currency,
      sourceType: JournalSource.sale,
      sourceId: sourceId,
      description: description,
      lines: lines,
    );
  }

  /// قيد التحصيل: مدين الصندوق أو البنك — دائن ذمم العملاء.
  static EntryBuildResult planPayment({
    required String dateIso,
    required String currency,
    required int? sourceId,
    required double amount,
    required bool isBank,
    String description = '',
  }) {
    final errors = <String>[];
    if (amount <= kBalancedEpsilon) {
      errors.add('مبلغ التحصيل يجب أن يكون أكبر من صفر');
    }
    if (amount < 0) errors.add('مبلغ التحصيل لا يكون سالباً');
    if (errors.isNotEmpty) return EntryBuildResult(errors: errors);

    return buildBalancedEntry(
      dateIso: dateIso,
      currency: currency,
      sourceType: JournalSource.payment,
      sourceId: sourceId,
      description: description,
      lines: [
        JournalLine(
          account: isBank ? 'bank' : 'cash',
          debit: amount,
          description: description.isEmpty ? 'تحصيل' : description,
        ),
        JournalLine(
          account: 'receivable',
          credit: amount,
          description: 'خفض ذمم العميل',
        ),
      ],
    );
  }

  /// قيد سند القبض: مدين الصندوق أو البنك — دائن ذمم العملاء (نوع مصدر مستقل).
  static EntryBuildResult planReceiptVoucher({
    required String dateIso,
    required String currency,
    required int? sourceId,
    required double amount,
    required bool isBank,
    String description = '',
  }) {
    if (!(amount > kBalancedEpsilon)) {
      return EntryBuildResult(errors: ['مبلغ السند يجب أن يكون أكبر من صفر']);
    }
    return buildBalancedEntry(
      dateIso: dateIso,
      currency: currency,
      sourceType: JournalSource.receiptVoucher,
      sourceId: sourceId,
      description: description,
      lines: [
        JournalLine(
          account: isBank ? 'bank' : 'cash',
          debit: amount,
          description: description.isEmpty ? 'سند قبض' : description,
        ),
        JournalLine(
          account: 'receivable',
          credit: amount,
          description: 'خفض ذمم العميل',
        ),
      ],
    );
  }

  /// قيد سند الصرف: مدين المصروفات أو ذمم الموردين — دائن الصندوق أو البنك.
  static EntryBuildResult planPaymentVoucher({
    required String dateIso,
    required String currency,
    required int? sourceId,
    required double amount,
    required bool isBank,
    String debitAccount = 'expenses',
    String description = '',
  }) {
    if (!(amount > kBalancedEpsilon)) {
      return EntryBuildResult(errors: ['مبلغ السند يجب أن يكون أكبر من صفر']);
    }
    if (debitAccount != 'expenses' && debitAccount != 'payable') {
      return EntryBuildResult(errors: ['حساب الصرف غير صالح']);
    }
    return buildBalancedEntry(
      dateIso: dateIso,
      currency: currency,
      sourceType: JournalSource.paymentVoucher,
      sourceId: sourceId,
      description: description,
      lines: [
        JournalLine(
          account: debitAccount,
          debit: amount,
          description: description.isEmpty ? 'سند صرف' : description,
        ),
        JournalLine(
          account: isBank ? 'bank' : 'cash',
          credit: amount,
          description: 'صرف بموجب سند',
        ),
      ],
    );
  }

  /// قيد الشراء: مدين المخزون بالصافي وضريبة المدخلات — دائن الصندوق
  /// أو البنك بالمدفوع وذمم الموردين بالمتبقي. متوازن دائماً: الصافي +
  /// الضريبة = المدفوع + المتبقي.
  ///
  /// [isBank] (المرحلة 1 — R12): المشتريات المدفوعة بنك تقيد الدفع على
  /// حساب البنك بدلاً من الصندوق — كانت تُقيَّد نقداً دائماً.
  static EntryBuildResult planPurchase({
    required String dateIso,
    required String currency,
    required int? sourceId,
    required double subtotal,
    required double vatAmount,
    required double total,
    required double paidAmount,
    bool isBank = false,
    String description = '',
  }) {
    final errors = <String>[];
    if (total < 0 || subtotal < 0 || vatAmount < 0 || paidAmount < 0) {
      errors.add('قيم الشراء لا تكون سالبة');
    }
    if ((subtotal + vatAmount - total).abs() > kBalancedEpsilon) {
      errors.add(
        'إجماليات الشراء غير متسقة: الصافي + الضريبة لا يساوي الإجمالي',
      );
    }
    if (paidAmount > total + kBalancedEpsilon) {
      errors.add('المدفوع أكبر من الإجمالي');
    }
    if (total <= kBalancedEpsilon) {
      errors.add('إجمالي الشراء صفر — لا قيد');
    }
    if (errors.isNotEmpty) return EntryBuildResult(errors: errors);

    final due = total - paidAmount;
    final lines = <JournalLine>[
      JournalLine(
        account: 'inventory',
        debit: subtotal,
        description: description.isEmpty ? 'مشتريات' : description,
      ),
      if (vatAmount > kBalancedEpsilon)
        JournalLine(
          account: 'vat_receivable',
          debit: vatAmount,
          description: 'ضريبة المدخلات على الشراء',
        ),
      if (paidAmount > kBalancedEpsilon)
        JournalLine(
          account: isBank ? 'bank' : 'cash',
          credit: paidAmount,
          description: isBank ? 'دفع للمورد بنكياً' : 'دفع للمورد نقداً',
        ),
      if (due > kBalancedEpsilon)
        JournalLine(account: 'payable', credit: due, description: 'ذمم المورد'),
    ];
    return buildBalancedEntry(
      dateIso: dateIso,
      currency: currency,
      sourceType: JournalSource.purchase,
      sourceId: sourceId,
      description: description,
      lines: lines,
    );
  }

  /// قيد المصروف: مدين حساب المصروف — دائن الصندوق أو البنك.
  /// (الإصلاح الجذري 2.2.0: الكود القديم كان يعكس الطرفين).
  /// [costCenterId] اختياري: يُحمّل على سطر المصروف المدين فقط —
  /// مركز التكلفة يصف «ماذا صُرِف عليه» لا «من أين صُرِف».
  static EntryBuildResult planExpense({
    required String dateIso,
    required String currency,
    required int? sourceId,
    required double amount,
    required bool isBank,
    String expenseAccount = 'expenses',
    String description = '',
    int? costCenterId,
  }) {
    final errors = <String>[];
    if (amount < 0) errors.add('مبلغ المصروف لا يكون سالباً');
    if (amount <= kBalancedEpsilon) {
      errors.add('مبلغ المصروف صفر — لا قيد');
    }
    if (errors.isNotEmpty) return EntryBuildResult(errors: errors);

    return buildBalancedEntry(
      dateIso: dateIso,
      currency: currency,
      sourceType: JournalSource.expense,
      sourceId: sourceId,
      description: description,
      lines: [
        JournalLine(
          account: expenseAccount,
          debit: amount,
          description: description.isEmpty ? 'مصروف' : description,
          costCenterId: costCenterId,
        ),
        JournalLine(
          account: isBank ? 'bank' : 'cash',
          credit: amount,
          description: 'صرف نقداً',
        ),
      ],
    );
  }

  /// قيد إشعار الدائن: عكس البيع — مدين عوائد المبيعات وضريبة المخرجات
  /// (تنخفض) — دائن الصندوق أو البنك للمبلغ المُردّ وذمم العملاء للمتبقي.
  /// [isBank] (المرحلة 1 — R12): الرد البنكي يقيد على البنك بدلاً من
  /// الصندوق دائماً.
  static EntryBuildResult planCreditNote({
    required String dateIso,
    required String currency,
    required int? sourceId,
    required double netTotal,
    required double vatAmount,
    required double grandTotal,
    required double refundedAmount,
    bool isBank = false,
    double returnedCost = 0,
    String description = '',
  }) {
    final errors = <String>[];
    if (grandTotal < 0 ||
        netTotal < 0 ||
        vatAmount < 0 ||
        refundedAmount < 0 ||
        !returnedCost.isFinite ||
        returnedCost < 0) {
      errors.add('قيم الإشعار لا تكون سالبة');
    }
    if ((netTotal + vatAmount - grandTotal).abs() > kBalancedEpsilon) {
      errors.add('إجماليات الإشعار غير متسقة');
    }
    if (refundedAmount > grandTotal + kBalancedEpsilon) {
      errors.add('المبلغ المردود أكبر من إجمالي الإشعار');
    }
    if (grandTotal <= kBalancedEpsilon) {
      errors.add('إجمالي الإشعار صفر — لا قيد');
    }
    if (errors.isNotEmpty) return EntryBuildResult(errors: errors);

    final onCredit = grandTotal - refundedAmount;
    final lines = <JournalLine>[
      JournalLine(
        account: 'sales_returns',
        debit: netTotal,
        description: 'عوائد مبيعات',
      ),
      if (vatAmount > kBalancedEpsilon)
        JournalLine(
          account: 'vat_payable',
          debit: vatAmount,
          description: 'خفض ضريبة المخرجات',
        ),
      if (refundedAmount > kBalancedEpsilon)
        JournalLine(
          account: isBank ? 'bank' : 'cash',
          credit: refundedAmount,
          description: isBank ? 'رد بنكي للعميل' : 'رد نقدي للعميل',
        ),
      if (onCredit > kBalancedEpsilon)
        JournalLine(
          account: 'receivable',
          credit: onCredit,
          description: 'خفض ذمم العميل بالإشعار',
        ),
      if (returnedCost > kBalancedEpsilon) ...[
        JournalLine(
          account: 'inventory',
          debit: returnedCost,
          description: 'إعادة تكلفة البضاعة المرتجعة للمخزون',
        ),
        JournalLine(
          account: 'cogs',
          credit: returnedCost,
          description: 'عكس تكلفة البضاعة المرتجعة',
        ),
      ],
    ];
    return buildBalancedEntry(
      dateIso: dateIso,
      currency: currency,
      sourceType: JournalSource.creditNote,
      sourceId: sourceId,
      description: description,
      lines: lines,
    );
  }

  /// قيد إشعار المدين: يزيد دين العميل — بنية البيع نفسها.
  static EntryBuildResult planDebitNote({
    required String dateIso,
    required String currency,
    required int? sourceId,
    required double netTotal,
    required double vatAmount,
    required double grandTotal,
    String description = '',
  }) => planSale(
    dateIso: dateIso,
    currency: currency,
    sourceId: sourceId,
    netTotal: netTotal,
    vatAmount: vatAmount,
    grandTotal: grandTotal,
    description: description,
  );
}
