/// دليل الحسابات: شجرة حسابات عربية موحدة مع تصنيف نوع كل حساب وجهته
/// الطبيعية (مدين/دائن) — الأساس الذي تُبنى عليه القوائم المالية.
///
/// المحرك نقّي وقابل للاختبار: لا يلمس قاعدة البيانات ولا الواجهات.
///
/// قواعد صارمة محفوظة:
/// - مفاتيح الحسابات الثمانية القديمة (cash/bank/receivable/payable/sales/
///   purchases/inventory/expenses) **لا تتغير إطلاقاً** — كل البيانات
///   القديمة تظل صحيحة، والحسابات الجديدة تضاف حولها فقط.
/// - الحسابات المخصصة للمستخدم لا تحل محل الحسابات النظامية ولا تعيد
///   تسميتها؛ تضاف بجانبها كأبناء لأي حساب نظامي.
/// - الحساب غير المعروف لا يُصنَّف تخميناً — يظهر في قسم «غير مصنّف»
///   بصراحة كاملة في القوائم المالية حتى يصنّفه المستخدم.
library;

/// أنواع الحسابات المحاسبية الخمسة.
enum AccountType { asset, liability, equity, revenue, expense }

extension AccountTypeX on AccountType {
  /// الاسم العربي للنوع.
  String get labelAr {
    switch (this) {
      case AccountType.asset:
        return 'أصول';
      case AccountType.liability:
        return 'التزامات';
      case AccountType.equity:
        return 'حقوق ملكية';
      case AccountType.revenue:
        return 'إيرادات';
      case AccountType.expense:
        return 'مصروفات';
    }
  }

  /// التصنيف بالقيمة المخزنة في قاعدة البيانات.
  String get value => name;
}

/// وجهة الحساب الطبيعية: الرصيد الذي يزيد الحساب.
enum AccountNormalSide { debit, credit }

extension AccountNormalSideX on AccountNormalSide {
  String get labelAr => this == AccountNormalSide.debit ? 'مدين' : 'دائن';
  String get value => name;
}

/// عقدة حساب في الدليل.
class AccountNode {
  const AccountNode({
    required this.key,
    required this.code,
    required this.nameAr,
    required this.type,
    required this.normalSide,
    this.parentKey,
    this.isSystem = true,
    this.isActive = true,
  });

  /// المفتاح المستخدم في عمود `journal.account` — مستقر ولا يتغير أبداً.
  final String key;

  /// الترقيم الهرمي (1.1، 1.1.1 …) للعرض والترتيب.
  final String code;

  /// الاسم العربي الافتراضي.
  final String nameAr;

  /// نوع الحساب المحاسبي.
  final AccountType type;

  /// الوجهة الطبيعية: الحساب المدين يزيد بمدين، والدائن يزيد بدائن.
  final AccountNormalSide normalSide;

  /// مفتاح الأب (فارغ للحسابات الرئيسية).
  final String? parentKey;

  /// حساب نظامي من الدليل الافتراضي لا يُحذف.
  final bool isSystem;

  /// يمكن تعطيل الحساب ليختفي من الاختيار دون فقدان تاريخه.
  final bool isActive;

  /// الاسم المعروض في القوائم (يتحول إلى مفتاح إن لم يُعرف).
  String get displayLabel => nameAr;
}

/// الدليل الافتراضي الموحد — مبني فوق الحسابات الثمانية القديمة.
class ChartOfAccountsCatalog {
  ChartOfAccountsCatalog._();

