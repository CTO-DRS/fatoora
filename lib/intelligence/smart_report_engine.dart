/// محرك التقرير الذكي الشامل (نقي دون Flutter) — دفعة v0.3.13.
///
/// يغلق بند «توليد التقارير الذكية» من الاقتراحات المعتمدة: تقرير
/// أعمال كامل يُجمَّع من محركات المشروع المختبرة **دون إعادة تنفيذ أي
/// حساب** — الملخص التنفيذي من مؤشرات الأداء والصحة والمركز، الوضع
/// المالي من المؤشرات نفسها، الأعمار من [AgingEngine] بعملاتها ولا
/// تجمع عبرها أبداً، الاتجاه والتنبؤ من [ForecastResult]، الأعلى من
/// إحصاءات التحليلات، التنبيهات من [AlertReport]، والمتابعة الاستباقية
/// من [ProactiveReport] — ثم توصيات مرقمة كل واحدة مرتبطة ببيانها
/// المصدر. حتمي بالكامل: ترتيب ثابت للأقسام والأسطر، ومعرفات مستقرة،
/// ولا قيم افتراضية مبتكرة ولا إيجابيات زائفة (القسم الفارغ يقول
/// «لا توجد بيانات» بنصه العربي الصريح). عرض ونسخ ومشاركة فقط —
/// لا حفظ صامت أبداً.
library;

import '../models/invoice.dart';
import 'aging_engine.dart';
import 'alert_center_engine.dart';
import 'health_engine.dart';
import 'models.dart';
import 'proactive_engine.dart';
import 'text_utils.dart';

/// خطورة قسم في التقرير — تعكس خطورة محركه الأم كما هي، دون عتبات
/// جديدة مبتكرة في هذا المحرك.
enum SmartReportSeverity { ok, info, warning, critical }

extension SmartReportSeverityX on SmartReportSeverity {
  /// التسمية العربية المعروضة.
  String get label {
    switch (this) {
      case SmartReportSeverity.ok:
        return 'سليم';
      case SmartReportSeverity.info:
        return 'معلومة';
      case SmartReportSeverity.warning:
        return 'تحذير';
      case SmartReportSeverity.critical:
        return 'حرج';
    }
  }

  /// ترتيب الخطورة من الأشد (للعدّادات والعرض).
  int get order {
    switch (this) {
      case SmartReportSeverity.critical:
        return 0;
      case SmartReportSeverity.warning:
        return 1;
      case SmartReportSeverity.info:
        return 2;
      case SmartReportSeverity.ok:
        return 3;
    }
  }
}

/// قسم واحد في التقرير الذكي الشامل.
class SmartReportSection {
  const SmartReportSection({
    required this.id,
    required this.title,
    required this.severity,
    required this.lines,
  });

  /// معرف مستقر («summary» مثلاً) يثبت عبر التحديثات.
  final String id;
  final String title;
  final SmartReportSeverity severity;

  /// الأسطر الجاهزة للعرض — كل سطر جملة عربية كاملة.
  final List<String> lines;

  bool get isEmpty => lines.isEmpty;
}

/// التقرير الذكي الشامل الكامل.
class SmartReport {
  const SmartReport({
    required this.sections,
    required this.generatedAt,
    this.noData = false,
  });

  /// الأقسام بترتيبها الثابت: الملخص ثم المالي ثم الأعمار ثم
  /// الاتجاه ثم الأعلى ثم التنبيهات ثم المتابعة ثم التوصيات.
  final List<SmartReportSection> sections;
  final DateTime generatedAt;

  /// لا بيانات أعمال بعد — حارس صريح بدل أقسام فارغة مصمتة.
  final bool noData;

  bool get isEmpty =>
      noData || sections.isEmpty || sections.every((s) => s.lines.isEmpty);

  int get criticalCount =>
      sections.where((s) => s.severity == SmartReportSeverity.critical).length;
  int get warningCount =>
      sections.where((s) => s.severity == SmartReportSeverity.warning).length;
  int get okCount =>
      sections.where((s) => s.severity == SmartReportSeverity.ok).length;

  /// أسوأ خطورة في التقرير (لملخص الواجهة).
  SmartReportSeverity get worst {
    var out = SmartReportSeverity.ok;
    for (final s in sections) {
      if (s.severity.order < out.order) out = s.severity;
    }
    return out;
  }

