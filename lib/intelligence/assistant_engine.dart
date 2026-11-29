/// المساعد الذكي: يحلل أسئلة المستخدم بالعربية (فهم النوايا
/// واستخراج المدد الزمنية) ويجيب إجابات محسوبة مباشرة من بياناته
/// المحلية — دون إنترنت ودون إرسال أي بيانات لأي جهة.
library;

import '../models/invoice.dart';
import 'aging_engine.dart';
import 'cashflow_engine.dart';
import 'customer_scoring_engine.dart';
import 'models.dart';
import 'pricing_engine.dart';
import 'text_utils.dart';

/// نوايا الأسئلة المدعومة.
enum AssistantIntent {
  forecast,
  monthSales,
  totalSales,
  outstanding,
  topClients,
  topItems,
  docsCount,
  health,
  vat,
  anomalies,
  quotes,
  itemClasses,
  weekdayBest,
  aging,
  customerScores,
  bundles,
  pricing,
  cashflow,
  sequence,
  help,
}

/// إجابة المساعد على سؤال المستخدم من بياناته.
class AssistantEngine {
  AssistantEngine(this._report, this._docs, {DateTime? now})
    : _now = now ?? DateTime.now();

  final IntelligenceReport? _report;
  final List<InvoiceDoc> _docs;
  final DateTime _now;

  /// قائمة الأسئلة السريعة المقترحة في الواجهة.
  static const List<String> quickQuestions = [
    'كيف حال نشاطي؟',
    'ما المتوقع للشهر القادم؟',
    'كم المتبقي غير المحصّل؟',
    'ما التدفق النقدي المتوقع؟',
    'من عملائي المميزين؟',
    'ما أصناف التي تُباع معاً؟',
    'ما توصيات التسعير؟',
    'هل توجد فجوات في الترقيم؟',
    'أي يوم أنشط في الأسبوع؟',
    'ما أعمار ديوني؟',
    'افتح التقارير المحاسبية',
    'صدّر تقرير الذكاء',
  ];

  /// معالجة السؤال وإرجاع نص الإجابة (متوافق مع الإصدار السابق).
  String answer(String question) => respond(question).text;

  /// معالجة السؤال وإرجاع الرد الكامل: نص + أمر تنفيذي اختياري.
  /// الأوامر التنفيذية (تحويل عرض إلى فاتورة، تصدير تقرير الذكاء)
  /// تفحص قبل نوايا الأسئلة لأنها أوامر لا أسئلة.
  AssistantReply respond(String question) {
    final q = normalizeArabic(question);
    if (q.isEmpty) return AssistantReply(text: _help());

    if (_isProfitabilityQuestion(q)) {
      return const AssistantReply(
        text:
            'لا أستطيع تحديد الربح أو ترتيب الأصناف حسب الربحية من مسار '
            'التحليلات الحالي؛ تصنيف ABC هنا يعتمد على الإيراد، ولا يربط '
            'المصروفات وتكلفة المشتريات/المخزون بدفتر الأرباح. أستطيع عرض '
            'إيراد الفواتير، لكنه ليس ربحاً صافياً.',
      );
    }

    // 1) أمر تحويل عرض سعر إلى فاتورة.
    final convert = _detectConvert(q);
    if (convert != null) return convert;

    // 2) أمر تصدير تقرير الذكاء الأسبوعي.
    if (_isWeeklyReportCommand(q)) {
      return AssistantReply(
        text: _weeklyReport(),
        action: const AssistantAction(type: AssistantActionType.weeklyReport),
      );
    }

    // 2.5) أمر كشف حساب عميل: "كشف حساب مؤسسة النور".
    final statement = _detectStatement(q);
    if (statement != null) return statement;

    // 2.6) أمر فتح شاشة التقارير المحاسبية.
    if (_isReportsCommand(q)) {
      return AssistantReply(
        text: _openReports(),
        action: const AssistantAction(type: AssistantActionType.openReports),
      );
    }

    // 3) بقية النوايا المعرفية.
    final intent = _detectIntent(q);
    switch (intent) {
      case AssistantIntent.forecast:
        return AssistantReply(text: _forecast());
      case AssistantIntent.monthSales:
        return AssistantReply(text: _monthSales(q));
      case AssistantIntent.totalSales:
        return AssistantReply(text: _totalSales());
      case AssistantIntent.outstanding:
        return AssistantReply(text: _outstanding());
      case AssistantIntent.topClients:
        return AssistantReply(text: _topClients());
      case AssistantIntent.topItems:
        return AssistantReply(text: _topItems());
      case AssistantIntent.docsCount:
        return AssistantReply(text: _docsCount());
      case AssistantIntent.health:
        return AssistantReply(text: _health());
      case AssistantIntent.vat:
        return AssistantReply(text: _vat());
      case AssistantIntent.anomalies:
        return AssistantReply(text: _anomalies());
      case AssistantIntent.quotes:
        return AssistantReply(text: _quotes());
      case AssistantIntent.itemClasses:
        return AssistantReply(text: _itemClasses());
      case AssistantIntent.weekdayBest:
        return AssistantReply(text: _weekdayBest());
      case AssistantIntent.aging:
        return AssistantReply(text: _aging());
      case AssistantIntent.customerScores:
        return AssistantReply(text: _customerScores());
      case AssistantIntent.bundles:
        return AssistantReply(text: _bundles());
      case AssistantIntent.pricing:
        return AssistantReply(text: _pricing());
      case AssistantIntent.cashflow:
        return AssistantReply(text: _cashflow());
      case AssistantIntent.sequence:
        return AssistantReply(text: _sequence());
      case AssistantIntent.help:
        return AssistantReply(text: _help());
    }
  }

  bool _isProfitabilityQuestion(String normalizedQuestion) {
    const phrases = [
      'صافي الربح',
      'صافي الارباح',
      'الربح الصافي',
      'ارباح المنشاة',
      'ارباح النشاط',
      'صافي ارباحي',
      'كم ربحي الصافي',
      'ربحية',
      'اكثر ربح',
      'ربح',
      'ارباح',
    ];
    return phrases.any(
      (phrase) => normalizedQuestion.contains(normalizeArabic(phrase)),
    );
  }

