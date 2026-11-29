/// نماذج نتائج محرك الذكاء: المؤشرات، السلاسل الشهرية، التنبؤ، الرؤى،
/// مؤشر الصحة، الاقتراحات، ورسائل المساعد — Dart خالص.
library;

import '../intelligence/aging_engine.dart';
import '../intelligence/bundle_engine.dart';
import '../intelligence/cashflow_engine.dart';
import '../intelligence/customer_scoring_engine.dart';
import '../intelligence/pricing_engine.dart';
import '../intelligence/proactive_engine.dart';
import '../intelligence/sequence_anomaly_engine.dart';
import 'text_utils.dart';

/// شدة الرؤية الذكية (تحدد لونها وأيقونتها في الواجهة).
enum InsightSeverity { critical, warning, info, success }

extension InsightSeverityX on InsightSeverity {
  /// الاسم المعروض.
  String get label {
    switch (this) {
      case InsightSeverity.critical:
        return 'هام جداً';
      case InsightSeverity.warning:
        return 'تنبيه';
      case InsightSeverity.info:
        return 'معلومة';
      case InsightSeverity.success:
        return 'إنجاز';
    }
  }
}

/// نقطة شهرية في سلسلة الإيرادات.
class MonthlyPoint {
  const MonthlyPoint({
    required this.year,
    required this.month,
    required this.revenue,
    required this.invoices,
  });

  final int year;
  final int month;
  final double revenue;
  final int invoices;

  static const List<String> monthNames = [
    'يناير',
    'فبراير',
    'مارس',
    'أبريل',
    'مايو',
    'يونيو',
    'يوليو',
    'أغسطس',
    'سبتمبر',
    'أكتوبر',
    'نوفمبر',
    'ديسمبر',
  ];

  /// اسم الشهر بالعربية.
  String get label =>
      (month >= 1 && month <= 12) ? monthNames[month - 1] : '$month';

  /// اسم الشهر مع السنة (مختصر).
  String get labelWithYear => '$label $year';
}

/// مؤشرات الأداء الرئيسية للنشاط.
class Kpis {
  const Kpis({
    required this.docsCount,
    required this.invoicesCount,
    required this.quotationsCount,
    required this.inventoriesCount,
    required this.revenueTotal,
    required this.quotationsValue,
    required this.collected,
    required this.outstanding,
    required this.collectionRate,
    required this.avgInvoiceValue,
    required this.vatTotal,
    required this.discountsTotal,
    required this.clientsCount,
    required this.currentMonthRevenue,
    required this.previousMonthRevenue,
    required this.momGrowthPct,
    required this.docsThisMonth,
    required this.paidCount,
    required this.partialCount,
    required this.unpaidCount,
    required this.overdueCount,
    required this.overdueAmount,
  });

  final int docsCount;
  final int invoicesCount;
  final int quotationsCount;
  final int inventoriesCount;

  /// مجموع الإجمالي النهائي للفواتير.
  final double revenueTotal;

  /// مجموع قيمة عروض الأسعار.
  final double quotationsValue;

  /// المبلغ المحصّل فعلياً من الفواتير.
  final double collected;

  /// المتبقي غير المسدد على الفواتير.
  final double outstanding;

  /// نسبة التحصيل 0..1 (نسبة المحصّل إلى إجمالي الفوترة).
  final double collectionRate;

  /// متوسط قيمة الفاتورة.
  final double avgInvoiceValue;

  /// مجموع ضريبة القيمة المضافة في الفواتير.
  final double vatTotal;

  /// مجموع الخصومات الممنوحة.
  final double discountsTotal;

  /// عدد العملاء المميزين (بالاسم بعد التطبيع).
  final int clientsCount;

  final double currentMonthRevenue;
  final double previousMonthRevenue;

  /// نمو الشهر الحالي مقارنة بالسابق بالنسبة المئوية (null إذا تعذر الحساب).
  final double? momGrowthPct;
  final int docsThisMonth;

  final int paidCount;
  final int partialCount;
  final int unpaidCount;

  /// فواتير متأخرة: لم تُسدد ومر على تاريخها أكثر من 30 يوماً.
  final int overdueCount;
  final double overdueAmount;
}

