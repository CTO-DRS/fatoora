/// محرك الرؤى الاستباقية (نقي دون Flutter) — الإضافة 2.0.
///
/// يتجاوز وصف الماضي إلى التنبؤ بالمستقبل القريب:
/// - تاريخ تحصيل متوقع لكل فاتورة غير مسددة (من متوسط تأخير العميل).
/// - عروض أسعار تحتاج متابعة (قديمة ولم تتحول لفواتير).
/// - عملاء غابوا عن التعامل (لم يشتروا منذ فترة طويلة رغم سجلهم).
/// - أصناف شارفت النفاد من الطلب المتكرر (تسارع طلب أخير).
/// - تنبيه ضريبة مستحقة تقديرية (مجموع VAT الفواتير غير المسددة).
library;

import '../models/invoice.dart';
import 'aging_engine.dart';
import 'models.dart';
import 'text_utils.dart';

/// رؤية استباقية واحدة جاهزة للعرض.
class ProactiveInsight {
  const ProactiveInsight({
    required this.id,
    required this.severity,
    required this.title,
    required this.body,
    required this.icon,
    this.priority = 0,
  });

  final String id;
  final InsightSeverity severity;
  final String title;
  final String body;
  final String icon;

  /// الأولوية (الأعلى أولاً عند الترتيب).
  final int priority;
}

/// نتيجة التحليل الاستباقي.
class ProactiveReport {
  const ProactiveReport({
    required this.insights,
    required this.expectedCollections,
    required this.followUpQuotes,
    required this.dormantCustomers,
    required this.pendingVatByCurrency,
    required this.generatedAt,
  });

  /// الرؤى مرتبة من الأهم.
  final List<ProactiveInsight> insights;

  /// تاريخ تحصيل متوقع لكل فاتورة غير مسددة (رقم المستند -> تاريخ).
  final Map<String, DateTime> expectedCollections;

  /// عروض أسعار تحتاج متابعة (رقم العرض -> أيام منذ إصداره).
  final Map<String, int> followUpQuotes;

  /// عملاء غابوا (الاسم -> أيام الغياب).
  final Map<String, int> dormantCustomers;

  /// ضريبة غير محصلة بعد (عملة -> مبلغ): فواتير بها VAT غير مسددة.
  final Map<String, double> pendingVatByCurrency;
  final DateTime generatedAt;

  bool get isEmpty => insights.isEmpty;
}

/// المحرك الاستباقي (دوال ثابتة بلا حالة).
class ProactiveEngine {
  ProactiveEngine._();

  /// عتبات القرار.
  static const int quoteFollowUpDays = 7;
  static const int dormantDaysDefault = 45;
  static const int minDormantDocs = 2;