  // ---------- فهم النوايا ----------

  static const Map<AssistantIntent, List<String>> _keywords = {
    AssistantIntent.customerScores: [
      'نقاط العملاء',
      'تقييم العملاء',
      'عملاء مميزين',
      'مميزين',
      'عملائي',
      'عميل مميز',
      'عالي المخاطر',
      'خامل',
      'عملاء الخاملين',
      'درجة العميل',
      'درجات العملاء',
      'تصنيف العملاء',
    ],
    AssistantIntent.bundles: [
      'تباع معا',
      'تُباع معا',
      'تباع معاً',
      'مع اي صنف',
      'مع أي صنف',
      'حزمة',
      'حزم',
      'بيع متقاطع',
      'ترابط الاصناف',
      'اقترن',
    ],
    AssistantIntent.pricing: [
      'تسعير',
      'سعر مناسب',
      'اقتراح سعر',
      'توصية سعر',
      'توصيات التسعير',
      'اسعار متغيرة',
      'أسعار متغيرة',
      'سعر منخفض',
      'انخفاض سعر',
      'هامش السعر',
    ],
    AssistantIntent.cashflow: [
      'التدفق النقدي',
      'تدفق نقدي',
      'التحصيل المتوقع',
      'متى يتحصل',
      'خلال الاسابيع',
      'خلال الأسابيع',
      'النقد المتوقع',
      'ديون عالقة',
    ],
    AssistantIntent.sequence: [
      'فجوات',
      'فجوة',
      'رقم مفقود',
      'ارقام مفقودة',
      'أرقام مفقودة',
      'رقم مكرر',
      'أرقام مكررة',
      'تسلسل الترقيم',
      'فحص الترقيم',
    ],
    AssistantIntent.forecast: [
      'توقع',
      'تنبؤ',
      'متوقع',
      'القادم',
      'التالي',
      'مستقبل',
      'ساتصرف',
    ],
    AssistantIntent.monthSales: [
      'هذا الشهر',
      'الشهر الحالي',
      'الشهر الماضي',
      'الشهر الفارط',
      'يناير',
      'فبراير',
      'مارس',
      'ابريل',
      'مايو',
      'يونيو',
      'يوليو',
      'اغسطس',
      'سبتمبر',
      'اكتوبر',
      'نوفمبر',
      'ديسمبر',
    ],
    AssistantIntent.totalSales: [
      'مبيعات',
      'بيع',
      'بيعات',
      'ايراد',
      'إيراد',
      'دخل',
      'مداخيل',
      'اجمالي مبيعات',
      'كم بيعت',
    ],
    AssistantIntent.outstanding: [
      'متبقي',
      'متبقية',
      'مستحق',
      'مستحقات',
      'دين',
      'ديون',
      'تحصيل',
      'اجل',
      'اثمان',
      'لم يسدد',
      'غير مسددة',
      'متاخرة',
      'متأخرات',
    ],
    AssistantIntent.topClients: [
      'عملاء',
      'عميل',
      'زبائن',
      'زبون',
      'افضل عميل',
      'اكتر عميل',
      'اكبر عميل',
      'لمن ابيع',
    ],
    AssistantIntent.topItems: [
      'اصناف',
      'صنف',
      'منتجات',
      'منتج',
      'سلع',
      'اكثر بيعا',
      'الاكثر مبيعا',
      'ابيع',
    ],
    AssistantIntent.docsCount: [
      'كم فاتورة',
      'عدد الفواتير',
      'عدد المستندات',
      'كم مستند',
      'كم عرض',
      'كم جدول',
    ],
    AssistantIntent.health: [
      'صحة',
      'تقييم',
      'اداء',
      'كيف حال',
      'حالة نشاط',
      'نشاطي',
      'وضعي',
      'مؤشر',
    ],
    AssistantIntent.vat: ['ضريبة', 'ضرائب', 'المضمونة', 'اقرار'],
    AssistantIntent.anomalies: [
      'شاذ',
      'غريب',
      'مكرر',
      'تكرار',
      'خطا',
      'اخطاء',
      'تنبيه',
      'تنبيهات',
      'مشاكل',
      'ملاحظات مهمة',
      'رايات حمرا',
    ],
    AssistantIntent.quotes: ['عروض', 'عرض سعر', 'عروض الاسعار', 'عروض سعر'],
    AssistantIntent.itemClasses: [
      'ربحية',
      'اكثر ربح',
      'تصنيف',
      'راكد',
      'دوران',
      'فئة',
      'اباريتو',
      'باريتو',
    ],
    AssistantIntent.weekdayBest: [
      'اي يوم',
      'افضل يوم',
      'يوم انشط',
      'انشط يوم',
      'ايام الاسبوع',
      'نمط اسبوعي',
      'موسمي',
      'الاسبوع',
    ],
    AssistantIntent.aging: [
      'اعمار الديون',
      'اعمار ديوني',
      'عمر الديون',
      'شرائح التأخير',
      'شرائح التاخر',
      'توزيع التاخر',
      'الديون المتاخرة',
    ],
  };

  /// نمط رقم المستند داخل السؤال المطبع (qtn-0002 مثلاً).
  static final RegExp _docNumRegex = RegExp(r'(qtn|ftr|jrd)[- ]?(\d{1,6})');

  /// كلمات أمر تصدير تقرير الذكاء (عبارات مركبة).
  static const List<String> _weeklyReportPhrases = [
    'تقرير الذكاء',
    'تقرير اسبوعي',
    'التقرير الاسبوعي',
    'تصدير تقرير',
    'تقرير شامل',
    'تقرير pdf',
    'صدر تقرير',
    'تقرير التقارير',
  ];

  bool _isWeeklyReportCommand(String q) {
    for (final p in _weeklyReportPhrases) {
      if (q.contains(normalizeArabic(p))) return true;
    }
    return false;
  }

