/// كاشف الشذوذ: يرصد القيم المتطرفة في مبالغ الفواتير (درجة معيارية
/// z-score)، والمستندات المحتمل تكرارها (تشابه العميل والمبلغ وتوقيع
/// الأصناف وتقارب التاريخ)، والأسعار غير المعتادة للصنف الواحد.
library;

import '../models/invoice.dart';
import 'analytics_engine.dart';
import 'math_utils.dart';
import 'models.dart';
import 'text_utils.dart';

/// كاشف الشذوذ (دوال ثابتة بلا حالة).
class AnomalyDetector {
  AnomalyDetector._();

  /// عتبة الدرجة المعيارية لاعتبار المبلغ متطرفاً.
  static const double _amountZ = 2.5;

  /// عتبة تشابه توقيع الأصناف لاعتبار مستندين محتمل التكرار.
  static const double _dupJaccard = 0.75;

  /// فاصلة الأيام بين مستندين محتمل التكرار.
  static const int _dupDays = 14;

  /// يفحص كل المستندات ويعيد رؤى الشذوذ.
  static List<Insight> detect(List<InvoiceDoc> docs, DateTime now) {
    final out = <Insight>[];
    final invoices = docs.where((d) => d.docType == DocType.invoice).toList();

    out.addAll(_amountOutliers(invoices));
    out.addAll(_duplicates(docs));
    out.addAll(_priceOutliers(invoices));
    return out;
  }

  /// مبالغ فواتير شاذة عن النمط العام (z-score على الإجمالي النهائي).
  static List<Insight> _amountOutliers(List<InvoiceDoc> invoices) {
    final positives = invoices.where((d) => d.grandTotal > 0).toList();
    if (positives.length < 6) return const [];
    final values = [for (final d in positives) d.grandTotal];
    final m = meanOf(values);
    final sd = stdDevOf(values);
    if (sd == 0) return const [];
    final flagged = <InvoiceDoc>[];
    for (final d in positives) {
      final z = zScore(d.grandTotal, m, sd);
      if (z.abs() >= _amountZ) flagged.add(d);
    }
    if (flagged.isEmpty) return const [];
    final names = flagged
        .take(3)
        .map((d) => '${d.docNumber} (${money(d.grandTotal)})')
        .join('، ');
    return [
      Insight(
        id: 'amount_outlier',
        severity: InsightSeverity.warning,
        title: 'مبالغ غير معتادة',
        body:
            'الفواتير التالية تنحرف كثيراً عن نمط مبالغك المعتاد '
            '(متوسط الفاتورة ${money(m)}): $names. '
            'راجعها للتأكد من صحة الأسعار والأعداد.',
        icon: 'warning',
      ),
    ];
  }

  /// مستندات محتمل التكرار: نفس العميل المطبع + تقارب التاريخ +
  /// تطابق المبلغ تقريباً أو تشابه توقيع الأصناف.
  static List<Insight> _duplicates(List<InvoiceDoc> docs) {
    final seen = <String>{};
    final pairs = <String>[];
    for (var i = 0; i < docs.length; i++) {
      for (var j = i + 1; j < docs.length; j++) {
        final a = docs[i];
        final b = docs[j];
        if (a.docType == DocType.inventory || b.docType == DocType.inventory) {
          continue; // الجرد لا يعتبر مكرراً مالياً.
        }
        final keyA = normalizeArabic(a.clientName);
        final keyB = normalizeArabic(b.clientName);
        if (keyA.isEmpty || keyA != keyB) continue;
        final days = (a.date.difference(b.date).inDays).abs();
        if (days > _dupDays) continue;
        final sameAmount =
            a.grandTotal > 0 &&
            b.grandTotal > 0 &&
            ((a.grandTotal - b.grandTotal).abs() /
                    (a.grandTotal > b.grandTotal
                        ? a.grandTotal
                        : b.grandTotal)) <=
                0.01;
        final signatureA = _signature(a);
        final sameItems =
            signatureA.isNotEmpty &&
            _jaccard(signatureA, _signature(b)) >= _dupJaccard;
        if (!sameAmount && !sameItems) continue;
        final pairKey =
            '${_min(a.docNumber, b.docNumber)}|'
            '${_max(a.docNumber, b.docNumber)}';
        if (seen.contains(pairKey)) continue;
        seen.add(pairKey);
        pairs.add('${a.docNumber} و ${b.docNumber}');
        if (pairs.length >= 3) break;
      }
      if (pairs.length >= 3) break;
    }
    if (pairs.isEmpty) return const [];
    return [
      Insight(
        id: 'possible_duplicates',
        severity: InsightSeverity.critical,
        title: 'مستندات قد تكون مكررة',
        body:
            'وجدنا أزواج مستندات متشابهة جداً (نفس العميل وقريبة '
            'التاريخ والمبلغ/الأصناف): ${pairs.join('؛ ')}. '
            'راجعها واحذف ما تكرر تفادياً للعرض المزدوج.',
        icon: 'content_copy',
      ),
    ];
  }

