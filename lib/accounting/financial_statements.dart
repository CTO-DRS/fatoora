/// القوائم المالية: قائمة الدخل والميزانية العمومية من حركات الدفتر.
///
/// القواعد الذهبية المحفوظة من ميزان المراجعة:
/// - **العملات لا تُخلط**: كل قائمة مرتبطة بعملة واحدة، والفحص داخلها.
/// - الحساب غير المصنّف لا يُخمَّن — يظهر في قسم مستقل «غير مصنّف».
/// - الميزانية لا توازن صمتاً: الفرق يُعرض بصراحة إن وجد.
///
/// تعريف النتيجة: الإيرادات (بعد عوائد المبيعات) − المصروفات = صافي
/// الربح. والميزانية: الأصول = الالتزامات + حقوق الملكية + ناتج الفترة.
library;

import '../models/journal.dart';
import 'chart_of_accounts.dart';

/// سطر قائمة: حساب + قيمته باتجاه طبيعته + هل هو حساب مقابل (يطرح).
class StatementLine {
  const StatementLine({
    required this.account,
    required this.label,
    required this.amount,
    required this.debitTotal,
    required this.creditTotal,
    this.isContra = false,
  });

  final String account;
  final String label;

  /// القيمة باتجاه طبيعته: موجب طبيعي، سالب يعني عكس الاتجاه
  /// (عوائد أكبر من المبيعات مثلاً) — يُعرض كما هو بلا إخفاء.
  final double amount;

  final double debitTotal;
  final double creditTotal;

  /// حساب مقابل للقسم: يطرح من المجموع (عوائد المبيعات من الإيراد،
  /// مجمع الإهلاك من الأصول، المسحوبات من حقوق الملكية).
  final bool isContra;

  /// القيمة الموقعة للمجاميع: المقابل يطرح، والطبيعي يجمع.
  double get signed => isContra ? -amount : amount;
}

/// قائمة الدخل لعملة واحدة وفترة.
class IncomeStatement {
  const IncomeStatement({
    required this.currency,
    required this.revenueLines,
    required this.expenseLines,
    required this.unclassified,
    required this.unclassifiedTotal,
    required this.entriesCount,
  });

  final String currency;
  final List<StatementLine> revenueLines;
  final List<StatementLine> expenseLines;

  /// حسابات دفتر لا تصنيف لها في الدليل — لا تخمين ولا إخفاء.
  final List<StatementLine> unclassified;
  final double unclassifiedTotal;
  final int entriesCount;

  double get totalRevenue => revenueLines.fold(0.0, (s, l) => s + l.signed);
  double get totalExpenses => expenseLines.fold(0.0, (s, l) => s + l.signed);

  /// صافي الربح: موجب = ربح، سالب = خسارة، صفر = تعادل.
  double get netProfit => totalRevenue - totalExpenses;

  /// هل هناك حسابات غير مصنفة؟ (عرضها شرط للثقة في القائمة).
  bool get hasUnclassified => unclassified.isNotEmpty;

  /// هل القائمة مبنية على حركات فعلاً؟
  bool get isEmpty =>
      revenueLines.isEmpty &&
      expenseLines.isEmpty &&
      unclassified.isEmpty;
}

/// الميزانية العمومية لعملة واحدة حتى تاريخ.
class BalanceSheet {
  const BalanceSheet({
    required this.currency,
    required this.assetLines,
    required this.liabilityLines,
    required this.equityLines,
    required this.unclassified,
    required this.unclassifiedTotal,
    required this.netIncomeToDate,
    required this.hasActivityToDate,
  });

  final String currency;
  final List<StatementLine> assetLines;
  final List<StatementLine> liabilityLines;
  final List<StatementLine> equityLines;
  final List<StatementLine> unclassified;
  final double unclassifiedTotal;

  /// ناتج الفترة من بداية الحركات حتى التاريخ (الربح أو الخسارة).
  final double netIncomeToDate;

  /// هل وقعت أي حركات حتى التاريخ؟ (لفصل «لا بيانات» عن «متوازن صفر»).
  final bool hasActivityToDate;