  /// كلمات أمر فتح شاشة التقارير المحاسبية.
  static const List<String> _reportsPhrases = [
    'افتح التقارير',
    'التقارير المحاسبية',
    'شاشة التقارير',
    'اذهب للتقارير',
    'اذهب الى التقارير',
    'افتح التقارير المحاسبية',
  ];

  bool _isReportsCommand(String q) {
    for (final p in _reportsPhrases) {
      if (q.contains(normalizeArabic(p))) return true;
    }
    return false;
  }

  /// كشف أمر "كشف حساب <اسم العميل>" واستخراج اسم العميل.
  AssistantReply? _detectStatement(String q) {
    final marker = normalizeArabic('كشف حساب');
    final idx = q.indexOf(marker);
    if (idx < 0) return null;
    final rest = q.substring(idx + marker.length).trim();
    if (rest.isEmpty) {
      // بلا اسم: نعرض أسماء العملاء المتاحين.
      final names = _customerNames(limit: 8);
      return AssistantReply(
        text: names.isEmpty
            ? 'لا يوجد عملاء بعد — أصدّر فاتورة باسم عميل وسيصبح كشفه '
                  'الحساب جاهزاً بضغطة واحدة.'
            : 'أكتب: "كشف حساب <اسم العميل>" وسأفتح كشفه فوراً. '
                  'عملاؤك الحاليون: ${names.join('، ')}.',
      );
    }
    // مطابقة ضبابية لاسم العميل ضمن الاسم المكتوب.
    final name = _matchCustomer(rest);
    if (name == null) {
      final names = _customerNames(limit: 8);
      return AssistantReply(
        text: names.isEmpty
            ? 'لم أجد عميلاً بهذا الاسم في مستنداتك — تأكد من الاسم '
                  'أو أنشئ فاتورة به أولاً.'
            : 'لم أجد عميلاً مطابقاً. العملاء المتاحون: '
                  '${names.join('، ')} — اكتب الاسم مطابقاً له.',
      );
    }
    return AssistantReply(
      text:
          'جارٍ فتح كشف حساب "$name"...\n\n'
          'الكشف يعرض كل فواتير العميل ودفعاته زمنياً مع الرصيد '
          'المتراكم بعد كل حركة، ويمكن تصديره PDF ومشاركته معه '
          'مباشرة.',
      action: AssistantAction(
        type: AssistantActionType.openStatement,
        customer: name,
      ),
    );
  }

  /// مطابقة اسم عميل مكتوب حر مع أسماء العملاء المعروفة.
  String? _matchCustomer(String written) {
    final writtenN = normalizeArabic(written);
    String? best;
    var bestScore = 0;
    final seen = <String>{};
    for (final d in _docs) {
      final raw = d.clientName.trim();
      if (raw.isEmpty) continue;
      final key = normalizeArabic(raw);
      if (seen.contains(key)) continue;
      seen.add(key);
      var score = 0;
      if (writtenN.contains(key) || key.contains(writtenN)) {
        score = 100 - (key.length - writtenN.length).abs();
      }
      if (score > bestScore) {
        bestScore = score;
        best = raw;
      }
    }
    return bestScore > 0 ? best : null;
  }

  /// أسماء العملاء المميزين (الأحدث أولاً).
  List<String> _customerNames({int limit = 8}) {
    final seen = <String>{};
    final out = <String>[];
    for (final d in _docs) {
      final raw = d.clientName.trim();
      if (raw.isEmpty) continue;
      final key = normalizeArabic(raw);
      if (seen.contains(key)) continue;
      seen.add(key);
      out.add(raw);
      if (out.length >= limit) break;
    }
    return out;
  }

  AssistantIntent _detectIntent(String q) {
    final scores = <AssistantIntent, int>{};
    for (final entry in _keywords.entries) {
      var score = 0;
      for (final kwRaw in entry.value) {
        // الكلمات المفتاحية تُطبع مثل السؤال قبل المقارنة.
        final kw = normalizeArabic(kwRaw);
        if (q.contains(kw)) score += kw.contains(' ') ? 3 : 1;
      }
      if (score > 0) scores[entry.key] = score;
    }
    if (scores.isEmpty) return AssistantIntent.help;
    // «التدفق النقدي» أدق من «التوقع» العام (كلمة توقع تدخل فيه).
    if (q.contains('تدفق') && scores.containsKey(AssistantIntent.cashflow)) {
      return AssistantIntent.cashflow;
    }
    // الأولوية للتنبؤ عند وجود "الشهر القادم/التالي" مع كلمات المبيعات.
    if (scores.containsKey(AssistantIntent.forecast)) {
      return AssistantIntent.forecast;
    }
    // "مبيعات هذا الشهر" تتفوق على "أفضل العملاء" عند وجود كلمة الشهر.
    final hasMonthWord = q.contains('شهر') || _monthFromName(q) != null;
    if (hasMonthWord &&
        scores.containsKey(AssistantIntent.monthSales) &&
        (scores[AssistantIntent.topClients] ?? 0) <= 1 &&
        (scores[AssistantIntent.topItems] ?? 0) <= 1) {
      return AssistantIntent.monthSales;
    }
    // أعلى نتيجة، وكسر التعادل بترتيب ثابت.
    AssistantIntent? best;
    var bestScore = -1;
    const priority = [
      AssistantIntent.health,
      AssistantIntent.anomalies,
      AssistantIntent.sequence,
      AssistantIntent.bundles,
      AssistantIntent.customerScores,
      AssistantIntent.pricing,
      AssistantIntent.cashflow,
      AssistantIntent.itemClasses,
      AssistantIntent.weekdayBest,
      // أعمار الديون تسبق «المتبقي» العام لأن سؤالها أدق.
      AssistantIntent.aging,
      AssistantIntent.outstanding,
      AssistantIntent.topClients,
      AssistantIntent.topItems,
      AssistantIntent.quotes,
      AssistantIntent.docsCount,
      AssistantIntent.vat,
      AssistantIntent.monthSales,
      AssistantIntent.totalSales,
    ];
    for (final i in priority) {
      final s = scores[i] ?? -1;
      if (s > bestScore) {
        bestScore = s;
        best = i;
      }
    }
    return best ?? AssistantIntent.help;
  }