/// نتيجة التنبؤ بإيراد الشهر القادم.
class ForecastResult {
  const ForecastResult({
    required this.history,
    required this.nextYear,
    required this.nextMonth,
    required this.forecastValue,
    required this.lower,
    required this.upper,
    required this.confidenceLabel,
    required this.trendPct,
    required this.methodNote,
  });

  final List<MonthlyPoint> history;
  final int nextYear;
  final int nextMonth;
  final double forecastValue;
  final double lower;
  final double upper;

  /// منخفضة / متوسطة / عالية.
  final String confidenceLabel;

  /// اتجاه آخر شهر مقارنة بالذي قبله بالنسبة المئوية (null إذا تعذر).
  final double? trendPct;

  /// شرح مختصر لطريقة الحساب (شفافية الخوارزمية).
  final String methodNote;

  MonthlyPoint get nextPoint => MonthlyPoint(
    year: nextYear,
    month: nextMonth,
    revenue: forecastValue,
    invoices: 0,
  );
}

/// إحصاءات عميل واحد ضمن الأعلى.
class TopClientStats {
  const TopClientStats({
    required this.name,
    required this.docsCount,
    required this.total,
    required this.outstanding,
  });

  final String name;
  final int docsCount;
  final double total;
  final double outstanding;
}

/// إحصاءات صنف واحد ضمن الأعلى.
class TopItemStats {
  const TopItemStats({
    required this.label,
    required this.code,
    required this.quantity,
    required this.revenue,
    required this.avgPrice,
    required this.lastPrice,
    required this.docsCount,
  });

  final String label;
  final String code;
  final double quantity;
  final double revenue;
  final double avgPrice;
  final double lastPrice;
  final int docsCount;
}

/// رؤية ذكية مولدة تلقائياً من البيانات.
class Insight {
  const Insight({
    required this.id,
    required this.severity,
    required this.title,
    required this.body,
    required this.icon,
  });

  final String id;
  final InsightSeverity severity;
  final String title;
  final String body;

  /// مفتاح أيقونة Material تُفسره الواجهة.
  final String icon;
}

/// مؤشر صحة النشاط (0..100) مع مكوناته.
class HealthScore {
  const HealthScore({
    required this.score,
    required this.label,
    required this.collectionPart,
    required this.growthPart,
    required this.activityPart,
    required this.qualityPart,
  });

  final int score;
  final String label;

  /// مكون التحصيل 0..1.
  final double collectionPart;

  /// مكون النمو 0..1.
  final double growthPart;

  /// مكون النشاط 0..1.
  final double activityPart;

  /// مكون جودة البيانات 0..1.
  final double qualityPart;

  /// أضعف مكون (للتوصيات).
  String get weakestLabel {
    final parts = <(String, double)>[
      ('نسبة التحصيل', collectionPart),
      ('اتجاه النمو', growthPart),
      ('النشاط الشهري', activityPart),
      ('اكتمال بيانات الفواتير', qualityPart),
    ];
    parts.sort((a, b) => a.$2.compareTo(b.$2));
    return parts.first.$1;
  }
}

/// تقرير الذكاء الكامل المولد من كل بيانات المستخدم.
class IntelligenceReport {
  const IntelligenceReport({
    required this.generatedAt,
    required this.kpis,
    required this.monthly,
    required this.forecast,
    required this.health,
    required this.insights,
    required this.topClients,
    required this.topItems,
    this.classification,
    this.weekday,
    this.proactive,
    this.aging,
    this.customers,
    this.bundles,
    this.pricing,
    this.sequenceIssues,
    this.cashflow,
  });

  final DateTime generatedAt;
  final Kpis kpis;

  /// آخر 6 أشهر (فواتير).
  final List<MonthlyPoint> monthly;
  final ForecastResult? forecast;
  final HealthScore? health;
  final List<Insight> insights;
  final List<TopClientStats> topClients;
  final List<TopItemStats> topItems;

  /// تصنيف الأصناف ABC (null إن لم توجد أصناف).
  final ItemClassReport? classification;

  /// النمط الأسبوعي لأيام الإصدار (null إن لم توجد فواتير).
  final WeekdayPattern? weekday;

  /// الرؤى الاستباقية (تحصيل متوقع، متابعة عروض...) — جديد 2.0.
  final ProactiveReport? proactive;

  /// أعمار الديون (شرائح 30/60/90) — جديد 2.0.
  final AgingReport? aging;