  /// كل الحسابات النظامية الافتراضية، مرتبة بالترقيم الهرمي.
  static const List<AccountNode> defaults = [
    // ---------- 1 الأصول ----------
    AccountNode(
      key: 'asset_root',
      code: '1',
      nameAr: 'الأصول',
      type: AccountType.asset,
      normalSide: AccountNormalSide.debit,
    ),
    AccountNode(
      key: 'current_assets',
      code: '1.1',
      nameAr: 'الأصول المتداولة',
      type: AccountType.asset,
      normalSide: AccountNormalSide.debit,
      parentKey: 'asset_root',
    ),
    AccountNode(
      key: 'cash',
      code: '1.1.1',
      nameAr: 'الصندوق',
      type: AccountType.asset,
      normalSide: AccountNormalSide.debit,
      parentKey: 'current_assets',
    ),
    AccountNode(
      key: 'bank',
      code: '1.1.2',
      nameAr: 'البنك',
      type: AccountType.asset,
      normalSide: AccountNormalSide.debit,
      parentKey: 'current_assets',
    ),
    AccountNode(
      key: 'receivable',
      code: '1.1.3',
      nameAr: 'ذمم العملاء',
      type: AccountType.asset,
      normalSide: AccountNormalSide.debit,
      parentKey: 'current_assets',
    ),
    AccountNode(
      key: 'inventory',
      code: '1.1.4',
      nameAr: 'المخزون',
      type: AccountType.asset,
      normalSide: AccountNormalSide.debit,
      parentKey: 'current_assets',
    ),
    AccountNode(
      key: 'vat_receivable',
      code: '1.1.5',
      nameAr: 'ضريبة المدخلات (مستحقة لنا)',
      type: AccountType.asset,
      normalSide: AccountNormalSide.debit,
      parentKey: 'current_assets',
    ),
    AccountNode(
      key: 'prepaid',
      code: '1.1.6',
      nameAr: 'مصروفات مقدمة',
      type: AccountType.asset,
      normalSide: AccountNormalSide.debit,
      parentKey: 'current_assets',
    ),
    AccountNode(
      key: 'fixed_assets',
      code: '1.2',
      nameAr: 'الأصول الثابتة',
      type: AccountType.asset,
      normalSide: AccountNormalSide.debit,
      parentKey: 'asset_root',
    ),
    AccountNode(
      key: 'accum_depreciation',
      code: '1.2.1',
      nameAr: 'مجمع الإهلاك',
      type: AccountType.asset,
      normalSide: AccountNormalSide.credit,
      parentKey: 'fixed_assets',
    ),

    // ---------- 2 الالتزامات ----------
    AccountNode(
      key: 'liability_root',
      code: '2',
      nameAr: 'الالتزامات',
      type: AccountType.liability,
      normalSide: AccountNormalSide.credit,
    ),
    AccountNode(
      key: 'payable',
      code: '2.1',
      nameAr: 'ذمم الموردين',
      type: AccountType.liability,
      normalSide: AccountNormalSide.credit,
      parentKey: 'liability_root',
    ),
    AccountNode(
      key: 'vat_payable',
      code: '2.2',
      nameAr: 'ضريبة المخرجات (مستحقة عليها)',
      type: AccountType.liability,
      normalSide: AccountNormalSide.credit,
      parentKey: 'liability_root',
    ),
    AccountNode(
      key: 'accrued_expenses',
      code: '2.3',
      nameAr: 'مصروفات مستحقة',
      type: AccountType.liability,
      normalSide: AccountNormalSide.credit,
      parentKey: 'liability_root',
    ),
    AccountNode(
      key: 'loans',
      code: '2.4',
      nameAr: 'القروض والسلف',
      type: AccountType.liability,
      normalSide: AccountNormalSide.credit,
      parentKey: 'liability_root',
    ),

    // ---------- 3 حقوق الملكية ----------
    AccountNode(
      key: 'equity_root',
      code: '3',
      nameAr: 'حقوق الملكية',
      type: AccountType.equity,
      normalSide: AccountNormalSide.credit,
    ),
    AccountNode(
      key: 'capital',
      code: '3.1',
      nameAr: 'رأس المال',
      type: AccountType.equity,
      normalSide: AccountNormalSide.credit,
      parentKey: 'equity_root',
    ),
    AccountNode(
      key: 'retained_earnings',
      code: '3.2',
      nameAr: 'الأرباح المحتجزة',
      type: AccountType.equity,
      normalSide: AccountNormalSide.credit,
      parentKey: 'equity_root',
    ),
    AccountNode(
      key: 'owner_draws',
      code: '3.3',
      nameAr: 'المسحوبات الشخصية',
      type: AccountType.equity,
      normalSide: AccountNormalSide.debit,
      parentKey: 'equity_root',
    ),

    // ---------- 4 الإيرادات ----------
    AccountNode(
      key: 'revenue_root',
      code: '4',
      nameAr: 'الإيرادات',
      type: AccountType.revenue,
      normalSide: AccountNormalSide.credit,
    ),
    AccountNode(
      key: 'sales',
      code: '4.1',
      nameAr: 'المبيعات',
      type: AccountType.revenue,
      normalSide: AccountNormalSide.credit,
      parentKey: 'revenue_root',
    ),
    AccountNode(
      key: 'sales_returns',
      code: '4.2',
      nameAr: 'عوائد المبيعات',
      type: AccountType.revenue,
      normalSide: AccountNormalSide.debit,
      parentKey: 'revenue_root',
    ),
    AccountNode(
      key: 'other_revenue',
      code: '4.3',
      nameAr: 'إيرادات أخرى',
      type: AccountType.revenue,
      normalSide: AccountNormalSide.credit,
      parentKey: 'revenue_root',
    ),

    // ---------- 5 المصروفات ----------
    AccountNode(
      key: 'expense_root',
      code: '5',
      nameAr: 'المصروفات',
      type: AccountType.expense,
      normalSide: AccountNormalSide.debit,
    ),
    AccountNode(
      key: 'purchases',
      code: '5.1',
      nameAr: 'المشتريات (جرد دوري)',
      type: AccountType.expense,
      normalSide: AccountNormalSide.debit,
      parentKey: 'expense_root',
    ),
    AccountNode(
      key: 'cogs',
      code: '5.2',
      nameAr: 'تكلفة المبيعات',
      type: AccountType.expense,
      normalSide: AccountNormalSide.debit,
      parentKey: 'expense_root',
    ),
    AccountNode(
      key: 'expenses',
      code: '5.3',
      nameAr: 'المصروفات',
      type: AccountType.expense,
      normalSide: AccountNormalSide.debit,
      parentKey: 'expense_root',
    ),
    AccountNode(
      key: 'salaries',
      code: '5.3.1',
      nameAr: 'الرواتب والأجور',
      type: AccountType.expense,
      normalSide: AccountNormalSide.debit,
      parentKey: 'expenses',
    ),
    AccountNode(
      key: 'rent',
      code: '5.3.2',
      nameAr: 'الإيجارات',
      type: AccountType.expense,
      normalSide: AccountNormalSide.debit,
      parentKey: 'expenses',
    ),
    AccountNode(
      key: 'utilities',
      code: '5.3.3',
      nameAr: 'الكهرباء والمياه والاتصالات',
      type: AccountType.expense,
      normalSide: AccountNormalSide.debit,
      parentKey: 'expenses',
    ),
    AccountNode(
      key: 'transport',
      code: '5.3.4',
      nameAr: 'النقل والشحن',
      type: AccountType.expense,
      normalSide: AccountNormalSide.debit,
      parentKey: 'expenses',
    ),
    AccountNode(
      key: 'marketing',
      code: '5.3.5',
      nameAr: 'التسويق والإعلان',
      type: AccountType.expense,
      normalSide: AccountNormalSide.debit,
      parentKey: 'expenses',
    ),
    AccountNode(
      key: 'bank_fees',
      code: '5.3.6',
      nameAr: 'مصاريف بنكية',
      type: AccountType.expense,
      normalSide: AccountNormalSide.debit,
      parentKey: 'expenses',
    ),
    AccountNode(
      key: 'depreciation_expense',
      code: '5.3.7',
      nameAr: 'مصروف الإهلاك',
      type: AccountType.expense,
      normalSide: AccountNormalSide.debit,
      parentKey: 'expenses',
    ),
    AccountNode(
      key: 'other_expense',
      code: '5.3.9',
      nameAr: 'مصروفات أخرى',
      type: AccountType.expense,
      normalSide: AccountNormalSide.debit,
      parentKey: 'expenses',
    ),
  ];