  // ---------- استخراج المدد الزمنية ----------

  (int, int, String)? _explicitMonth(String q) {
    if (q.contains('هذا الشهر') || q.contains('الشهر الحالي')) {
      return (_now.year, _now.month, 'هذا الشهر');
    }
    if (q.contains('الشهر الماضي') || q.contains('الشهر الفارط')) {
      final d = DateTime(_now.year, _now.month - 1, 1);
      return (d.year, d.month, 'الشهر الماضي');
    }
    final named = _monthFromName(q);
    if (named != null) {
      return (_now.year, named, MonthlyPoint.monthNames[named - 1]);
    }
    return null;
  }

  int? _monthFromName(String q) {
    final names = MonthlyPoint.monthNames.map(normalizeArabic).toList();
    for (var i = 0; i < names.length; i++) {
      if (q.contains(names[i])) return i + 1;
    }
    return null;
  }

  // ---------- الإجابات ----------

  String _forecast() {
    final f = _report?.forecast;
    if (f == null) {
      return 'لا أستطيع التنبؤ بعد — أحتاج فواتير بإيرادات في آخر '
          'شهرين على الأقل حتى أبني الاتجاه الزمني.\n\n'
          'أصدر فواتيرك بانتظام وسيظهر التنبؤ تلقائياً في تبويب '
          '"التحليلات".';
    }
    final trend = f.trendPct == null
        ? ''
        : (f.trendPct! >= 0
              ? ' 📈 الاتجاه صاعد بنسبة ${f.trendPct!.round()}% مقارنة بالشهر الماضي.'
              : ' 📉 الاتجاه هابط بنسبة ${f.trendPct!.abs().round()}% مقارنة بالشهر الماضي.');
    return 'توقعي لإيراد ${f.nextPoint.labelWithYear}:\n\n'
        '• المتوقع: ${money(f.forecastValue)}\n'
        '• النطاق المرجح: ${money(f.lower)} - ${money(f.upper)}\n'
        '• درجة الثقة: ${f.confidenceLabel}\n'
        '• الطريقة: ${f.methodNote}.$trend\n\n'
        'التوقع تقديري مبني على فواتيرك الفعلية؛ حدِّث بياناتك بانتظام '
        'لترتفع دقته.';
  }

  String _monthSales(String q) {
    final explicit = _explicitMonth(q);
    final (year, month, label) =
        explicit ?? (_now.year, _now.month, 'هذا الشهر');
    final invoices = _invoicesInMonth(year, month);
    if (invoices.isEmpty) {
      return 'لا توجد فواتير في $label، لذا لا يوجد إيراد محسوب لهذا '
          'الشهر. جرب سؤال "كم مبيعاتي الإجمالية؟".';
    }
    var total = 0.0;
    var qty = 0.0;
    for (final d in invoices) {
      total += d.grandTotal;
      qty += d.totalQuantity;
    }
    // المقارنة بالشهر السابق.
    final prev = DateTime(year, month - 1, 1);
    final prevInvoices = _invoicesInMonth(prev.year, prev.month);
    var comparison = '';
    if (prevInvoices.isNotEmpty) {
      var prevTotal = 0.0;
      for (final d in prevInvoices) {
        prevTotal += d.grandTotal;
      }
      if (prevTotal > 0) {
        final pct = ((total - prevTotal) / prevTotal) * 100;
        comparison = pct >= 0
            ? '\n• مقارنة بالشهر الماضي: نمو ${pct.round()}%'
            : '\n• مقارنة بالشهر الماضي: تراجع ${pct.abs().round()}%';
      }
    }
    final topClient = _topClientIn(invoices);
    return 'إيراد $label:\n\n'
        '• الإجمالي: ${money(total)}\n'
        '• عدد الفواتير: ${invoices.length}\n'
        '• إجمالي القطع: ${fmtQtyEngine(qty)}$comparison'
        '${topClient == null ? '' : '\n• أكبر فاتورة للعميل: $topClient'}';
  }

  String _totalSales() {
    final k = _report?.kpis;
    if (k == null || k.invoicesCount == 0) {
      return 'لا توجد فواتير محفوظة بعد، لذا لا يوجد إيراد محسوب. '
          'أصدر أول فاتورة وسأحلل مبيعاتك فوراً.';
    }
    return 'ملخص مبيعاتك حتى الآن:\n\n'
        '• إجمالي الفواتير: ${money(k.revenueTotal)}\n'
        '• عدد الفواتير: ${k.invoicesCount}\n'
        '• متوسط قيمة الفاتورة: ${money(k.avgInvoiceValue)}\n'
        '• المحصّل: ${money(k.collected)}\n'
        '• المتبقي: ${money(k.outstanding)}\n'
        '• إيراد هذا الشهر: ${money(k.currentMonthRevenue)}';
  }