  static ProactiveReport analyze(List<InvoiceDoc> docs, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final insights = <ProactiveInsight>[];
    final expected = <String, DateTime>{};
    final followUps = <String, int>{};
    final dormant = <String, int>{};
    final pendingVat = <String, double>{};

    final invoices = docs.where((d) => d.docType == DocType.invoice).toList();
    final delays = AgingEngine.collectionDelayByCustomer(invoices);

    // ---------- 1) تواريخ التحصيل المتوقعة ----------
    var soonestDays = 1 << 30;
    String? soonestDoc;
    DateTime? soonestDate;
    String soonestCurrency = '';
    double soonestAmount = 0;
    for (final d in invoices) {
      if (d.remaining <= 0) continue;
      final key = normalizeArabic(d.clientName.trim());
      final expectedDate = AgingEngine.expectedSettlement(
        d,
        customerAvgDelay: delays[key],
      );
      if (expectedDate == null) continue;
      expected[d.docNumber] = expectedDate;
      // ضريبة غير محصلة بعد على هذه الفاتورة.
      if (d.vatAmount > 0) {
        final cur = d.currency.trim();
        pendingVat[cur] = (pendingVat[cur] ?? 0) + d.vatAmount;
      }
      final days = expectedDate.difference(at).inDays;
      if (days < soonestDays) {
        soonestDays = days;
        soonestDoc = d.docNumber;
        soonestDate = expectedDate;
        soonestCurrency = d.currencySuffix;
        soonestAmount = d.remaining;
      }
    }
    if (soonestDoc != null && soonestDate != null) {
      final rel = soonestDays <= 0 ? 'اليوم' : 'بعد $soonestDays يوماً تقريباً';
      insights.add(
        ProactiveInsight(
          id: 'expected_collection',
          severity: InsightSeverity.info,
          title: 'تحصيل متوقع قريب',
          body:
              'الفاتورة $soonestDoc بمبلغ ${fmtMoneyEngine(soonestAmount)}'
              '$soonestCurrency يُتوقع سدادها $rel بناءً على متوسط تأخير '
              'العميل في السداد. جهّز متابعة ودية هذا الأسبوع.',
          icon: 'event_available',
          priority: 60,
        ),
      );
    }

    // ---------- 2) عروض أسعار تحتاج متابعة ----------
    for (final d in docs) {
      if (d.docType != DocType.quotation) continue;
      final days = at.difference(d.date).inDays;
      if (days >= quoteFollowUpDays) {
        followUps[d.docNumber] = days;
      }
    }
    if (followUps.isNotEmpty) {
      final oldest =
          (followUps.entries.toList()
                ..sort((a, b) => b.value.compareTo(a.value)))
              .first;
      insights.add(
        ProactiveInsight(
          id: 'quote_followup',
          severity: InsightSeverity.warning,
          title: 'عروض أسعار بانتظار المتابعة',
          body:
              'لديك ${followUps.length} عرض سعر مرّ عليه ${quoteFollowUpDays} '
              'يوم أو أكثر دون تحويله إلى فاتورة — أقدمها عرض ${oldest.key} '
              'منذ ${oldest.value} يوماً. متابعة واحدة بسيطة قد تحوّله '
              'إلى مبيعات فعلية.',
          icon: 'outgoing_mail',
          priority: 50,
        ),
      );
    }

    // ---------- 3) عملاء غابوا عن التعامل ----------
    final lastByCustomer = <String, (DateTime, String, int)>{};
    for (final d in invoices) {
      final name = d.clientName.trim();
      if (name.isEmpty) continue;
      final key = normalizeArabic(name);
      final prev = lastByCustomer[key];
      if (prev == null || d.date.isAfter(prev.$1)) {
        lastByCustomer[key] = (d.date, name, d.id ?? 0);
      }
    }
    lastByCustomer.forEach((key, v) {
      final days = at.difference(v.$1).inDays;
      if (days >= dormantDaysDefault) dormant[v.$2] = days;
    });
    if (dormant.length >= minDormantDocs) {
      final longest =
          (dormant.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
              .first;
      insights.add(
        ProactiveInsight(
          id: 'dormant_customers',
          severity: InsightSeverity.info,
          title: 'عملاء أوهَموا منذ فترة',
          body:
              '${dormant.length} عميلاً لم يتعاملوا معك منذ '
              '${dormantDaysDefault} يوماً أو أكثر — أطولهم ${longest.key} '
              'منذ ${longest.value} يوماً. رسالة ترحيب أو عرض خاص قد '
              'يعيدهم إلى قائمة عملائك النشطين.',
          icon: 'person_off',
          priority: 40,
        ),
      );
    }

    // ---------- 4) ضريبة غير محصلة ----------
    pendingVat.removeWhere((k, v) => v <= 0);
    if (pendingVat.isNotEmpty) {
      final parts = <String>[];
      for (final e in pendingVat.entries) {
        final suffix = e.key.isEmpty ? '' : ' ${e.key}';
        parts.add('${fmtMoneyEngine(e.value)}$suffix');
      }
      insights.add(
        ProactiveInsight(
          id: 'pending_vat',
          severity: InsightSeverity.warning,
          title: 'ضريبة على مبالغ غير محصلة',
          body:
              'توجد ضريبة قيمة مضافة بقيمة ${parts.join(' و ')} على '
              'فواتير لم تُحصّل بعد. تذكّر أن الالتزام الضريبي قد يسبق '
              'التحصيل الفعلي في بعض الأنظمة — خطط لتغطيتها.',
          icon: 'account_balance',
          priority: 45,
        ),
      );
    }

    insights.sort((a, b) => b.priority.compareTo(a.priority));
    return ProactiveReport(
      insights: insights,
      expectedCollections: expected,
      followUpQuotes: followUps,
      dormantCustomers: dormant,
      pendingVatByCurrency: pendingVat,
      generatedAt: at,
    );
  }
}