  /// النص العربي الكامل الجاهز للنسخ والمشاركة — حتمي: نفس
  /// المدخلات تعطي نفس النص بايتاً بايتاً.
  String toPlainText() {
    final buf = StringBuffer();
    buf.write('التقرير الذكي الشامل — ${_stampAt(generatedAt)}');
    for (final s in sections) {
      if (s.isEmpty) continue;
      buf.write('\n\n■ ${s.title} [${s.severity.label}]');
      for (final line in s.lines) {
        buf.write('\n• $line');
      }
    }
    buf.write(
      '\n\nمُولَّد محلياً من تطبيق فاتورة — عرض فقط، والتسجيل '
      'والتعديل بيد المستخدم من شاشاته الأم.',
    );
    return buf.toString();
  }
}

/// محرك التقرير الذكي الشامل (دوال ثابتة بلا حالة).
class SmartReportEngine {
  SmartReportEngine._();

  /// أقصى عدد أسطر مذكورة لكل قائمة داخل القسم (عينات لا تجميع).
  static const int maxSamples = 3;

  /// بناء التقرير من المدخلات الجاهزة.
  ///
  /// كل المدخلات مخرجات محركات قائمة تُمرر كما تنتجها الواجهة:
  /// [kpis] من محرك التحليلات، [health] من فحص الصحة الشامل،
  /// [alerts] من مركز التنبيهات، [aging] من أعمار الديون،
  /// [forecast] من التنبؤ، [proactive] من التحليل الاستباقي،
  /// و[topClients]/[topItems] من إحصاءات التحليلات مرتبة كما هي.
  /// [now] يُمرر للاختبارات وإلا اللحظة الحالية. لا حساب جديد ولا
  /// عتبات جديدة — فقط تركيب وصياغة عربية حتمية.
  static SmartReport build({
    required List<InvoiceDoc> docs,
    required Kpis kpis,
    HealthReport? health,
    AlertReport? alerts,
    AgingReport? aging,
    ForecastResult? forecast,
    ProactiveReport? proactive,
    List<TopClientStats> topClients = const [],
    List<TopItemStats> topItems = const [],
    int topLimit = maxSamples,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();

    // ---------- لا بيانات بعد: حارس صريح بلا إيجابيات زائفة ----------
    if (kpis.docsCount == 0 && docs.isEmpty) {
      return SmartReport(
        generatedAt: at,
        noData: true,
        sections: [
          const SmartReportSection(
            id: 'summary',
            title: 'الملخص التنفيذي',
            severity: SmartReportSeverity.info,
            lines: [
              'لا توجد بيانات بعد ليدخلها التقرير. أنشئ أول مستند '
                  'وسيتولد التقرير فوراً بكل أقسامه.',
            ],
          ),
        ],
      );
    }

    final sections = <SmartReportSection>[
      _summary(kpis, health, alerts),
      _financial(kpis, docs),
      _aging(aging),
      _trend(forecast, kpis),
      _tops(topClients, topItems, topLimit, docs),
      _alerts(alerts),
      _followup(proactive),
      _recommendations(alerts, aging, proactive, health, forecast, topLimit),
    ];
    return SmartReport(sections: sections, generatedAt: at);
  }

  // ==================== 1) الملخص التنفيذي ====================

  static SmartReportSection _summary(
    Kpis k,
    HealthReport? health,
    AlertReport? alerts,
  ) {
    final lines = <String>[];
    var severity = SmartReportSeverity.ok;

    lines.add(
      '${k.docsCount} مستنداً في السجل '
      '(${k.invoicesCount} فاتورة و${k.quotationsCount} عرض سعر)، '
      'إجمالي الفوترة ${fmtMoneyEngine(k.revenueTotal)} '
      'ومتوسط الفاتورة ${fmtMoneyEngine(k.avgInvoiceValue)}.',
    );
    final ratePct = (k.collectionRate * 100).toStringAsFixed(1);
    lines.add(
      'نسبة التحصيل $ratePct% — المتبقي غير المسدد '
      '${fmtMoneyEngine(k.outstanding)}.',
    );
    if (health != null) {
      lines.add(
        'درجة صحة البيانات ${health.score}/100 '
        '(${health.errors} خطأ و${health.warnings} تحذير).',
      );
    }
    if (alerts != null && !alerts.isEmpty) {
      lines.add(
        'التنبيهات التشغيلية: ${alerts.criticalCount} حرجة، '
        '${alerts.warningCount} تحذير، ${alerts.infoCount} معلومة — '
        'التفصيل في قسم التنبيهات أدناه.',
      );
    } else {
      lines.add('لا تنبيهات تشغيلية قائمة — الحالة سليمة.');
    }
    if (health != null && health.errors > 0) {
      severity = SmartReportSeverity.critical;
    } else if ((alerts != null && alerts.criticalCount > 0) ||
        (health != null && health.warnings > 0)) {
      severity = SmartReportSeverity.warning;
    } else {
      severity = SmartReportSeverity.info;
    }
    return SmartReportSection(
      id: 'summary',
      title: 'الملخص التنفيذي',
      severity: severity,
      lines: lines,
    );
  }

  // ==================== 2) الوضع المالي ====================

  static SmartReportSection _financial(Kpis k, List<InvoiceDoc> docs) {
    final lines = <String>[];
    lines.add(
      'المحصّل فعلياً ${fmtMoneyEngine(k.collected)} من إجمالي '
      '${fmtMoneyEngine(k.revenueTotal)}، والمتبقي '
      '${fmtMoneyEngine(k.outstanding)}.',
    );
    lines.add(
      'حالة السداد: ${k.paidCount} مسددة بالكامل، '
      '${k.partialCount} جزئية، ${k.unpaidCount} غير مسددة، '
      'و${k.overdueCount} متأخرة بمبلغ '
      '${fmtMoneyEngine(k.overdueAmount)}.',
    );
    lines.add(
      'ضريبة القيمة المضافة المجمعة في الفواتير '
      '${fmtMoneyEngine(k.vatTotal)}، والخصومات الممنوحة '
      '${fmtMoneyEngine(k.discountsTotal)}.',
    );
    final currencies = _salesCurrencies(docs);
    if (currencies.length > 1) {
      lines.add(
        'تنبيه عرض: المستندات بعدة عملات (${currencies.join('، ')}) '
        'والمجاميع أعلاه قيم مذكورة لا موزونة — للتحقق لكل عملة راجع '
        'تقارير الفترة وأعمار الديون.',
      );
    }
    return SmartReportSection(
      id: 'financial',
      title: 'الوضع المالي',
      severity: SmartReportSeverity.info,
      lines: lines,
    );
  }

  // ==================== 3) أعمار الديون ====================

  static SmartReportSection _aging(AgingReport? aging) {
    final lines = <String>[];
    if (aging == null || aging.isEmpty) {
      lines.add(
        'لا توجد مبالغ متأخرة — كل الفواتير إما مسددة أو لم '
        'يستحق سدادها بعد.',
      );
      return SmartReportSection(
        id: 'aging',
        title: 'أعمار الديون',
        severity: SmartReportSeverity.ok,
        lines: lines,
      );
    }
    // الشرائح بترتيب الأسوأ كما في المحرك الأم.
    const buckets = [
      AgingBucket.d90plus,
      AgingBucket.d90,
      AgingBucket.d60,
      AgingBucket.d30,
      AgingBucket.current,
    ];
    for (final b in buckets) {
      final amounts = aging.amountsForBucket(b);
      if (amounts.isEmpty) continue;
      final currencies = amounts.keys.toList()..sort();
      for (final c in currencies) {
        lines.add(
          '${b.label}: ${fmtMoneyEngine(amounts[c])} ${c.trim()} '
          '(المجاميع لكل عملة منفصلة أبداً).',
        );
      }
    }
    final oldest = aging.docs.first;
    final oldestCur = oldest.doc.currencySuffix.trim();
    final oldestCurStr = oldestCur.isEmpty ? '' : ' $oldestCur';
    lines.add(
      'أقدم مستند غير مسدد: ${oldest.doc.docNumber} للعميل '
      '«${oldest.doc.clientName}» في شريحة «${oldest.bucket.label}» '
      'منذ ${oldest.ageDays} يوماً '
      '(${fmtMoneyEngine(oldest.remaining)}$oldestCurStr).',
    );
    // الخطورة من المحرك الأم كما هي: المتأخر (تجاوز الموعد) مرجع
    // الخطورة — 90+ حرجة وإلا تحذير، وبلا متأخرات فالمتبقي الحالي
    // معلومة لا تحذير (القاعدة نفسها في مركز التنبيهات).
    final overdue = aging.docs.where((e) => e.ageDays > 0).toList();
    if (overdue.isEmpty) {
      return SmartReportSection(
        id: 'aging',
        title: 'أعمار الديون',
        severity: SmartReportSeverity.info,
        lines: lines,
      );
    }
    final worst = overdue.first.bucket;
    final severity = (worst == AgingBucket.d90plus || worst == AgingBucket.d90)
        ? SmartReportSeverity.critical
        : SmartReportSeverity.warning;
    return SmartReportSection(
      id: 'aging',
      title: 'أعمار الديون',
      severity: severity,
      lines: lines,
    );
  }

  // ==================== 4) الاتجاه والتنبؤ ====================

  static SmartReportSection _trend(ForecastResult? f, Kpis k) {
    final lines = <String>[];
    if (f == null || f.history.isEmpty) {
      lines.add(
        'لا توجد سلسلة شهرية كافية للاتجاه بعد — يُبنى الاتجاه '
        'والتنبؤ تلقائياً مع تراكم الفواتير على أشهر متتالية.',
      );
      return SmartReportSection(
        id: 'trend',
        title: 'الاتجاه والتنبؤ',
        severity: SmartReportSeverity.info,
        lines: lines,
      );
    }
    final last = f.history.length > 3
        ? f.history.sublist(f.history.length - 3)
        : f.history;
    for (final p in last) {
      lines.add(
        '${p.labelWithYear}: ${fmtMoneyEngine(p.revenue)} '
        'عبر ${p.invoices} فاتورة.',
      );
    }
    final mom = k.momGrowthPct;
    if (mom != null) {
      final dir = mom >= 0 ? 'نمو' : 'انخفاض';
      lines.add(
        'الشهر الحالي مقابل السابق: $dir بنسبة '
        '${mom.abs().toStringAsFixed(1)}%.',
      );
    }
    lines.add(
      'التنبؤ لشهر ${f.nextPoint.labelWithYear}: '
      '${fmtMoneyEngine(f.forecastValue)} '
      '(نطاق ${fmtMoneyEngine(f.lower)} إلى '
      '${fmtMoneyEngine(f.upper)}) بثقة ${f.confidenceLabel} — '
      '${f.methodNote}.',
    );
    return SmartReportSection(
      id: 'trend',
      title: 'الاتجاه والتنبؤ',
      severity: SmartReportSeverity.info,
      lines: lines,
    );
  }

  // ==================== 5) أعلى العملاء والأصناف ====================

  static SmartReportSection _tops(
    List<TopClientStats> clients,
    List<TopItemStats> items,
    int limit,
    List<InvoiceDoc> docs,
  ) {
    final lines = <String>[];
    final shown = clients.take(limit < 1 ? maxSamples : limit).toList();
    if (shown.isEmpty) {
      lines.add('لا توجد إحصاءات عملاء بعد.');
    } else {
      for (var i = 0; i < shown.length; i++) {
        final c = shown[i];
        lines.add(
          '${i + 1}) ${c.name}: ${c.docsCount} مستنداً بإجمالي '
          '${fmtMoneyEngine(c.total)} والمتبقي عليه '
          '${fmtMoneyEngine(c.outstanding)}.',
        );
      }
    }
    final shownItems = items.take(limit < 1 ? maxSamples : limit).toList();
    if (shownItems.isEmpty) {
      lines.add('لا توجد إحصاءات أصناف بعد.');
    } else {
      for (var i = 0; i < shownItems.length; i++) {
        final it = shownItems[i];
        final label = it.label.isEmpty ? it.code : it.label;
        lines.add(
          '${i + 1}) $label: كمية ${fmtMoneyEngine(it.quantity)} '
          'وإيراد ${fmtMoneyEngine(it.revenue)} بمتوسط سعر '
          '${fmtMoneyEngine(it.avgPrice)}.',
        );
      }
    }
    final currencies = _salesCurrencies(docs);
    if (currencies.length > 1 && (shown.isNotEmpty || shownItems.isNotEmpty)) {
      lines.add(
        'تنبيه عرض: المجاميع أعلاه من مستندات بعدة عملات '
        '(${currencies.join('، ')}) — مذكورة للترتيب والمقارنة لا '
        'للموازنة المحاسبية.',
      );
    }
    return SmartReportSection(
      id: 'tops',
      title: 'أعلى العملاء والأصناف',
      severity: SmartReportSeverity.info,
      lines: lines,
    );
  }

  // ==================== 6) التنبيهات التشغيلية ====================

  static SmartReportSection _alerts(AlertReport? alerts) {
    final lines = <String>[];
    if (alerts == null || alerts.isEmpty) {
      lines.add('لا تنبيهات — الحالة التشغيلية سليمة.');
      return SmartReportSection(
        id: 'alerts',
        title: 'التنبيهات التشغيلية',
        severity: SmartReportSeverity.ok,
        lines: lines,
      );
    }
    for (final a in alerts.alerts.take(7)) {
      lines.add(
        '[${a.severity == AlertSeverity.critical
            ? 'حرج'
            : a.severity == AlertSeverity.warning
            ? 'تحذير'
            : 'معلومة'}] ${a.title} — ${a.body}',
      );
    }
    if (alerts.alerts.length > 7) {
      lines.add(
        'و${alerts.alerts.length - 7} تنبيهاً إضافياً — التفصيل '
        'الكامل في مركز التنبيهات على لوحة القيادة.',
      );
    }
    final severity = alerts.criticalCount > 0
        ? SmartReportSeverity.critical
        : alerts.warningCount > 0
        ? SmartReportSeverity.warning
        : SmartReportSeverity.info;
    return SmartReportSection(
      id: 'alerts',
      title: 'التنبيهات التشغيلية',
      severity: severity,
      lines: lines,
    );
  }

  // ==================== 7) المتابعة الاستباقية ====================

  static SmartReportSection _followup(ProactiveReport? p) {
    final lines = <String>[];
    var any = false;
    if (p != null) {
      if (p.followUpQuotes.isNotEmpty) {
        any = true;
        final samples = p.followUpQuotes.entries
            .take(maxSamples)
            .map((e) => '${e.key} منذ ${e.value} يوماً')
            .join('، ');
        lines.add('${p.followUpQuotes.length} عرض سعر تحتاج متابعة: $samples.');
      }
      if (p.dormantCustomers.isNotEmpty) {
        any = true;
        final samples = p.dormantCustomers.entries
            .take(maxSamples)
            .map((e) => '${e.key} (${e.value} يوماً)')
            .join('، ');
        lines.add(
          '${p.dormantCustomers.length} عميل غائب عن التعامل: $samples.',
        );
      }
      if (p.expectedCollections.isNotEmpty) {
        any = true;
        lines.add(
          '${p.expectedCollections.length} تحصيل متوقع وفق متوسط تأخير '
          'كل عميل — التواريخ في الإحاطة الاستباقية.',
        );
      }
      if (p.pendingVatByCurrency.isNotEmpty) {
        any = true;
        final currencies = p.pendingVatByCurrency.keys.toList()..sort();
        for (final c in currencies) {
          lines.add(
            'ضريبة غير محصلة بعد: '
            '${fmtMoneyEngine(p.pendingVatByCurrency[c])} ${c.trim()} '
            '(فواتير بها ضريبة لم تُسدد).',
          );
        }
      }
    }
    if (!any) {
      lines.add(
        'لا بنود متابعة استباقية قائمة — لا عروض متقادمة ولا عملاء '
        'غائبين ولا ضريبة معلقة.',
      );
      return SmartReportSection(
        id: 'followup',
        title: 'المتابعة الاستباقية',
        severity: SmartReportSeverity.ok,
        lines: lines,
      );
    }
    return SmartReportSection(
      id: 'followup',
      title: 'المتابعة الاستباقية',
      severity: SmartReportSeverity.info,
      lines: lines,
    );
  }

  // ==================== 8) التوصيات ====================

  static SmartReportSection _recommendations(
    AlertReport? alerts,
    AgingReport? aging,
    ProactiveReport? proactive,
    HealthReport? health,
    ForecastResult? forecast,
    int limit,
  ) {
    final lines = <String>[];
    if (aging != null && aging.docs.isNotEmpty) {
      final worst = aging.docs.first;
      lines.add(
        'ابدأ التحصيل بأقدم مستند ${worst.doc.docNumber} للعميل '
        '«${worst.doc.clientName}» منذ ${worst.ageDays} يوماً — '
        'المتابعة من أعمار الديون في مركز التقارير.',
      );
    }
    if (proactive != null && proactive.followUpQuotes.isNotEmpty) {
      final first = proactive.followUpQuotes.entries.first;
      lines.add(
        'تابع عرض السعر ${first.key} المتقادم منذ ${first.value} يوماً '
        'وقيّم تحويله إلى فاتورة.',
      );
    }
    if (proactive != null && proactive.dormantCustomers.isNotEmpty) {
      final first = proactive.dormantCustomers.entries.first;
      lines.add(
        'تواصل مع العميل الغائب «${first.key}» — لم يتعامل منذ '
        '${first.value} يوماً رغم وجود سجل سابق.',
      );
    }
    if (health != null && health.errors > 0) {
      lines.add(
        'أصلح ${health.errors} خطأ في سلامة البيانات قبل إصدار أي '
        'قوائم مالية — الأخطاء تعني أرقاماً لا تتوازن.',
      );
    } else if (health != null && health.warnings > 0) {
      lines.add(
        'راجع ${health.warnings} تحذيراً في فحص الصحة — لا تمنع العمل '
        'لكنها تضعف موثوقية التقارير.',
      );
    }
    if (alerts != null) {
      final backup = alerts.alerts.where((a) => a.id == 'backup_due');
      if (backup.isNotEmpty) {
        lines.add(
          'النسخة الاحتياطية مستحقة وفق الجدولة — شغّلها من الإعدادات '
          'قبل أي عملية إدخال كبيرة.',
        );
      }
      final reorder = alerts.alerts.where((a) => a.id == 'reorder_stock');
      if (reorder.isNotEmpty) {
        lines.add(
          'أصناف تحت نقطة إعادة الطلب — حضّر أمر الشراء من شاشة '
          'المخزون قبل نفاد الرصيد.',
        );
      }
    }
    if (forecast != null && forecast.confidenceLabel == 'منخفضة') {
      lines.add(
        'ثقة التنبؤ منخفضة — خذ القرارات الموسمية على النطاق '
        '(${fmtMoneyEngine(forecast.lower)} إلى '
        '${fmtMoneyEngine(forecast.upper)}) لا على القيمة المفردة.',
      );
    }
    if (lines.isEmpty) {
      lines.add(
        'لا توصيات إضافية — المؤشرات الحالية سليمة، وتابع دورية '
        'النسخ الاحتياطي والتحصيل كالمعتاد.',
      );
      return SmartReportSection(
        id: 'recommendations',
        title: 'التوصيات',
        severity: SmartReportSeverity.ok,
        lines: lines,
      );
    }
    final hasCritical =
        (alerts != null && alerts.criticalCount > 0) ||
        (aging != null &&
            aging.docs.any(
              (e) =>
                  e.ageDays > 0 &&
                  (e.bucket == AgingBucket.d90 ||
                      e.bucket == AgingBucket.d90plus),
            ));
    final hasWarning =
        alerts != null && alerts.warningCount > 0 ||
        (health != null && health.warnings > 0);
    return SmartReportSection(
      id: 'recommendations',
      title: 'التوصيات',
      severity: hasCritical
          ? SmartReportSeverity.critical
          : hasWarning
          ? SmartReportSeverity.warning
          : SmartReportSeverity.info,
      lines: lines,
    );
  }

  // ==================== مساعدات خاصة ====================

  /// عملات مستندات البيع الموجودة مرتبة — للتحذيرات العرضية فقط.
  static List<String> _salesCurrencies(List<InvoiceDoc> docs) {
    final set = <String>{};
    for (final d in docs) {
      if (d.docType == DocType.invoice && !d.isDraft) {
        final c = d.currencySuffix.trim();
        if (c.isNotEmpty) set.add(c);
      }
    }
    final out = set.toList()..sort();
    return out;
  }
}

/// ختم زمني حتمي بصيغة YYYY-MM-DD HH:MM — دالة على مستوى المكتبة
/// لتصل إليها SmartReport.toPlainText بلا اعتماد بين الصنفين.
String _stampAt(DateTime t) {
  final m = t.month.toString().padLeft(2, '0');
  final d = t.day.toString().padLeft(2, '0');
  final hh = t.hour.toString().padLeft(2, '0');
  final mm = t.minute.toString().padLeft(2, '0');
  return '${t.year}-$m-$d $hh:$mm';
}
