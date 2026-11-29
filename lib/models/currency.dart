/// كتالوج العملات المدعومة في التطبيق (نقي دون Flutter).
///
/// كل عملة تحمل رمزاً عربياً معتاداً تُعرض به المبالغ في الواجهة
/// وملفات PDF والتقارير. المستند يخزن الرمز النصي (مثل "ر.س") كما
/// كان سابقاً حتى تبقى البيانات القديمة والتقارير متوافقة تماماً.
library;

/// عملة واحدة في الكتالوج.
class Currency {
  const Currency({
    required this.code,
    required this.symbol,
    required this.nameAr,
    this.decimals = 2,
  });

  /// الرمز الدولي ISO 4217 (SAR, AED, USD ...).
  final String code;

  /// الرمز المعروض بجانب المبالغ (ر.س، د.إ، $ ...).
  final String symbol;

  /// اسم العملة بالعربية.
  final String nameAr;

  /// عدد الخانات العشرية المعتمدة (الكويت والبحرين 3 خانات).
  final int decimals;

  /// لاحقة العرض للجمع مع المبلغ (مثل: ' ر.س').
  String get suffix => ' $symbol';
}

/// كتالوج العملات ودوال مساعدة ثابتة.
class CurrencyCatalog {
  CurrencyCatalog._();

  /// العملات المدعومة مرتبة: الخليجية أولاً ثم العربية ثم العالمية.
  static const List<Currency> all = [
    SAR,
    Currency(code: 'AED', symbol: 'د.إ', nameAr: 'درهم إماراتي'),
    Currency(code: 'KWD', symbol: 'د.ك', nameAr: 'دينار كويتي', decimals: 3),
    Currency(code: 'QAR', symbol: 'ر.ق', nameAr: 'ريال قطري'),
    Currency(code: 'BHD', symbol: 'د.ب', nameAr: 'دينار بحريني', decimals: 3),
    Currency(code: 'OMR', symbol: 'ر.ع', nameAr: 'ريال عماني', decimals: 3),
    Currency(code: 'EGP', symbol: 'ج.م', nameAr: 'جنيه مصري'),
    Currency(code: 'JOD', symbol: 'د.أ', nameAr: 'دينار أردني', decimals: 3),
    Currency(code: 'MAD', symbol: 'د.م', nameAr: 'درهم مغربي'),
    Currency(code: 'DZD', symbol: 'د.ج', nameAr: 'دينار جزائري'),
    Currency(code: 'TND', symbol: 'د.ت', nameAr: 'دينار تونسي', decimals: 3),
    Currency(code: 'LYD', symbol: 'د.ل', nameAr: 'دينار ليبي', decimals: 3),
    Currency(code: 'IQD', symbol: 'د.ع', nameAr: 'دينار عراقي'),
    Currency(code: 'SYP', symbol: 'ل.س', nameAr: 'ليرة سورية'),
    Currency(code: 'LBP', symbol: 'ل.ل', nameAr: 'ليرة لبنانية'),
    Currency(code: 'YER', symbol: 'ر.ي', nameAr: 'ريال يمني'),
    Currency(code: 'SDG', symbol: 'ج.س', nameAr: 'جنيه سوداني'),
    Currency(code: 'USD', symbol: '\$', nameAr: 'دولار أمريكي'),
    Currency(code: 'EUR', symbol: '€', nameAr: 'يورو'),
    Currency(code: 'GBP', symbol: '£', nameAr: 'جنيه إسترليني'),
    Currency(code: 'TRY', symbol: '₺', nameAr: 'ليرة تركية'),
  ];

  /// العملة الافتراضية للتطبيق عند التثبيت الجديد.
  static const Currency defaultCurrency = SAR;

  static const Currency SAR = Currency(
    code: 'SAR',
    symbol: 'ر.س',
    nameAr: 'ريال سعودي',
  );

  /// البحث بالرمز الدولي أو برمز العرض العربي.
  /// يعيد null إذا لم يوجد تطابق (المستخدم حر بإدخال عملة حرة).
  static Currency? find(String query) {
    final q = query.trim();
    if (q.isEmpty) return null;
    for (final c in all) {
      if (c.code == q.toUpperCase() || c.symbol == q) return c;
    }
    return null;
  }

  /// لاحقة عرض آمنة لنص عملة حر (كما هو مكتوب) أو فارغة.
  static String suffixFor(String currencyText) {
    final t = currencyText.trim();
    return t.isEmpty ? '' : ' $t';
  }

  /// اسم العملة بالعربية إن كانت في الكتالوج، وإلا النص كما هو.
  static String displayName(String currencyText) {
    final c = find(currencyText);
    return c?.nameAr ?? currencyText.trim();
  }
}