  static final Map<String, AccountNode> _byKey = {
    for (final a in defaults) a.key: a,
  };

  /// الحساب النظامي بمفتاحه، أو null إن لم يكن نظامياً.
  static AccountNode? byKey(String key) => _byKey[key.trim()];

  /// هل المفتاح حساباً نظامياً معروفاً؟
  static bool isKnown(String key) => _byKey.containsKey(key.trim());

  /// نوع الحساب إن كان نظامياً.
  static AccountType? typeOf(String key) => _byKey[key.trim()]?.type;

  /// الوجهة الطبيعية إن كان نظامياً.
  static AccountNormalSide? normalSideOf(String key) =>
      _byKey[key.trim()]?.normalSide;

  /// اسم العرض: الاسم الافتراضي للحساب المعروف، والمفتاح نفسه
  /// للحساب المخصص (يُعرض اسمه الحقيقي من قاعدة البيانات عند التوفر).
  static String labelOf(String key) => _byKey[key.trim()]?.nameAr ?? key;

  /// أبناء حساب معين من الدليل الافتراضي (لعرض الشجرة وإضافة مخصص).
  static List<AccountNode> childrenOf(String? parentKey) {
    if (parentKey == null) {
      return defaults.where((a) => a.parentKey == null).toList();
    }
    return defaults.where((a) => a.parentKey == parentKey).toList();
  }