  String _outstanding() {
    final k = _report?.kpis;
    if (k == null || k.invoicesCount == 0) {
      return 'لا فواتير بعد — لا يوجد مستحقات. عند إصدار فواتيرك '
          'سأراقب السداد وأنبّهك عن المتأخرات تلقائياً.';
    }
    if (k.outstanding <= 0) {
      return 'خبر ممتاز: لا يوجد أي مبلغ متبقٍ — كل فواتيرك '
          '(${k.invoicesCount}) مسددة بالكامل. 🎉';
    }
    final rate = (k.collectionRate * 100).round();
    final oldest = _oldestUnpaid();
    return 'وضع التحصيل:\n\n'
        '• المتبقي الإجمالي: ${money(k.outstanding)}\n'
        '• نسبة التحصيل: $rate%\n'
        '• فواتير غير مسددة: ${k.unpaidCount} • جزئية: ${k.partialCount}\n'
        '${k.overdueCount > 0 ? '• متأخرة أكثر من 30 يوماً: ${k.overdueCount} '
                  'فواتير بقيمة ${money(k.overdueAmount)}\n' : ''}'
        '${oldest == null ? '' : '• الأقدم: $oldest'}\n'
        'اقتراح: ابدأ بمطاردة الفواتير المتأخرة أولاً فهي الأعلى خطراً.';
  }

  String _topClients() {
    final top = _report?.topClients ?? const [];
    if (top.isEmpty) {
      return 'لا يوجد عملاء في فواتيرك بعد. اكتب اسم العميل عند إصدار '
          'الفواتير وسأحلل من أقوى عملائك تلقائياً.';
    }
    final k = _report!.kpis;
    final buf = StringBuffer('أفضل عملائك حسب الإيراد:\n\n');
    var rank = 1;
    for (final c in top.take(3)) {
      final share = k.revenueTotal > 0
          ? ' (${(c.total / k.revenueTotal * 100).round()}% من الإيراد)'
          : '';
      buf.write(
        '$rank. ${c.name}: ${money(c.total)} '
        'في ${c.docsCount} فاتورة$share\n',
      );
      rank++;
    }
    if (k.clientsCount > 3) {
      buf.write(
        '\nلديك ${k.clientsCount} عميلاً إجمالاً — تنويع أكبر '
        'يعني دخلاً أكثر استقراراً.',
      );
    }
    return buf.toString();
  }

  String _topItems() {
    final top = _report?.topItems ?? const [];
    if (top.isEmpty) {
      return 'لا توجد أصناف مسجلة بعد. عند إدخال أصناف في فواتيرك '
          'سأخبرك بالأكثر مبيعاً وأسعارها المعتادة.';
    }
    final buf = StringBuffer('أعلى أصنافك حسب الإيراد:\n\n');
    var rank = 1;
    for (final i in top.take(3)) {
      buf.write(
        '$rank. ${i.label}: ${money(i.revenue)} '
        '(${fmtQtyEngine(i.quantity)} قطعة)\n',
      );
      rank++;
    }
    buf.write(
      '\nنصيحة: ركّز مخزونك وتسويقك على هذه الأصناف فهي '
      'مصدر معظم إيرادك.',
    );
    return buf.toString();
  }

  String _docsCount() {
    final k = _report?.kpis;
    if (k == null || k.docsCount == 0) {
      return 'لا توجد مستندات محفوظة بعد.';
    }
    return 'عدد مستنداتك:\n\n'
        '• فواتير: ${k.invoicesCount}\n'
        '• عروض أسعار: ${k.quotationsCount}\n'
        '• جداول جرد: ${k.inventoriesCount}\n'
        '• الإجمالي: ${k.docsCount} مستند\n'
        '• مستندات هذا الشهر: ${k.docsThisMonth}';
  }

  String _health() {
    final h = _report?.health;
    final k = _report?.kpis;
    if (h == null || k == null || k.invoicesCount == 0) {
      return 'مؤشر الصحة يبدأ العمل مع أول فاتورة تُصدرها — يحسب '
          'التحصيل والنمو والنشاط واكتمال البيانات ويعطيك درجة من 100.';
    }
    return 'مؤشر صحة نشاطك: ${h.score}/100 (${h.label})\n\n'
        '• التحصيل: ${(h.collectionPart * 100).round()}%\n'
        '• اتجاه النمو: ${(h.growthPart * 100).round()}%\n'
        '• النشاط الشهري: ${(h.activityPart * 100).round()}%\n'
        '• اكتمال البيانات: ${(h.qualityPart * 100).round()}%\n\n'
        'أضعف مكون لديك حالياً: ${h.weakestLabel} — تحسينه أسرع طريق '
        'لرفع الدرجة.';
  }

  String _vat() {
    final k = _report?.kpis;
    if (k == null || k.vatTotal <= 0) {
      return 'لا توجد ضريبة مسجلة في فواتيرك الحالية. أدخل نسبة '
          'الضريبة (مثال 15%) في المحرر وسيجمعها لك التقرير تلقائياً.';
    }
    return 'ضريبة القيمة المضافة المسجلة في فواتيرك: '
        '${money(k.vatTotal)} عبر ${k.invoicesCount} فاتورة.\n\n'
        'ملاحظة: هذا مجموع مُعلن للاستذكار الداخلي وليس إقراراً '
        'ضريبياً رسمياً.';
  }

  String _anomalies() {
    final insights = _report?.insights ?? const [];
    final important = insights
        .where(
          (i) =>
              i.severity == InsightSeverity.critical ||
              i.severity == InsightSeverity.warning,
        )
        .toList();
    if (important.isEmpty) {
      return 'لا توجد تنبيهات حرجة حالياً: لا مبالغ شاذة، لا تكرار '
          'واضح، ولا متأخرات عنيفة. استمر على هذا الانتظام.';
    }
    final buf = StringBuffer(
      'وجدت ${important.length} تنبيهاً '
      'يستحق انتباهك:\n\n',
    );
    for (final i in important) {
      buf.write('• ${i.title}: ${i.body}\n\n');
    }
    return buf.toString();
  }

  String _quotes() {
    final k = _report?.kpis;
    if (k == null || k.quotationsCount == 0) {
      return 'لا توجد عروض أسعار محفوظة. أنشئ عرض سعر لعميلك ويمكنك '
          'تحويله إلى فاتورة بأمر واحد: اكتب "حوّل عرض QTN-0001".';
    }
    final numbers = _quoteNumbers(limit: 5);
    return 'عروض الأسعار:\n\n'
        '• العدد: ${k.quotationsCount}\n'
        '• إجمالي قيمتها: ${money(k.quotationsValue)}\n'
        '${numbers.isEmpty ? '' : '• أرقامها: ${numbers.join('، ')}\n\n'}'
        'لتحويل أي عرض مباشرة إلى فاتورة اكتب: "حوّل عرض " ثم رقمه.';
  }

  // ---------- أوامر الإصدار 1.4 التنفيذية ----------

  /// أرقام عروض الأسعار المتاحة (الأحدث أولاً).
  List<String> _quoteNumbers({int limit = 5}) {
    final quotes = _docs.where((d) => d.docType == DocType.quotation).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return [for (final d in quotes.take(limit)) d.docNumber];
  }

  /// كشف أمر التحويل: "حوّل عرض QTN-0002" أو "حوّل آخر عرض".
  /// يعيد null إذا لم يكن السؤال أمر تحويل.
  AssistantReply? _detectConvert(String q) {
    final hasConvertWord = q.contains('حول') || q.contains('اجعل');
    final m = _docNumRegex.firstMatch(q);
    final mentionsQuote = q.contains('عرض');
    if (!hasConvertWord || (!mentionsQuote && m == null)) return null;

    final quotes = _docs.where((d) => d.docType == DocType.quotation).toList()
      ..sort((a, b) => b.date.compareTo(a.date));

    // 1) رقم صريح في الأمر.
    if (m != null) {
      final prefix = m.group(1)!;
      final digits = _stripLeadingZeros(m.group(2)!);
      InvoiceDoc? match;
      for (final d in quotes) {
        final dn = normalizeArabic(d.docNumber);
        final dm = RegExp(r'^([a-z]+)[- ]?(\d+)$').firstMatch(dn);
        if (dm == null) continue;
        if (dm.group(1) == prefix &&
            _stripLeadingZeros(dm.group(2)!) == digits) {
          match = d;
          break;
        }
      }
      if (match != null) return _convertReply(match);
      return AssistantReply(
        text:
            'لم أجد عرض سعر برقم مطابق في مستنداتك. العروض المتاحة '
            'حالياً: ${_quoteNumbers(limit: 6).join('، ').isEmpty ? 'لا يوجد عروض' : _quoteNumbers(limit: 6).join('، ')}. '
            'تأكد من الرقم واكتب الأمر مرة أخرى.',
      );
    }

    // 2) "آخر عرض" أو أمر تحويل بلا رقم: أحدث عرض سعر.
    if (quotes.isNotEmpty) {
      return _convertReply(quotes.first);
    }
    return AssistantReply(
      text:
          'لا توجد عروض أسعار لتحويلها بعد. أنشئ عرض سعر أولاً '
          'من زر "مستند جديد" ثم اكتب: "حوّل عرض رقمه".',
    );
  }

  /// بناء رد التحويل مع الأمر التنفيذي للواجهة.
  AssistantReply _convertReply(InvoiceDoc quote) {
    final grand = money(quote.grandTotal);
    return AssistantReply(
      text:
          'جاهز — أحوّل ${quote.docType.label} ${quote.docNumber} '
          '(العميل: ${quote.clientName.trim().isEmpty ? 'غير مسمى' : quote.clientName.trim()}، '
          'الإجمالي: $grand) إلى فاتورة جديدة الآن...\n\n'
          'سيُنشأ رقم فاتورة جديد بترتيب اليوم، وتُنسخ الأصناف '
          'والضريبة والخصم كما هي، وتبدأ الفاتورة الجديدة غير مسددة.',
      action: AssistantAction(
        type: AssistantActionType.convertQuote,
        docNumber: quote.docNumber,
      ),
    );
  }

  /// نص رد أمر تصدير تقرير الذكاء (التنفيذ الفعلي في الواجهة).
  String _weeklyReport() {
    final k = _report?.kpis;
    if (k == null || k.docsCount == 0) {
      return 'لا توجد بيانات بعد ليدخلها التقرير. أنشئ أول مستند '
          'وسيتولد التقرير فوراً.';
    }
    return 'جاري تجهيز تقرير الذكاء الأسبوعي بصيغة PDF...\n\n'
        'يتضمن التقرير: مؤشرات الأداء، مؤشر الصحة، الإيراد الشهري '
        'والتنبؤ القادم، تصنيف الأصناف ABC، النمط الأسبوعي، أعلى '
        'العملاء والأصناف، وقائمة الرؤى والتنبيهات — بخط عربي '
        'احترافي جاهز للأرشفة أو المشاركة مع محاسبك.';
  }

  /// نص رد أمر فتح التقارير (التنفيذ الفعلي في الواجهة).
  String _openReports() {
    final k = _report?.kpis;
    if (k == null || k.docsCount == 0) {
      return 'التقارير المحاسبية جاهزة في تبويب "التقارير" — وستمتلئ '
          'بأعمار الديون وملخصات الفترة فور إصدار فواتيرك الأولى.';
    }
    return 'جارٍ فتح مركز التقارير المحاسبية...\n\n'
        'ستجد هناك: أعمار الديون (30/60/90 يوماً)، ملخص الفترة '
        'بأرقامها الكاملة، وكشوف حساب العملاء — كلها قابلة للتصدير '
        'PDF بخط عربي احترافي.';
  }

  /// إجابة سؤال أعمار الديون (شرائح التأخير).
  String _aging() {
    final aging = _report?.aging;
    final k = _report?.kpis;
    if (aging == null || aging.isEmpty || k == null || k.outstanding <= 0) {
      return 'لا توجد ديون متأخرة حالياً — كل فواتيرك إما مسددة '
          'أو لم يحن موعدها بعد. سأراقب أعمار الديون تلقائياً '
          'وأنبّهك عند بداية التأخر.';
    }
    final buf = StringBuffer('توزيع ديونك غير المحصّلة حسب عمر الفاتورة:\n\n');
    final currencies = aging.currencies;
    for (final cur in currencies) {
      for (final bucket in AgingBucket.values) {
        final amounts = aging.amountsForBucket(bucket);
        final v = amounts[cur];
        if (v == null || v <= 0) continue;
        final suffix = cur.isEmpty ? '' : ' $cur';
        buf.write('• ${bucket.label}: ${money(v)}$suffix\n');
      }
    }
    final worst = aging.docs.isNotEmpty ? aging.docs.first : null;
    if (worst != null) {
      final suffix = worst.doc.currencySuffix;
      buf.write(
        '\nأشد فاتورة تأخراً: ${worst.doc.docNumber} — '
        '${worst.ageDays} يوماً — ${money(worst.remaining)}$suffix. '
        'أنصح بمتابعتها أولاً.',
      );
    }
    return buf.toString();
  }

  /// إجابة سؤال نقاط العملاء الذكية (جديد 2.3).
  String _customerScores() {
    final customers = _report?.customers;
    if (customers == null || customers.isEmpty) {
      return 'نقاط العملاء تبدأ مع أول فاتورة باسم عميل — أعطي كل عميل '
          'درجة من 100 مبنية على تكرار الشراء، حجم التعامل، انضباط '
          'السداد، وقرب آخر شراء، وأصنفه: مميز، وفيع، ناشئ، عالي '
          'المخاطر، أو خامل مع إجراء توصية لكل فئة.';
    }
    final c = customers;
    final buf = StringBuffer(
      'تقييم عملائك (${c.customers.length} عميل — متوسط الدرجة '
      '${c.avgScore}/100):\n\n',
    );
    for (final s in c.customers.take(3)) {
      buf.write(
        '• ${s.name}: ${s.score}/100 — ${s.tier.label} '
        '(${s.frequency} فاتورة، سداد '
        '${(s.paidRatio * 100).round()}%)\n',
      );
    }
    if (c.countAtRisk > 0) {
      buf.write(
        '\nانتبه: ${c.countAtRisk} عميل عالي المخاطر — تابع التحصيل '
        'من شاشة العملاء أولاً.',
      );
    }
    if (c.countVip > 0) {
      buf.write('\nلديك ${c.countVip} عميل مميز يستحق معاملة أولوية.');
    }
    return buf.toString();
  }

  /// إجابة سؤال السلة التسويقية (أصناف تُشترى معاً — جديد 2.3).
  String _bundles() {
    final bundles = _report?.bundles;
    if (bundles == null || bundles.isEmpty) {
      return 'تحليل «الأصناف التي تُباع معاً» يحتاج فواتير تضم أكثر '
          'من صنف — بمجرد تراكمها سأكشف الأزواج المترابطة بريادة '
          'إحصائي، وأقترح بيعاً متقاطعاً وحزماً موسمية.';
    }
    final buf = StringBuffer('أقوى الأزواج المترابطة في بياناتك:\n\n');
    for (final p in bundles.take(3)) {
      buf.write('• ${p.hint}\n');
    }
    buf.write(
      '\nاقتراح عملي: أضف ${bundles.first.labelB} تلقائياً في محرر '
      'الفاتورة عند اختيار ${bundles.first.labelA}، أو أطلق عرضاً '
      'مزدوجاً بسعر حزمة.',
    );
    return buf.toString();
  }

  /// إجابة سؤال توصيات التسعير (جديد 2.3).
  String _pricing() {
    final pricing = _report?.pricing;
    if (pricing == null || pricing.isEmpty) {
      return 'التسعير الذكي يقرأ أسعارك المباعة فعلياً من الفواتير — '
          'عند تكرار بيع الأصناف سأقارن كل سعر جديد بمتوسط الصنف، '
          'وأحذر انخفاض السعر بلا مبرر، وأقترح نهايات جمالية (.99).';
    }
    final alerts = [
      for (final p in pricing.items)
        if (p.action != PriceAction.stable) p,
    ];
    if (alerts.isEmpty) {
      return 'أسعارك متسقة حالياً — كل صنف يُباع بمستوى سعر مستقر '
          'حول متوسطه التاريخي. سأراقب الانزلاق والتشتت مع كل '
          'فاتورة جديدة.';
    }
    final buf = StringBuffer('لدي ${alerts.length} توصية تسعير، أهمها:\n\n');
    for (final p in alerts.take(3)) {
      buf.write('• ${p.label} (${p.action.label}):\n  ${p.hint}\n');
    }
    return buf.toString();
  }

  /// إجابة سؤال التدفق النقدي المتوقع (جديد 2.3).
  String _cashflow() {
    final f = _report?.cashflow;
    if (f == null || f.isEmpty) {
      return 'لا توجد مستحقات مفتوحة الآن — تدفقك نظيف. بمجرد صدور '
          'فواتير آجلة سأبني توقع تحصيل لأربعة أسابيع بناءً على عمر '
          'كل دين (85% حتى 30 يوماً وتنخفض تدريجياً حتى 30%).';
    }
    final buf = StringBuffer('توقع التحصيل للأربعة أسابيع القادمة:\n\n');
    for (final w in f.weeks) {
      if (w.expectedByCurrency.isEmpty) continue;
      final parts = <String>[];
      w.expectedByCurrency.forEach((cur, v) {
        final suffix = cur.isEmpty ? '' : ' $cur';
        parts.add('${money(v)}$suffix');
      });
      if (parts.isNotEmpty) {
        buf.write('• ${w.label}: ${parts.join(' + ')}\n');
      }
    }
    buf.write('\n${CashFlowEngine.summary(f)}');
    return buf.toString();
  }

  /// إجابة سؤال فجوات الترقيم (جديد 2.3).
  String _sequence() {
    final gaps = _report?.sequenceIssues;
    if (gaps == null || gaps.isEmpty) {
      return 'ترقيم مستنداتك متسلسل سليم بلا فجوات أو تكرارات — '
          'هذا مهم للمراجعة والمطابقة الضريبية. سأفحص التسلسل '
          'تلقائياً مع كل مستند جديد.';
    }
    final buf = StringBuffer('وجدت ملاحظات في الترقيم:\n\n');
    for (final g in gaps.take(4)) {
      buf.write('• ${g.hint}\n');
    }
    buf.write(
      '\nالفجوة قد تعني مستنداً محذوفاً يدوياً — إن لم تكن متعمداً '
      'فراجع النسخ الاحتياطية.',
    );
    return buf.toString();
  }

  /// إجابة سؤال تصنيف الأصناف (ABC وسرعة الدوران والراكد).
  String _itemClasses() {
    final classes = _report?.classification;
    if (classes == null || classes.isEmpty) {
      return 'تصنيف الأصناف يبدأ العمل مع أول فاتورة تحتوي أصنافاً — '
          'يقسم أصنافك ثلاث فئات حسب مبدأ باريتو: A التي تصنع معظم '
          'إيرادك، B المتوسطة، C الهامشية، ويكشف الراكد منها.';
    }
    final pctA = (classes.shareA * 100).round();
    final pctB = (classes.shareB * 100).round();
    final pctC = (classes.shareC * 100).round();
    final buf = StringBuffer(
      'تصنيف أصنافك حسب مبدأ باريتو (ABC):\n\n'
      '• الفئة A (الأعلى إيراداً): ${classes.countA} صنف تصنع '
      '$pctA% من الإيراد\n'
      '• الفئة B (متوسطة): ${classes.countB} صنف — $pctB%\n'
      '• الفئة C (هامشية): ${classes.countC} صنف — $pctC%\n\n',
    );
    final aItems = classes.items.where((e) => e.abc == ItemAbcClass.a).take(3);
    if (aItems.isNotEmpty) {
      buf.write('أعلى الأصناف إيراداً:\n');
      var rank = 1;
      for (final e in aItems) {
        buf.write(
          '$rank. ${e.label}: ${money(e.revenue)} '
          '(${(e.revenueShare * 100).round()}%)\n',
        );
        rank++;
      }
    }
    final fast = classes.items
        .where((e) => e.speed == TurnoverSpeed.fast)
        .take(3);
    if (fast.isNotEmpty) {
      buf.write(
        '\nأسرع الأصناف دوراناً: '
        '${fast.map((e) => e.label).join('، ')}.\n',
      );
    }
    if (classes.deadLabels.isNotEmpty) {
      buf.write(
        '\n⚠ أصناف راكدة لم تُبع منذ 45 يوماً أو أكثر: '
        '${classes.deadLabels.join('، ')} — راجع أسعارها أو '
        'فعّلها بعرض جديد أو أوقف شراءها.',
      );
    }
    return buf.toString();
  }

  /// إجابة سؤال النمط الأسبوعي (أي يوم أنشط).
  String _weekdayBest() {
    final pattern = _report?.weekday;
    if (pattern == null) {
      return 'النمط الأسبوعي يحتاج فواتير في آخر 12 أسبوعاً — بمجرد '
          'صدورها سأخبرك أي أيام الأسبوع يتركز فيها نشاطك لتخطيط '
          'عروضك ومتابعاتك.';
    }
    final top3 = [...pattern.days]
      ..sort((a, b) => b.revenue.compareTo(a.revenue));
    final buf = StringBuffer(
      'توزيع نشاطك على أيام الأسبوع '
      '(آخر ${pattern.windowDays} يوماً — قوة النمط: '
      '${pattern.strengthLabel}):\n\n',
    );
    var rank = 1;
    for (final d in top3.take(3)) {
      buf.write(
        '$rank. ${d.label}: ${money(d.revenue)} '
        '(${(d.share * 100).round()}% • ${d.invoices} فاتورة)\n',
      );
      rank++;
    }
    buf.write('\n${pattern.summary}');
    return buf.toString();
  }

  /// إزالة الأصفار البادئة من سلسلة أرقام.
  static String _stripLeadingZeros(String s) {
    final stripped = s.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    return stripped.isEmpty ? '0' : stripped;
  }

  String _help() {
    return 'أنا مساعدك الذكي — أحلل فواتيرك محلياً على جهازك وأجيب '
        'فوراً، وأستطيع أيضاً تنفيذ أوامر مباشرة. جرّب:\n\n'
        '• "كم مبيعاتي هذا الشهر؟"\n'
        '• "كم المتبقي غير المحصّل؟"\n'
        '• "ما التدفق النقدي المتوقع؟" — توقع تحصيل 4 أسابيع\n'
        '• "من عملائي المميزين؟" — نقاط العملاء والمخاطر\n'
        '• "ما أصناف التي تُباع معاً؟" — البيع المتقاطع\n'
        '• "ما توصيات التسعير؟" — تحليل الأسعار\n'
        '• "هل توجد فجوات في الترقيم؟" — تدقيق المحذوفات\n'
        '• "ما أعمار ديوني؟"\n'
        '• "ما أصنافي الأكثر ربحية؟"\n'
        '• "أي يوم أنشط في الأسبوع؟"\n'
        '• "ما المتوقع للشهر القادم؟"\n'
        '• "حوّل عرض QTN-0001" — تحويل فوري إلى فاتورة\n'
        '• "كشف حساب مؤسسة النور" — كشف حساب أي عميل\n'
        '• "افتح التقارير المحاسبية" — مركز التقارير\n'
        '• "صدّر تقرير الذكاء" — تقرير أسبوعي PDF\n\n'
        'كل حساباتي تجري داخل جهازك ولا يخرج منها أي شيء للإنترنت.';
  }

  // ---------- أدوات مساعدة ----------

  List<InvoiceDoc> _invoicesInMonth(int year, int month) => _docs
      .where(
        (d) =>
            d.docType == DocType.invoice &&
            d.date.year == year &&
            d.date.month == month,
      )
      .toList();

  String? _topClientIn(List<InvoiceDoc> invoices) {
    InvoiceDoc? best;
    for (final d in invoices) {
      if (best == null || d.grandTotal > best.grandTotal) best = d;
    }
    final name = best?.clientName.trim();
    if (best == null || name == null || name.isEmpty) return null;
    return '$name (${money(best.grandTotal)})';
  }

  String? _oldestUnpaid() {
    InvoiceDoc? oldest;
    for (final d in _docs) {
      if (d.docType != DocType.invoice) continue;
      if (d.remaining <= 0) continue;
      if (oldest == null || d.date.isBefore(oldest.date)) oldest = d;
    }
    if (oldest == null) return null;
    final days = _now.difference(oldest.date).inDays;
    return '${oldest.docNumber} للعميل '
        '${oldest.clientName.trim().isEmpty ? 'غير مسمى' : oldest.clientName.trim()} '
        '(${money(oldest.remaining)} • $days يوماً)';
  }
}

/// تنسيق كمية خفيف داخل المساعد.
String fmtQtyEngine(double v) {
  if (v == v.roundToDouble()) return v.toInt().toString();
  return v.toStringAsFixed(2);
}
