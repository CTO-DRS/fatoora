/// تجزئة المستندات حسب العملة — النمط الموحد للمرحلة 2.
///
/// كل تجميعات الذكاء التجاري (RFM، توصيات العملاء، كشف شذوذ الأسعار،
/// الأنماط الموسمية، التوقعات، التسعير الديناميكي) يجب ألا تخلط عملات:
/// جمع 100 ريال + 100 دولار لا يعني شيئاً. يوفّر هذا الملف الدالة
/// الوحيدة المسؤولة عن التجزئة، بنفس قواعد نمط القيود المحاسبية
/// (double_entry): العملة تُطبع بـ trim، والفارغة مسموحة تاريخياً
/// وتشكّل مجموعتها المستقلة `''` — لا تُخلط أبداً بأي عملة مسماة.
///
/// نقي بلا Flutter — قابل للاختبار بمعزل.
library;

import '../models/invoice.dart';

/// يوزّع المستندات على مجموعات حسب عملتها المطبعة.
///
/// مفتاح الخريطة هو العملة بعد trim (مثل `'SAR'`) أو `''` للمستندات
/// القديمة بلا عملة. ترتيب المجموعات غير مضمون — استهلكها كمجموعات
/// مستقلة فقط، ولا تجمع مخرجاتها أبداً في رقم واحد.
Map<String, List<InvoiceDoc>> partitionByCurrency(
  Iterable<InvoiceDoc> docs,
) {
  final out = <String, List<InvoiceDoc>>{};
  for (final doc in docs) {
    final cur = doc.currency.trim();
    out.putIfAbsent(cur, () => []).add(doc);
  }
  return out;
}

/// الملصق النصي للعملة في الواجهات: فارغ للعملة القديمة غير المسماة،
/// وإلا العملة نفسها بشرطة فاصلة تسبقها.
String currencyLabel(String currency) =>
    currency.trim().isEmpty ? '' : ' ${currency.trim()}';

/// العملة المسيطرة على قائمة مستندات (الأكثر عدد فواتير بيع فعلياً).
///
/// تُستخدم فقط عند واجهة ترجع قيمة واحدة وُرثت عن حسمٍ قديم قبل
/// التجزئة (مثل detectSeasonalPatterns) — الواجهات الجديدة تعيد خريطة
/// لكل عملة ولا تحتاجها.
String dominantCurrency(List<InvoiceDoc> docs) {
  String best = '';
  int bestCount = -1;
  for (final entry in partitionByCurrency(docs).entries) {
    final invoices = entry.value
        .where((d) =>
            d.docType == DocType.invoice && !d.isDraft)
        .length;
    if (invoices > bestCount) {
      bestCount = invoices;
      best = entry.key;
    }
  }
  return best;
}
