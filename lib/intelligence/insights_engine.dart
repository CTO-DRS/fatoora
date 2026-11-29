/// محرك الرؤى الذكية: يولد ملاحظات عربية جاهزة للعرض من المؤشرات
/// والشذوذ، ويحسب مؤشر صحة النشاط (0-100) من أربعة مكونات موزونة.
library;

import '../models/invoice.dart';
import 'math_utils.dart';
import 'models.dart';
import 'text_utils.dart';

/// محرك الرؤى (دوال ثابتة بلا حالة).
class InsightsEngine {
  InsightsEngine._();

  /// أوزان مكونات مؤشر الصحة (مجموعها 1).
  static const double _wCollection = 0.35;
  static const double _wGrowth = 0.25;
  static const double _wActivity = 0.20;
  static const double _wQuality = 0.20;

  /// مؤشر صحة النشاط من أربعة مكونات:
  /// التحصيل (35%)، اتجاه النمو (25%)، النشاط الشهري (20%)،
  /// واكتمال بيانات الفواتير (20%).
  static HealthScore health(
    Kpis kpis,
    List<InvoiceDoc> invoices,
    DateTime now,
  ) {
    // 1) التحصيل: نسبة المحصّل من إجمالي الفوترة.
    final collectionPart = clamp01(kpis.collectionRate);

    // 2) النمو: صفر % نمو = 0.5، وكل +/-50% تدفع للطرفين.
    final growthPart = kpis.momGrowthPct == null
        ? 0.5
        : clamp01(0.5 + kpis.momGrowthPct! / 100);

    // 3) النشاط: 8 فواتير في آخر 30 يوماً تعني نشاطاً كاملاً.
    final recent = invoices
        .where(
          (d) =>
              now.difference(d.date).inDays >= 0 &&
              now.difference(d.date).inDays <= 30,
        )
        .length;
    final activityPart = clamp01(recent / 8);

    // 4) جودة البيانات: فواتير باسم عميل وصنف واحد على الأقل.
    var complete = 0;
    for (final d in invoices) {
      if (d.clientName.trim().isNotEmpty && d.itemsCount > 0) complete++;
    }
    final qualityPart = invoices.isEmpty
        ? 0.0
        : clamp01(complete / invoices.length);

    final total =
        _wCollection * collectionPart +
        _wGrowth * growthPart +
        _wActivity * activityPart +
        _wQuality * qualityPart;
    final score = (total * 100).round();
    final label = score >= 85
        ? 'ممتاز'
        : score >= 70
        ? 'جيد'
        : score >= 50
        ? 'مقبول'
        : 'يحتاج تحسين';

    return HealthScore(
      score: score,
      label: label,
      collectionPart: collectionPart,
      growthPart: growthPart,
      activityPart: activityPart,
      qualityPart: qualityPart,
    );
  }

