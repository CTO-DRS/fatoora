/// محرك نقاط العملاء الذكي (RFM + انضباط السداد) — إضافة 2.3.
///
/// يقيّم كل عميل من بيانات فواتيره الفعلية ويعطيه درجة 0..100 مبنية
/// على أربعة أوزان:
/// - التكرار Frequency (35%): عدد الفواتير.
/// - القيمة Monetary (30%): إجمالي الفوترة نسبةً إلى أعلى عميل.
/// - الانضباط Discipline (20%): نسبة السداد ناقصاً عقوبة لكل فاتورة متأخرة.
/// - الحداثة Recency (15%): قرب آخر شراء.
/// ثم يصنفه في فئة (مميز / وفيع / ناشئ / عالي المخاطر / خامل / جديد)
/// مع إجراء توصية عربي جاهز، ورؤى تلقائية جاهزة للعرض.
///
/// نقّي بلا Flutter — قابل للاختبار مباشرة.
library;

import '../models/invoice.dart';
import 'math_utils.dart';
import 'models.dart';
import 'text_utils.dart';

/// فئة العميل الذكية.
enum CustomerTier { vip, loyal, growing, atRisk, dormant, newCustomer }

extension CustomerTierX on CustomerTier {
  /// التسمية المعروضة بالعربية.
  String get label {
    switch (this) {
      case CustomerTier.vip:
        return 'عميل مميز';
      case CustomerTier.loyal:
        return 'عميل وفيع';
      case CustomerTier.growing:
        return 'ناشئ';
      case CustomerTier.atRisk:
        return 'عالي المخاطر';
      case CustomerTier.dormant:
        return 'خامل';
      case CustomerTier.newCustomer:
        return 'جديد';
    }
  }

  /// مفتاح اللون للواجهة (يُفسر في الشاشة).
  String get colorKey {
    switch (this) {
      case CustomerTier.vip:
        return 'gold';
      case CustomerTier.loyal:
        return 'green';
      case CustomerTier.growing:
        return 'blue';
      case CustomerTier.atRisk:
        return 'red';
      case CustomerTier.dormant:
        return 'gray';
      case CustomerTier.newCustomer:
        return 'purple';
    }
  }

  /// الإجراء الموصى به بالعربية.
  String get recommendedAction {
    switch (this) {
      case CustomerTier.vip:
        return 'قدّم معاملة أولوية وخصماً بادراً على الطلبات الكبيرة';
      case CustomerTier.loyal:
        return 'حافظ على العلاقة بعرض دوري وتواصل شهرية';
      case CustomerTier.growing:
        return 'سوّق له أصنافاً مكملة لرفع قيمة السلة';
      case CustomerTier.atRisk:
        return 'تابع التحصيل فوراً وحدد جدول سداد واضح';
      case CustomerTier.dormant:
        return 'أرسل عرض استرجاع مع رسالة شخصية';
      case CustomerTier.newCustomer:
        return 'اعتمد له سنة أقصر وأبقِ الاتصال خلال أول 30 يوماً';
    }
  }
}

/// تقييم عميل واحد.
class CustomerScore {
  const CustomerScore({
    required this.name,
    required this.key,
    required this.tier,
    required this.score,
    required this.recencyDays,
    required this.frequency,
    required this.monetary,
    required this.paidRatio,
    required this.openAmount,
    required this.lateCount,
    required this.avgInvoice,
    required this.lastPurchaseIso,
  });

  final String name;

  /// المفتاح المطبع للاسم.
  final String key;
  final CustomerTier tier;

  /// الدرجة 0..100.
  final int score;

  /// عدد الأيام منذ آخر فاتورة (null إن لم يوجد).
  final int? recencyDays;

  /// عدد الفواتير.
  final int frequency;

  /// إجمالي الفوترة (الإجمالي النهائي).
  final double monetary;

  /// نسبة السداد 0..1.
  final double paidRatio;

  /// المتبقي المفتوح.
  final double openAmount;

  /// عدد الفواتير المتأخرة (>30 يوماً على الاستحقاق وغير المسددة).
  final int lateCount;

  /// متوسط قيمة الفاتورة.
  final double avgInvoice;