  /// أسعار صنف غير معتادة مقارنة بأسعار نفس الصنف عبر المستندات.
  static List<Insight> _priceOutliers(List<InvoiceDoc> invoices) {
    final pricesByKey = <String, List<double>>{};
    final docByKey = <String, List<InvoiceDoc>>{};
    for (final d in invoices) {
      for (final item in d.items) {
        final key = AnalyticsEngine.itemKey(item);
        if (key.isEmpty) continue;
        final price = item.unitPrice;
        if (price == null || price <= 0) continue;
        (pricesByKey[key] ??= []).add(price);
        (docByKey[key] ??= []).add(d);
      }
    }
    final flagged = <String>[];
    for (final entry in pricesByKey.entries) {
      final prices = entry.value;
      if (prices.length < 5) continue;
      final m = meanOf(prices);
      final sd = stdDevOf(prices);
      if (sd == 0) continue;
      for (var i = 0; i < prices.length; i++) {
        final z = zScore(prices[i], m, sd);
        if (z.abs() >= 2) {
          final label = docByKey[entry.key]![i].docNumber;
          final name = entry.key.length <= 22
              ? entry.key
              : '${entry.key.substring(0, 22)}…';
          flagged.add('$name في $label (${money(prices[i])})');
          break; // رؤية واحدة لكل صنف تكفي.
        }
      }
      if (flagged.length >= 3) break;
    }
    if (flagged.isEmpty) return const [];
    return [
      Insight(
        id: 'price_outlier',
        severity: InsightSeverity.warning,
        title: 'أسعار غير معتادة لأصناف معروفة',
        body:
            'سعر هذه الأصناف يختلف كثيراً عن أسعارها السابقة: '
            '${flagged.join('، ')}. تحقق من عدم وقوع خطأ إدخال.',
        icon: 'sell',
      ),
    ];
  }

  /// توقيع الأصناف: مجموعة مفاتيح "نوع|سعر" المطبعية لكل سطر غير فارغ.
  static Set<String> _signature(InvoiceDoc doc) {
    final out = <String>{};
    for (final item in doc.items) {
      final key = AnalyticsEngine.itemKey(item);
      if (key.isEmpty) continue;
      final price = item.unitPrice == null
          ? '-'
          : item.unitPrice!.toStringAsFixed(2);
      out.add('$key|$price');
    }
    return out;
  }

  /// معامل جاكارد بين مجموعتين (0..1).
  static double _jaccard(Set<String> a, Set<String> b) {
    if (a.isEmpty || b.isEmpty) return 0;
    final inter = a.intersection(b).length;
    final union = a.union(b).length;
    return union == 0 ? 0 : inter / union;
  }

  static String _min(String a, String b) => a.compareTo(b) < 0 ? a : b;
  static String _max(String a, String b) => a.compareTo(b) > 0 ? a : b;
}