  /// الحسابات النشطة القابلة للاختيار كوجهة قيد (الأوراق فقط).
  static List<AccountNode> selectableLeaves({String? type}) =>
      defaults
          .where(
            (a) =>
                a.isActive &&
                a.parentKey != null &&
                (type == null ||
                    a.type.name == type ||
                    a.key == type ||
                    a.code == type),
          )
          .toList();

  /// التحقق من بيانات حساب مخصص جديد — أخطاء عربية صريحة.
  static List<String> validateCustom({
    required String code,
    required String name,
    required AccountType type,
    String? parentKey,
  }) {
    final errors = <String>[];
    final c = code.trim();
    final n = name.trim();
    if (c.isEmpty) errors.add('رقم الحساب مطلوب');
    if (c.isNotEmpty && !RegExp(r'^\d+(\.\d+){0,3}$').hasMatch(c)) {
      errors.add('رقم الحساب يجب أن يكون ترقيماً هرمياً مثل 5.3.8');
    }
    if (n.isEmpty) errors.add('اسم الحساب مطلوب');
    if (n.length > 60) errors.add('اسم الحساب طويل جداً (الحد 60 حرفاً)');
    if (parentKey != null &&
        parentKey.isNotEmpty &&
        !_byKey.containsKey(parentKey)) {
      errors.add('الحساب الأب غير موجود في الدليل');
    }
    if (parentKey != null &&
        parentKey.isNotEmpty &&
        _byKey.containsKey(parentKey) &&
        _byKey[parentKey]!.type != type) {
      errors.add('نوع الحساب يجب أن يطابق نوع الأب');
    }
    return errors;
  }
}

/// رصيد حساب وفق نوعه: يرجع قيمة موجبة باتجاه طبيعته.
///
/// حساب مدين طبيعياً: موجب = مدين صافٍ. حساب دائن طبيعياً: موجب = دائن صافٍ.
/// هذه الدالة هي المرجع الموحد لتحويل أرصدة الدفتر إلى أرقام القوائم.
double naturalBalance({
  required String account,
  required double debitTotal,
  required double creditTotal,
  required AccountNormalSide side,
}) {
  final raw = debitTotal - creditTotal;
  return side == AccountNormalSide.debit ? raw : -raw;
}

/// ربط الحسابات القديمة بالدليل: يرجع عقدة الدليل لمفتاح حساب الدفتر،
/// أو null للحسابات المخصصة/غير المصنفة (تُعرض في قسم مستقل بلا تخمين).
AccountNode? classifyAccount(String accountKey) =>
    ChartOfAccountsCatalog.byKey(accountKey);

/// قائمة مفاتيح الحسابات الجاهزة للاختيار في واجهات الإدخال،
/// مع اسمها العربي — تحافظ على توافق الحسابات القديمة تماماً.
Map<String, String> selectableAccountOptions({AccountType? type}) {
  final out = <String, String>{};
  for (final a in ChartOfAccountsCatalog.defaults) {
    if (!a.isActive || a.parentKey == null) continue;
    if (type != null && a.type != type) continue;
    out[a.key] = a.nameAr;
  }
  return out;
}