  /// نقاط العملاء الذكية (RFM + الانضباط) — جديد 2.3.
  final CustomerScoringReport? customers;

  /// الأصناف المُشتراة معاً (السلة التسويقية) — جديد 2.3.
  final List<BundlePair>? bundles;

  /// توصيات التسعير الذكية — جديد 2.3.
  final PricingReport? pricing;

  /// فجوات ومكررات تسلسل الترقيم — جديد 2.3.
  final List<SequenceGap>? sequenceIssues;

  /// التدفق النقدي المتوقع (4 أسابيع، لكل عملة على حدة) — جديد 2.3.
  final CashFlowForecast? cashflow;
}

/// اقتراح صنف ذكي (يظهر أثناء الكتابة في المحرر).
class ItemSuggestion {
  const ItemSuggestion({
    required this.type,
    required this.code,
    required this.reference,
    required this.price,
    required this.usageCount,
    required this.score,
    required this.hint,
  });

  final String type;
  final String code;
  final String reference;
  final double? price;
  final int usageCount;
  final double score;
  final String hint;
}

/// اقتراح عميل ذكي.
class ClientSuggestion {
  const ClientSuggestion({
    required this.name,
    required this.docsCount,
    required this.total,
    required this.score,
    required this.hint,
  });

  final String name;
  final int docsCount;
  final double total;
  final double score;
  final String hint;
}

/// رسالة داخل حوار المساعد الذكي.
class AssistantMessage {
  const AssistantMessage({
    required this.role,
    required this.text,
    required this.at,
  });

  /// 'user' أو 'assistant'.
  final String role;
  final String text;
  final DateTime at;

  bool get isUser => role == 'user';
}

// ==================== نماذج الإصدار 1.4 ====================

/// فئة الصنف في تصنيف ABC (مبدأ باريتو).
enum ItemAbcClass { a, b, c }

extension ItemAbcClassX on ItemAbcClass {
  /// اسم الفئة المعروض.
  String get label {
    switch (this) {
      case ItemAbcClass.a:
        return 'A';
      case ItemAbcClass.b:
        return 'B';
      case ItemAbcClass.c:
        return 'C';
    }
  }

  /// وصف الفئة.
  String get description {
    switch (this) {
      case ItemAbcClass.a:
        return 'الأكثر ربحية — حوّل الأربعين الأول من الإيراد';
      case ItemAbcClass.b:
        return 'متوسطة الأهمية — ترفع الإيراد إلى 95%';
      case ItemAbcClass.c:
        return 'هامشية — آخر خمسة بالمئة من الإيراد';
    }
  }
}

/// سرعة دوران الصنف (وتيرة ظهوره في الفواتير).
enum TurnoverSpeed { fast, medium, slow, dead }

extension TurnoverSpeedX on TurnoverSpeed {
  /// الاسم المعروض.
  String get label {
    switch (this) {
      case TurnoverSpeed.fast:
        return 'سريع الدوران';
      case TurnoverSpeed.medium:
        return 'دوران متوسط';
      case TurnoverSpeed.slow:
        return 'بطيء الدوران';
      case TurnoverSpeed.dead:
        return 'راكد';
    }
  }
}

/// سجل تصنيف صنف واحد: فئته ABC وسرعة دورانه ومقاييسه المالية.
class ItemClassEntry {
  const ItemClassEntry({
    required this.key,
    required this.label,
    required this.code,
    required this.abc,
    required this.revenue,
    required this.revenueShare,
    required this.cumulativeShare,
    required this.quantity,
    required this.lineCount,
    required this.activeMonths,
    required this.linesPerActiveMonth,
    required this.speed,
    required this.lastSold,
  });

  /// المفتاح المطبع للصنف.
  final String key;

  /// الاسم المعروض.
  final String label;
  final String code;
  final ItemAbcClass abc;
  final double revenue;

  /// حصة الصنف من إجمالي الإيراد 0..1.
  final double revenueShare;

  /// الحصة التراكمية بعد ترتيب الأصناف تنازلياً 0..1.
  final double cumulativeShare;
  final double quantity;

  /// عدد مرات ظهور الصنف كأسطر في الفواتير.
  final int lineCount;

  /// عدد الأشهر المفعلة (التي ظهر فيها الصنف).
  final int activeMonths;