  /// توليد الرؤى مرتبة من الأهم للأقل.
  /// [classification] و[weekday] اختيارية (تُمرران من المحرك الرئيسي
  /// في 1.4 لتوليد رؤى التصنيف والنمط الأسبوعي).
  static List<Insight> build({
    required Kpis kpis,
    required List<InvoiceDoc> invoices,
    required List<InvoiceDoc> allDocs,
    required List<Insight> anomalies,
    required HealthScore? health,
    required DateTime now,
    ItemClassReport? classification,
    WeekdayPattern? weekday,
  }) {
    final out = <Insight>[];

    // 1) لا بيانات بعد.
    if (kpis.invoicesCount == 0) {
      out.add(
        Insight(
          id: 'no_invoices',
          severity: InsightSeverity.info,
          title: 'ابدأ بإصدار فواتيرك الأولى',
          body:
              'محرك الذكاء يحلل الفواتير تلقائياً بمجرد إصدارها: '
              'الإيرادات، التحصيل، أفضل العملاء والأصناف، والتنبؤ '
              'بالشهر القادم. أضف فاتورة واحدة وستبدأ الرؤى بالظهور.',
          icon: 'auto_awesome',
        ),
      );
      out.addAll(anomalies);
      return out;
    }

    // 2) متأخرات السداد (الأخطر مالياً).
    if (kpis.overdueCount > 0) {
      out.add(
        Insight(
          id: 'overdue',
          severity: InsightSeverity.critical,
          title: 'مستحقات متأخرة تتجاوز 30 يوماً',
          body:
              'لديك ${kpis.overdueCount} فاتورة غير مسددة مر على تاريخها '
              'أكثر من 30 يوماً بإجمالي ${money(kpis.overdueAmount)}. '
              'يُنصح بالتواصل مع العملاء المعنيين لتحصيلها قبل تضخمها.',
          icon: 'schedule',
        ),
      );
    }

    // 3) نسبة تحصيل منخفضة.
    if (kpis.outstanding > 0 && kpis.collectionRate < 0.6) {
      final pct = (kpis.collectionRate * 100).round();
      out.add(
        Insight(
          id: 'low_collection',
          severity: InsightSeverity.warning,
          title: 'نسبة التحصيل منخفضة',
          body:
              'حصلت على $pct% فقط من قيمة فواتيرك حتى الآن، والمتبقي '
              '${money(kpis.outstanding)}. جرّب تقديم حوافز سداد مبكر '
              'أو متابعة الفواتير الجزئية أسبوعياً.',
          icon: 'trending_down',
        ),
      );
    }

    // 4) اتجاه الإيرادات.
    final g = kpis.momGrowthPct;
    if (g != null) {
      if (g >= 15) {
        out.add(
          Insight(
            id: 'growth_up',
            severity: InsightSeverity.success,
            title: 'نمو رائع في الإيرادات',
            body:
                'إيراد هذا الشهر ${money(kpis.currentMonthRevenue)} '
                'أعلى بنسبة ${g.round()}% من الشهر الماضي '
                '(${money(kpis.previousMonthRevenue)}). حافظ على الزخم '
                'وارفع أسعارك تدريجياً إن كان الطلب قوياً.',
            icon: 'trending_up',
          ),
        );
      } else if (g <= -15) {
        out.add(
          Insight(
            id: 'growth_down',
            severity: InsightSeverity.warning,
            title: 'تراجع في الإيرادات هذا الشهر',
            body:
                'الإيراد انخفض بنسبة ${g.abs().round()}% مقارنة بالشهر '
                'الماضي. راجع أصنافك الأعلى في الشهور السابقة وحاول '
                'تفعيل عروض أسعار جديدة لعملائك الحاليين.',
            icon: 'trending_down',
          ),
        );
      }
    }

    // 5) تركّز المخاطر على عميل واحد.
    if (kpis.invoicesCount >= 6) {
      final top = _topClientShare(invoices);
      if (top != null && top.$2 >= 0.5) {
        final pct = (top.$2 * 100).round();
        out.add(
          Insight(
            id: 'client_concentration',
            severity: InsightSeverity.warning,
            title: 'تركّز إيرادك على عميل واحد',
            body:
                '$pct% من إيرادك مصدره "${top.$1}". تنويع العملاء '
                'يقلل خطر تقلب الدخل؛ استهدف فتح 2-3 عملاء جدد هذا '
                'الشهر.',
            icon: 'pie_chart',
          ),
        );
      }
    }

    // 6) عروض أسعار قديمة بحاجة متابعة.
    final oldQuotes = allDocs
        .where(
          (d) =>
              d.docType == DocType.quotation &&
              now.difference(d.date).inDays > 30,
        )
        .length;
    if (oldQuotes > 0) {
      out.add(
        Insight(
          id: 'old_quotes',
          severity: InsightSeverity.info,
          title: 'عروض أسعار لم تتحول لفواتير',
          body:
              'لديك $oldQuotes عرض سعر أقدم من 30 يوماً. الأبحاث تقول '
              'إن متابعة العرض خلال أسبوع تضاعف فرص التحويل — تواصل '
              'مع عملائهم واجعلها فواتير بضغطة زر.',
          icon: 'request_quote',
        ),
      );
    }

    // 7) الضريبة المسجلة.
    if (kpis.vatTotal > 0) {
      out.add(
        Insight(
          id: 'vat_summary',
          severity: InsightSeverity.info,
          title: 'ضريبة القيمة المضافة المسجلة',
          body:
              'مجموع الضريبة في فواتيرك الحالية ${money(kpis.vatTotal)} '
              'عبر ${kpis.invoicesCount} فاتورة. احتفظ بهذا الرقم جاهزاً '
              'للإقرار الضريبي الدوري.',
          icon: 'receipt_long',
        ),
      );
    }

    // 8) كل الفواتير مسددة.
    if (kpis.outstanding <= 0 &&
        kpis.paidCount > 0 &&
        kpis.unpaidCount == 0 &&
        kpis.partialCount == 0) {
      out.add(
        Insight(
          id: 'all_paid',
          severity: InsightSeverity.success,
          title: 'تحصيل كامل — أحسنت',
          body:
              'كل فواتيرك (${kpis.paidCount}) مسددة بالكامل بدون أي '
              'متبقي. هذا أفضل مؤشر على انتظام دورة التحصيل لديك.',
          icon: 'verified',
        ),
      );
    }

    // 9) جودة بيانات ضعيفة.
    if (health != null && health.qualityPart < 0.7) {
      out.add(
        Insight(
          id: 'data_quality',
          severity: InsightSeverity.info,
          title: 'اكتمال بيانات الفواتير يحتاج انتباهاً',
          body:
              'بعض فواتيرك تنقصها اسم العميل أو الأصناف، وهذا يضعف '
              'دقة التحليل والتنبؤ. أكمل بيانات المستندات القديمة '
              'لتحصل على رؤى أدق.',
          icon: 'fact_check',
        ),
      );
    }

    // 10) رؤى الشذوذ تُضاف كما هي.
    out.addAll(anomalies);

    // 11) تصنيف الأصناف: أصناف راكدة تحتاج قراراً.
    if (classification != null && classification.deadLabels.isNotEmpty) {
      out.add(
        Insight(
          id: 'dead_items',
          severity: InsightSeverity.warning,
          title: 'أصناف راكدة بلا بيع منذ 45 يوماً أو أكثر',
          body:
              'لم تُسجل أي مبيعات لهذه الأصناف مؤخراً: '
              '${classification.deadLabels.join('، ')}. '
              'راجع أسعارها أو فعّلها بعرض سعر جديد لعملائك السابقين '
              'أو أوقف شراءها وتحرر رأس المال الراكد.',
          icon: 'inventory',
        ),
      );
    }

    // 12) تركّز الإيراد على صنف واحد.
    if (kpis.invoicesCount >= 6 &&
        classification != null &&
        classification.items.isNotEmpty) {
      final top = classification.items.first;
      if (top.revenueShare >= 0.5) {
        final pct = (top.revenueShare * 100).round();
        out.add(
          Insight(
            id: 'item_concentration',
            severity: InsightSeverity.warning,
            title: 'تركّز إيرادك على صنف واحد',
            body:
                '$pct% من إيرادك مصدره "${top.label}". طالما بقي '
                'الصنف وحده مصدر النصف، فأي تقلب فيه يهز دخلك بالكامل؛ '
                'وسّع قائمة الأصناف أو ارفع تنوع العروض.',
            icon: 'donut_large',
          ),
        );
      }
    }

    // 13) نمط أسبوعي واضح يستحق الاستغلال.
    if (weekday != null && weekday.hasPattern && weekday.best != null) {
      final pct = (weekday.best!.share * 100).round();
      out.add(
        Insight(
          id: 'weekday_pattern',
          severity: InsightSeverity.info,
          title: 'يوم ${weekday.best!.label} هو الأنشط لديك',
          body:
              'مصادر $pct% من إيراد آخر ${weekday.windowDays} يوماً '
              'تأتي من يوم ${weekday.best!.label} '
              '(${weekday.invoicesCount} فاتورة في النافذة). '
              'استغل النمط: حدد مواعيد إصدار العروض والمتابعة في هذا '
              'اليوم وحوله، وخطط الجرد لأيام الذروة.',
          icon: 'calendar_today',
        ),
      );
    }

    // ترتيب حسب الشدة ثم حد 10 رؤى.
    const order = {
      InsightSeverity.critical: 0,
      InsightSeverity.warning: 1,
      InsightSeverity.success: 2,
      InsightSeverity.info: 3,
    };
    out.sort(
      (a, b) => (order[a.severity] ?? 9).compareTo(order[b.severity] ?? 9),
    );
    if (out.length > 10) return out.sublist(0, 10);
    return out;
  }

  /// نسبة أعلى عميل من إجمالي الإيراد (اسمه ونسبته).
  static (String, double)? _topClientShare(List<InvoiceDoc> invoices) {
    if (invoices.isEmpty) return null;
    final totals = <String, double>{};
    final display = <String, String>{};
    var grand = 0.0;
    for (final d in invoices) {
      grand += d.grandTotal;
      final raw = d.clientName.trim();
      if (raw.isEmpty) continue;
      final key = normalizeArabic(raw);
      totals[key] = (totals[key] ?? 0) + d.grandTotal;
      display[key] ??= raw;
    }
    if (grand <= 0 || totals.isEmpty) return null;
    String? bestKey;
    var best = 0.0;
    for (final e in totals.entries) {
      if (e.value > best) {
        best = e.value;
        bestKey = e.key;
      }
    }
    if (bestKey == null) return null;
    return (display[bestKey] ?? bestKey, best / grand);
  }
}