  double get totalAssets => assetLines.fold(0.0, (s, l) => s + l.signed);
  double get totalLiabilities =>
      liabilityLines.fold(0.0, (s, l) => s + l.signed);
  double get totalEquityAccounts =>
      equityLines.fold(0.0, (s, l) => s + l.signed);

  /// إجمالي حقوق الملكية كما تظهر في الميزانية: الحسابات + ناتج الفترة.
  double get totalEquity => totalEquityAccounts + netIncomeToDate;

  /// الطرف الائتماني الكامل.
  double get totalLiabilitiesAndEquity =>
      totalLiabilities + totalEquity;

  /// فرق التوازن: الأصول − (الالتزامات + حقوق الملكية + ناتج الفترة).
  /// صفر يعني متوازناً؛ أي فرق يُعرض بصراحة ولا يُسوّى صمتاً.
  double get balanceDifference =>
      totalAssets - totalLiabilitiesAndEquity;

  bool get isBalanced => balanceDifference.abs() <= 0.005;

  bool get hasUnclassified => unclassified.isNotEmpty;

  bool get isEmpty =>
      assetLines.isEmpty &&
      liabilityLines.isEmpty &&
      equityLines.isEmpty &&
      unclassified.isEmpty &&
      !hasActivityToDate;
}

/// تجميع أرصدة الحسابات من الحركات (بلا فلترة نوع — تُستخدم للقوائم).
///
/// يرجع لكل مفتاح حساب: مجموع المدين ومجموع الدائن داخل العملة المطلوبة
/// وبعد فلترة التاريخ. هذا هو الأساس الوحيد لبناء القوائم.
Map<String, ({double debit, double credit})> accountTotals(
  List<JournalEntry> entries, {
  required String currency,
  String? fromIso,
  String? toIso,
}) {
  final out = <String, ({double debit, double credit})>{};
  final cur = currency.trim();
  for (final e in entries) {
    if (e.currency.trim() != cur) continue;
    if (fromIso != null && fromIso.isNotEmpty) {
      if (e.dateIso.compareTo(fromIso) < 0) continue;
    }
    if (toIso != null && toIso.isNotEmpty) {
      if (e.dateIso.compareTo(toIso) > 0) continue;
    }
    final t = out[e.account] ?? (debit: 0.0, credit: 0.0);
    out[e.account] = (
      debit: t.debit + e.debit,
      credit: t.credit + e.credit,
    );
  }
  return out;
}

/// تحويل المجاميع إلى سطر قائمة مع تحديد المقابل وفق وجهة القسم.
///
/// [expectedSide] وجهة القسم الطبيعية: الإيراد دائن، والمصروف مدين،
/// والأصول مدينة، والالتزامات وحقوق الملكية دائنة — أي حساب وجهته
/// مخالفة يُعلَّم مقابلاً (يطرح من المجموع).
StatementLine? _toLine(
  String account,
  ({double debit, double credit}) t, {
  required AccountNormalSide expectedSide,
}) {
  final node = ChartOfAccountsCatalog.byKey(account);
  final side = node?.normalSide ?? expectedSide;
  final amount = side == AccountNormalSide.debit
      ? t.debit - t.credit
      : t.credit - t.debit;
  if (amount.abs() <= 0.005) return null;
  return StatementLine(
    account: account,
    label: node?.nameAr ?? account,
    amount: amount,
    debitTotal: t.debit,
    creditTotal: t.credit,
    isContra: side != expectedSide,
  );
}