  /// متوسط الأسطر في الشهر المفعل.
  final double linesPerActiveMonth;
  final TurnoverSpeed speed;

  /// آخر مرة بيع فيها الصنف.
  final DateTime? lastSold;

  String get abcLabel => abc.label;
  String get speedLabel => speed.label;
}

/// تقرير تصنيف الأصناف ABC الكامل مع ملخصه.
class ItemClassReport {
  const ItemClassReport({
    required this.items,
    required this.countA,
    required this.countB,
    required this.countC,
    required this.shareA,
    required this.shareB,
    required this.shareC,
    required this.deadLabels,
  });

  /// الأصناف مرتبة تنازلياً حسب الإيراد.
  final List<ItemClassEntry> items;
  final int countA;
  final int countB;
  final int countC;

  /// حصة كل فئة من الإيراد 0..1.
  final double shareA;
  final double shareB;
  final double shareC;

  /// أسماء الأصناف الراكدة (حتى 3).
  final List<String> deadLabels;

  bool get isEmpty => items.isEmpty;
  int get total => items.length;
}

/// نقطة يوم أسبوع في تحليل النمط الأسبوعي.
class WeekdayPoint {
  const WeekdayPoint({
    required this.weekday,
    required this.label,
    required this.revenue,
    required this.invoices,
    required this.share,
    required this.index,
  });

  /// رقم اليوم بمعيار DateTime: 1 الإثنين .. 7 الأحد.
  final int weekday;
  final String label;
  final double revenue;
  final int invoices;

  /// حصة اليوم من إيراد النافذة 0..1.
  final double share;

  /// مؤشر اليوم: 1.0 يعني مستوى متساوياً مع بقية الأيام.
  final double index;
}

/// تحليل النمط الأسبوعي: توزيع الإيراد على أيام الأسبوع.
class WeekdayPattern {
  const WeekdayPattern({
    required this.days,
    required this.windowDays,
    required this.invoicesCount,
    required this.totalRevenue,
    required this.cv,
    required this.strengthLabel,
    required this.hasPattern,
    required this.summary,
  });

  /// الأيام بترتيب الأسبوع السعودي: السبت أولاً.
  final List<WeekdayPoint> days;

  /// طول نافذة التحليل بالأيام.
  final int windowDays;
  final int invoicesCount;
  final double totalRevenue;

  /// معامل الاختلاف للإيراد اليومي (تشتت النمط).
  final double cv;

  /// واضح / متوسط / ضعيف.
  final String strengthLabel;

  /// هل النمط قوي بما يكفي للبناء عليه؟
  final bool hasPattern;

  /// جملة تلخيص جاهزة للعرض.
  final String summary;

  WeekdayPoint? get best {
    WeekdayPoint? top;
    for (final d in days) {
      if (top == null || d.revenue > top.revenue) top = d;
    }
    return top;
  }

  WeekdayPoint? get worst {
    WeekdayPoint? low;
    for (final d in days) {
      if (low == null || d.revenue < low.revenue) low = d;
    }
    return low;
  }
}

/// نوع الأمر الذي يطلبه المساعد من بقية التطبيق.
enum AssistantActionType {
  convertQuote,
  weeklyReport,

  /// فتح شاشة التقارير المحاسبية (جديد 2.0).
  openReports,

  /// فتح كشف حساب عميل (جديد 2.0).
  openStatement,
}

/// أمر تنفيذي ناتج عن سؤال المستخدم (يحوّل المساعد من مجرد إجابة
/// إلى وكيل ينفذ: تحويل عرض سعر، تصدير تقرير، فتح تقارير).
class AssistantAction {
  const AssistantAction({
    required this.type,
    this.docNumber = '',
    this.customer = '',
  });

  final AssistantActionType type;

  /// رقم المستند المستهدف (لأمر التحويل) بصيغته الأصلية المعروضة.
  final String docNumber;

  /// اسم العميل المستهدف (لأمر كشف الحساب) — جديد 2.0.
  final String customer;
}

/// رد المساعد الكامل: نص الإجابة + أمر تنفيذي اختياري.
class AssistantReply {
  const AssistantReply({required this.text, this.action});

  final String text;
  final AssistantAction? action;
}

/// تنسيق مبلغ داخل نماذج الذكاء (واجهة موحدة للرسائل).
String money(double v) => fmtMoneyEngine(v);
