/// مركز التنبيهات الذكية (نقي دون Flutter) — دفعة v0.3.12.
///
/// يجمع أهم التنبيهات التشغيلية من المحركات النقية القائمة في تقرير
/// واحد بترتيب الخطورة، دون إعادة تنفيذ أي منطق حسابي:
/// - الديون المتأخرة: من [AgingEngine.build] — الفواتير غير المسددة
///   التي تجاوزت اليوم، مع أشدّ شريحة عمر وأمثلة أرقام المستندات،
///   دون جمع مبالغ عبر العملات إطلاقاً.
/// - سلامة البيانات: من [HealthReport] الجاهز (تُبنى بالواجهة من
///   [DataHealthEngine.check] وفحص القيود معاً) — الأخطاء ترفع
///   الخطورة إلى حرجة والتحذيرات وحدها تُبقيها تحذيراً.
/// - إعادة الطلب: من حالات [StockEngine.compute] — الأصناف التي
///   طلبت كمية إعادة طلب (reorderQty > 0).
/// - فجوات الترقيم: من [SequenceAnomalyEngine.detect] — المفقود
///   والمكرر والأرقام اليدوية خارج النمط.
/// - النسخة الاحتياطية المستحقة: قرار [BackupScheduleEngine.isDue]
///   يُمرر جاهزاً من الواجهة مع نصه العربي المألوف.
/// - عروض الأسعار المتقادمة والعملاء الغائبون: من
///   [ProactiveEngine.analyze] مباشرة لضمان الاتساق مع الإحاطة
///   الاستباقية القائمة.
///
/// كل تنبيه له معرف مستقر (لا يعاد ترتيبه عشوائياً بين التحديثات)،
/// والتقرير عرض فقط — لا يعدل أي بيانات، وكل تصحيح يبقى بيد
/// المستخدم عبر الشاشة الأم المناسبة.
library;

import '../inventory/stock_engine.dart';
import '../models/invoice.dart';
import 'aging_engine.dart';
import 'backup_schedule_engine.dart';
import 'health_engine.dart';
import 'proactive_engine.dart';
import 'sequence_anomaly_engine.dart';

/// خطورة التنبيه (الأخطر أولاً في الترتيب).
enum AlertSeverity { critical, warning, info }

/// تصنيف التنبيه — يحدد وجهة التنقل المقترحة في الواجهة.
enum AlertCategory {
  collections,
  dataHealth,
  inventory,
  numbering,
  backup,
  followUp,
}

/// تنبيه تشغيلي واحد جاهز للعرض.
class SmartAlert {
  const SmartAlert({
    required this.id,
    required this.severity,
    required this.category,
    required this.title,
    required this.body,
    this.count = 1,
    this.priority = 0,
    this.actionLabel,
  });

  /// معرف مستقر («overdue_debts» مثلاً) — يثبت عبر التحديثات.
  final String id;
  final AlertSeverity severity;
  final AlertCategory category;
  final String title;

  /// النص العربي الكامل — أسباب وأمثلة ووجهة المتابعة.
  final String body;

  /// عدد العناصر وراء التنبيه (عدد الفواتير أو الأصناف...).
  final int count;

  /// الأولوية داخل الخطورة نفسها (الأعلى أولاً).
  final int priority;

  /// عنوان زر المتابعة المقترح (اختياري).
  final String? actionLabel;
}

/// تقرير مركز التنبيهات الكامل.
class AlertReport {
  const AlertReport({required this.alerts, required this.generatedAt});

  /// التنبيهات مرتبة: الحرجة أولاً ثم التحذيرات فالمعلومات،
  /// وداخل الخطورة نفسها بالأولوية ثم المعرف للثبات.
  final List<SmartAlert> alerts;
  final DateTime generatedAt;

  bool get isEmpty => alerts.isEmpty;

  int get criticalCount =>
      alerts.where((a) => a.severity == AlertSeverity.critical).length;
  int get warningCount =>
      alerts.where((a) => a.severity == AlertSeverity.warning).length;
  int get infoCount =>
      alerts.where((a) => a.severity == AlertSeverity.info).length;

  /// أشد تنبيه (null إن كان المركز فارغاً).
  SmartAlert? get top => isEmpty ? null : alerts.first;
}

/// محرك مركز التنبيهات (دوال ثابتة بلا حالة).
class AlertCenterEngine {
  AlertCenterEngine._();

  /// أقصى عدد أسماء/أرقام مذكورة في جسم التنبيه الواحد.
  static const int maxBodySamples = 3;

  /// أقصى فجوات مذكورة في جسم فجوات الترقيم.
  static const int maxGapSamples = 2;