  /// آخر تاريخ شراء ISO.
  final String lastPurchaseIso;
}

/// تقرير نقاط العملاء الكامل.
class CustomerScoringReport {
  const CustomerScoringReport({
    required this.customers,
    required this.countVip,
    required this.countAtRisk,
    required this.countDormant,
    required this.avgScore,
  });

  /// العملاء مرتبين تنازلياً حسب الدرجة.
  final List<CustomerScore> customers;
  final int countVip;
  final int countAtRisk;
  final int countDormant;

  /// متوسط الدرجة لكل العملاء.
  final int avgScore;

  bool get isEmpty => customers.isEmpty;
}

/// محرك نقاط العملاء (دوال ثابتة بلا حالة).
class CustomerScoringEngine {
  CustomerScoringEngine._();

  /// تحليل كل العملاء من المستندات.
  static CustomerScoringReport analyze(List<InvoiceDoc> docs, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final invoices = docs
        .where(
          (d) =>
              d.docType == DocType.invoice &&
              !d.isDraft &&
              d.docStatus != DocStatus.cancelled &&
              d.grandTotal > 0,
        )
        .toList();

    // تجميع الفواتير حسب العميل (بالاسم المطبع).
    final byClient = <String, List<InvoiceDoc>>{};
    final displayNames = <String, String>{};
    for (final inv in invoices) {
      final name = inv.clientName.trim();
      if (name.isEmpty) continue;
      final key = normalizeArabic(name);
      byClient.putIfAbsent(key, () => <InvoiceDoc>[]).add(inv);
      displayNames[key] ??= name;
    }

    double maxMonetary = 0;
    final scores = <CustomerScore>[];
    final perClient = <(CustomerScore, double)>[];

    for (final entry in byClient.entries) {
      final key = entry.key;
      final list = entry.value..sort((a, b) => a.date.compareTo(b.date));
      final frequency = list.length;
      var monetary = 0.0;
      var paid = 0.0;
      var open = 0.0;
      var lateCount = 0;
      for (final inv in list) {
        monetary += inv.grandTotal;
        paid += inv.paidAmount.clamp(0, inv.grandTotal);
        if (inv.isOverdue(now: at)) lateCount++;
        open += inv.remaining;
      }
      if (monetary > maxMonetary) maxMonetary = monetary;
      final last = list.last;
      final recencyDays = at.difference(last.date).inDays.clamp(0, 100000);
      final paidRatio = monetary > 0 ? clamp01(paid / monetary) : 1.0;
      perClient.add((
        CustomerScore(
          name: displayNames[key] ?? key,
          key: key,
          tier: CustomerTier.growing, // مؤقت حتى يحدد بعد معرفة الأعلى
          score: 0,
          recencyDays: recencyDays,
          frequency: frequency,
          monetary: monetary,
          paidRatio: paidRatio,
          openAmount: open > 0 ? open : 0,
          lateCount: lateCount,
          avgInvoice: monetary / frequency,
          lastPurchaseIso: last.dateIso,
        ),
        paidRatio,
      ));
    }

    // الدرجة والفئة بعد معرفة أعلى إجمالي.
    for (var i = 0; i < perClient.length; i++) {
      final c = perClient[i].$1;
      final paidRatio = perClient[i].$2;
      final freqNorm = clamp01(c.frequency / 8);
      final monetaryNorm = maxMonetary > 0
          ? clamp01(c.monetary / maxMonetary)
          : 0;
      final discipline = clamp01(paidRatio - c.lateCount * 0.06);
      final recencyNorm = c.recencyDays == null
          ? 0.0
          : clamp01(1 - c.recencyDays! / 120);
      final raw =
          0.35 * freqNorm +
          0.30 * monetaryNorm +
          0.20 * discipline +
          0.15 * recencyNorm;
      final score = (raw * 100).round().clamp(0, 100);
      final tier = _tierOf(c, score);
      scores.add(
        CustomerScore(
          name: c.name,
          key: c.key,
          tier: tier,
          score: score,
          recencyDays: c.recencyDays,
          frequency: c.frequency,
          monetary: c.monetary,
          paidRatio: paidRatio,
          openAmount: c.openAmount,
          lateCount: c.lateCount,
          avgInvoice: c.avgInvoice,
          lastPurchaseIso: c.lastPurchaseIso,
        ),
      );
    }

    scores.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return b.monetary.compareTo(a.monetary);
    });

    var vip = 0;
    var risk = 0;
    var dormant = 0;
    var scoreSum = 0;
    for (final c in scores) {
      switch (c.tier) {
        case CustomerTier.vip:
          vip++;
          break;
        case CustomerTier.atRisk:
          risk++;
          break;
        case CustomerTier.dormant:
          dormant++;
          break;
        default:
          break;
      }
      scoreSum += c.score;
    }

    return CustomerScoringReport(
      customers: scores,
      countVip: vip,
      countAtRisk: risk,
      countDormant: dormant,
      avgScore: scores.isEmpty ? 0 : (scoreSum / scores.length).round(),
    );
  }

  /// تحديد الفئة من المقاييس.
  /// الأولوية: المخاطر (سلوك السداد أولاً — التحصيل أهم من كل شيء)
  /// ثم الخمول ثم الجِدّة ثم التميز ثم الوفاء ثم النمو.
  static CustomerTier _tierOf(CustomerScore c, int score) {
    // سلوك سداد سيئ: متأخرات فعلية، أو عجز مزمن عبر ثلاث فواتير فأكثر.
    if (c.lateCount >= 1 || (c.paidRatio < 0.5 && c.frequency >= 3)) {
      return CustomerTier.atRisk;
    }
    if (c.recencyDays != null && c.recencyDays! > 120) {
      return CustomerTier.dormant;
    }
    if (c.frequency <= 1) return CustomerTier.newCustomer;
    if (c.frequency >= 4 &&
        c.paidRatio >= 0.9 &&
        c.recencyDays != null &&
        c.recencyDays! <= 45) {
      return CustomerTier.vip;
    }
    if (c.frequency >= 2 &&
        c.recencyDays != null &&
        c.recencyDays! <= 90 &&
        score >= 35) {
      return CustomerTier.loyal;
    }
    return CustomerTier.growing;
  }

  /// رؤى تلقائية جاهزة للعرض من تقرير العملاء.
  static List<Insight> buildInsights(CustomerScoringReport? report) {
    if (report == null || report.isEmpty) return const <Insight>[];
    final out = <Insight>[];

    if (report.countAtRisk > 0) {
      final names = [
        for (final c in report.customers)
          if (c.tier == CustomerTier.atRisk) c.name,
      ].take(3).join('، ');
      out.add(
        Insight(
          id: 'cs_risk',
          severity: InsightSeverity.warning,
          title: '${report.countAtRisk} عميل بحاجة متابعة تحصيل',
          body:
              'درجات سدادهم منخفضة أو لديهم فواتير متأخرة: $names. '
              'حدد جدول سداد وتابعه من شاشة العملاء.',
          icon: 'warning',
        ),
      );
    }

    final vip = report.customers.firstWhere(
      (c) => c.tier == CustomerTier.vip,
      orElse: () => report.customers.first,
    );
    if (vip.tier == CustomerTier.vip) {
      out.add(
        Insight(
          id: 'cs_vip',
          severity: InsightSeverity.success,
          title: '${vip.name} أفضل عملائك (${vip.score}/100)',
          body:
              '${vip.frequency} فاتورة بإجمالي ${money(vip.monetary)} '
              'ونسبة سداد ${(vip.paidRatio * 100).round()}%. '
              'قدّم له معاملة أولوية وعرض سنوي.',
          icon: 'verified',
        ),
      );
    }

    final dormant = report.customers.firstWhere(
      (c) => c.tier == CustomerTier.dormant,
      orElse: () => report.customers.first,
    );
    if (dormant.tier == CustomerTier.dormant && dormant.recencyDays != null) {
      out.add(
        Insight(
          id: 'cs_dormant',
          severity: InsightSeverity.info,
          title: '${dormant.name} متوقف منذ ${dormant.recencyDays} يوماً',
          body:
              'كان من عملاءك ولم يشترِ مؤخراً. أرسل عرض استرجاع '
              'مع رسالة شخصية لإعادة تنشيطه.',
          icon: 'schedule',
        ),
      );
    }

    return out;
  }
}