/// بناء قائمة الدخل لعملة واحدة.
IncomeStatement buildIncomeStatement(
  List<JournalEntry> entries, {
  required String currency,
  String? fromIso,
  String? toIso,
}) {
  final totals = accountTotals(
    entries,
    currency: currency,
    fromIso: fromIso,
    toIso: toIso,
  );

  var count = 0;
  for (final e in entries) {
    if (e.currency.trim() != currency.trim()) continue;
    if (fromIso != null && fromIso.isNotEmpty) {
      if (e.dateIso.compareTo(fromIso) < 0) continue;
    }
    if (toIso != null && toIso.isNotEmpty) {
      if (e.dateIso.compareTo(toIso) > 0) continue;
    }
    count++;
  }

  final revenues = <StatementLine>[];
  final expenses = <StatementLine>[];
  final unknown = <StatementLine>[];

  final keys = totals.keys.toList()..sort();
  for (final k in keys) {
    final node = ChartOfAccountsCatalog.byKey(k);
    // وجهة القسم الطبيعية: الإيراد دائن والمصروف مدين — الحساب المقابل
    // (وجهته مخالفة) يُعلَّم بذلك ليطرح من المجموع.
    final expectedSide = node == null || node.type == AccountType.revenue
        ? AccountNormalSide.credit
        : AccountNormalSide.debit;
    final line = _toLine(k, totals[k]!, expectedSide: expectedSide);
    if (line == null) continue;
    if (node == null) {
      unknown.add(line);
      continue;
    }
    switch (node.type) {
      case AccountType.revenue:
        revenues.add(line);
      case AccountType.expense:
        expenses.add(line);
      case AccountType.asset:
      case AccountType.liability:
      case AccountType.equity:
        // حسابات الميزانية لا تدخل قائمة الدخل.
        break;
    }
  }
  return IncomeStatement(
    currency: currency.trim(),
    revenueLines: revenues,
    expenseLines: expenses,
    unclassified: unknown,
    unclassifiedTotal: unknown.fold(0.0, (s, l) => s + l.amount),
    entriesCount: count,
  );
}

/// بناء الميزانية العمومية لعملة واحدة حتى تاريخ [toIso].
///
/// [allEntriesForCurrency] تُمرَّك كامل حركات العملة (بلا فلترة فترة)
/// لحساب ناتج الفترة المتراكم، ثم تُقسّم داخلياً.
BalanceSheet buildBalanceSheet(
  List<JournalEntry> allEntries, {
  required String currency,
  String? toIso,
}) {
  final cur = currency.trim();

  // ناتج الفترة المتراكم حتى التاريخ: إيرادات − مصروفات على كل الحركات.
  final income = buildIncomeStatement(
    allEntries,
    currency: cur,
    toIso: toIso,
  );
  final netIncome = income.netProfit;
  final hasActivity = income.entriesCount > 0;

  final totals = accountTotals(allEntries, currency: cur, toIso: toIso);
  final assets = <StatementLine>[];
  final liabilities = <StatementLine>[];
  final equity = <StatementLine>[];
  final unknown = <StatementLine>[];

  final keys = totals.keys.toList()..sort();
  for (final k in keys) {
    final node = ChartOfAccountsCatalog.byKey(k);
    if (node == null) {
      final line = _toLine(
        k,
        totals[k]!,
        expectedSide: AccountNormalSide.debit,
      );
      if (line != null) unknown.add(line);
      continue;
    }
    final line = switch (node.type) {
      AccountType.asset => _toLine(
        k,
        totals[k]!,
        expectedSide: AccountNormalSide.debit,
      ),
      AccountType.liability ||
      AccountType.equity => _toLine(
        k,
        totals[k]!,
        expectedSide: AccountNormalSide.credit,
      ),
      // الإيرادات والمصروفات تظهر في ناتج الفترة لا في الصفوف.
      AccountType.revenue || AccountType.expense => null,
    };
    if (line == null) continue;
    switch (node.type) {
      case AccountType.asset:
        assets.add(line);
      case AccountType.liability:
        liabilities.add(line);
      case AccountType.equity:
        equity.add(line);
      case AccountType.revenue:
      case AccountType.expense:
        break;
    }
  }

  return BalanceSheet(
    currency: cur,
    assetLines: assets,
    liabilityLines: liabilities,
    equityLines: equity,
    unclassified: unknown,
    unclassifiedTotal: unknown.fold(0.0, (s, l) => s + l.amount),
    netIncomeToDate: netIncome,
    hasActivityToDate: hasActivity,
  );
}

/// العملات الظاهرة في مجموعة حركات (بترتيب مستقر).
List<String> currenciesIn(List<JournalEntry> entries) {
  final out = <String>[];
  for (final e in entries) {
    final c = e.currency.trim();
    if (!out.contains(c)) out.add(c);
  }
  return out;
}