  /// بناء التقرير من المدخلات الجاهزة.
  ///
  /// [health] تقرير الصحة الكامل كما تبنينه الواجهة (المستندات +
  /// القيود + المكرر + المصروفات)، و[stock] حالات المخزون من
  /// [StockEngine.compute]، وقرار النسخ الاحتياطي يُمرر جاهزاً
  /// ([backupDue] + نصه [backupDueText]) لأن القراءة من التفضيلات
  /// عمل الواجهة. [now] يُمرر للاختبارات وإلا اللحظة الحالية.
  static AlertReport build({
    required List<InvoiceDoc> docs,
    HealthReport? health,
    List<StockStatus> stock = const [],
    bool backupDue = false,
    String? backupDueText,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final alerts = <SmartAlert>[];

    // ---------- 1) الديون المتأخرة ----------
    final aging = AgingEngine.build(docs, now: at);
    final overdue = aging.docs
        .where((e) => e.remaining > 0 && e.ageDays > 0)
        .toList();
    if (overdue.isNotEmpty) {
      final worst = overdue.first;
      final severe =
          worst.bucket == AgingBucket.d90 ||
          worst.bucket == AgingBucket.d90plus;
      final samples = overdue
          .take(maxBodySamples)
          .map((e) => e.doc.docNumber)
          .join('، ');
      final currencies = overdue.map((e) => e.doc.currencySuffix).toSet();
      final currencyNote = currencies.length > 1
          ? ' بعدة عملات (${currencies.join('، ')})'
          : '';
      alerts.add(
        SmartAlert(
          id: 'overdue_debts',
          severity: severe ? AlertSeverity.critical : AlertSeverity.warning,
          category: AlertCategory.collections,
          title: 'ديون متأخرة تحتاج تحصيلاً',
          body:
              '${overdue.length} مستند بيع غير مسدد تجاوز موعده'
              '$currencyNote، وأشدّها في شريحة «${worst.bucket.label}» '
              '(منذ ${worst.ageDays} يوماً). أمثلة: $samples. '
              'المتابعة من مركز التقارير ← أعمار الديون، أو أرسل رسالة '
              'ودية للعميل.',
          count: overdue.length,
          priority: severe ? 90 : 70,
          actionLabel: 'أعمار الديون',
        ),
      );
    }

    // ---------- 2) سلامة البيانات ----------
    if (health != null) {
      final errors = health.issues
          .where((i) => i.level == HealthLevel.error)
          .toList();
      final warnings = health.issues
          .where((i) => i.level == HealthLevel.warning)
          .toList();
      if (errors.isNotEmpty || warnings.isNotEmpty) {
        final samples = (errors.isEmpty ? warnings : errors)
            .take(maxBodySamples)
            .map((i) => i.message)
            .join(' — ');
        final critical = errors.isNotEmpty;
        alerts.add(
          SmartAlert(
            id: 'data_health',
            severity: critical ? AlertSeverity.critical : AlertSeverity.warning,
            category: AlertCategory.dataHealth,
            title: critical
                ? 'أخطاء في سلامة البيانات'
                : 'ملاحظات في سلامة البيانات',
            body: critical
                ? '${errors.length} خطأ${warnings.isEmpty ? '' : ' و'
                                '${warnings.length} تحذير'} في فحص الصحة: $samples. '
                      'الأخطاء تعني أرقاماً لا تتوازن أو مبالغ غير صالحة — '
                      'راجعها قبل إصدار قوائم مالية.'
                : '${warnings.length} تحذير في فحص الصحة: $samples. '
                      'التحذيرات لا تمنع العمل لكنها تضعف موثوقية التقارير.',
            count: errors.length + warnings.length,
            priority: critical ? 85 : 60,
            actionLabel: 'فحص الصحة',
          ),
        );
      }
    }

    // ---------- 3) إعادة الطلب ----------
    final reorder = stock.where((s) => s.reorderQty > 0).toList()
      ..sort((a, b) => b.reorderQty.compareTo(a.reorderQty));
    if (reorder.isNotEmpty) {
      final names = reorder
          .take(maxBodySamples)
          .map((s) => s.name.isEmpty ? s.key : s.name)
          .join('، ');
      alerts.add(
        SmartAlert(
          id: 'reorder_stock',
          severity: AlertSeverity.warning,
          category: AlertCategory.inventory,
          title: 'أصناف تحت نقطة إعادة الطلب',
          body:
              '${reorder.length} صنف وصل تحت حد إعادة الطلب: $names. '
              'حضّر أمر شراء من شاشة المخزون قبل نفاد الرصيد.',
          count: reorder.length,
          priority: 55,
          actionLabel: 'المخزون',
        ),
      );
    }

    // ---------- 4) فجوات الترقيم ----------
    final gaps = SequenceAnomalyEngine.detect(docs)
        .where((g) => g.hasIssues)
        .toList();
    if (gaps.isNotEmpty) {
      final parts = gaps
          .take(maxGapSamples)
          .map((g) {
            final missing = g.missing.isEmpty
                ? ''
                : ' مفقود: ${g.missing.take(maxBodySamples).join('، ')}';
            final dup = g.duplicates.isEmpty
                ? ''
                : ' مكرر: ${g.duplicates.take(maxBodySamples).join('، ')}';
            return '${g.prefix}: ${g.hint}$missing$dup';
          })
          .join(' — ');
      final more = gaps.length > maxGapSamples
          ? ' — و${gaps.length - maxGapSamples} بادئات أخرى'
          : '';
      alerts.add(
        SmartAlert(
          id: 'sequence_gaps',
          severity: AlertSeverity.warning,
          category: AlertCategory.numbering,
          title: 'فجوات في ترقيم المستندات',
          body:
              'تدقيق الترقيم وجد خلايا ناقصة أو مكررة: $parts$more. '
              'التفاصيل الكاملة في مركز التقارير ← تدقيق الترقيم — '
              'قد تدل على حذف يدوي يستحق المراجعة.',
          count: gaps.length,
          priority: 50,
          actionLabel: 'تدقيق الترقيم',
        ),
      );
    }

    // ---------- 5) النسخة الاحتياطية المستحقة ----------
    if (backupDue) {
      final dueText = (backupDueText == null || backupDueText.isEmpty)
          ? 'استحقاق النسخة الاحتياطية التلقائية تجاوز موعده'
          : backupDueText;
      alerts.add(
        SmartAlert(
          id: 'backup_due',
          severity: AlertSeverity.warning,
          category: AlertCategory.backup,
          title: 'نسخة احتياطية مستحقة',
          body:
              '$dueText. النسخة الأخيرة قد لا تعكس بياناتك الحالية — '
              'افتح الإعدادات ← النسخ الاحتياطي وشغّل النسخ الآن، أو انتظر '
              'التشغيل التلقائي عند بدء التطبيق القادم.',
          count: 1,
          priority: 45,
          actionLabel: 'الإعدادات',
        ),
      );
    }

    // ---------- 6) عروض أسعار تحتاج متابعة ----------
    final pro = ProactiveEngine.analyze(docs, now: at);
    if (pro.followUpQuotes.isNotEmpty) {
      final samples = pro.followUpQuotes.keys.take(maxBodySamples).join('، ');
      alerts.add(
        SmartAlert(
          id: 'quotes_followup',
          severity: AlertSeverity.info,
          category: AlertCategory.followUp,
          title: 'عروض أسعار تحتاج متابعة',
          body:
              '${pro.followUpQuotes.length} عرض أسعار عمره '
              '${ProactiveEngine.quoteFollowUpDays} يوماً أو أكثر دون تحويل '
              'إلى فاتورة: $samples. متابعة قصيرة قد تُغلق الصفقة — '
              'من قائمة المستندات أو المساعد الذكي «حوّل العرض».',
          count: pro.followUpQuotes.length,
          priority: 40,
          actionLabel: 'المستندات',
        ),
      );
    }

    // ---------- 7) عملاء غابوا عن التعامل ----------
    if (pro.dormantCustomers.isNotEmpty) {
      final names = pro.dormantCustomers.keys.take(maxBodySamples).join('، ');
      alerts.add(
        SmartAlert(
          id: 'dormant_customers',
          severity: AlertSeverity.info,
          category: AlertCategory.followUp,
          title: 'عملاء غابوا عن التعامل',
          body:
              '${pro.dormantCustomers.length} عميل له سجل شراء توقف عن '
              'التعامل فترة طويلة، مثل: $names. رسالة ترحيب بالعودة أو '
              'عرض خاص قد تعيد انسيابهم — انظر نقاط العملاء في تبويب '
              'السوق الذكي.',
          count: pro.dormantCustomers.length,
          priority: 30,
          actionLabel: 'السوق الذكي',
        ),
      );
    }

    // ---------- الترتيب: الخطورة ثم الأولوية ثم المعرف ----------
    alerts.sort((a, b) {
      final sa = a.severity.index.compareTo(b.severity.index);
      if (sa != 0) return sa;
      final pa = b.priority.compareTo(a.priority);
      if (pa != 0) return pa;
      return a.id.compareTo(b.id);
    });
    return AlertReport(alerts: alerts, generatedAt: at);
  }
}
