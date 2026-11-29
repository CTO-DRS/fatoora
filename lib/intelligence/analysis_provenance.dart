import '../models/invoice.dart';

/// وصف قابل للعرض لمصدر البيانات التي وصلت إلى محركات التحليل.
class AnalysisProvenance {
  const AnalysisProvenance({
    required this.allDocuments,
    required this.finalInvoices,
    required this.drafts,
    required this.invoiceLines,
    required this.namedCounterparties,
    required this.currencies,
    required this.generatedAt,
  });

  final int allDocuments;
  final int finalInvoices;
  final int drafts;
  final int invoiceLines;
  final int namedCounterparties;
  final Set<String> currencies;
  final DateTime generatedAt;

  factory AnalysisProvenance.fromDocuments(
    List<InvoiceDoc> docs, {
    DateTime? generatedAt,
  }) {
    final invoices = docs
        .where(
          (d) =>
              d.docType == DocType.invoice &&
              !d.isDraft &&
              d.docStatus != DocStatus.cancelled,
        )
        .toList(growable: false);
    return AnalysisProvenance(
      allDocuments: docs.length,
      finalInvoices: invoices.length,
      drafts: docs.where((d) => d.isDraft).length,
      invoiceLines: invoices.fold<int>(0, (sum, d) => sum + d.items.length),
      namedCounterparties: invoices
          .where((d) => d.clientName.trim().isNotEmpty)
          .length,
      currencies: invoices
          .map((d) => d.currency.trim())
          .where((value) => value.isNotEmpty)
          .toSet(),
      generatedAt: generatedAt ?? DateTime.now(),
    );
  }

  String get sourceNote {
    final time = generatedAt.toLocal().toIso8601String().replaceFirst('T', ' ');
    final currencyNote = currencies.length > 1
        ? ' تحذير: توجد عملات متعددة (${currencies.join('، ')}) ولا يجري تحويلها إلى عملة موحدة.'
        : '';
    final gaps = <String>[];
    if (finalInvoices == 0) gaps.add('لا توجد فواتير نهائية قابلة للتحليل');
    if (invoiceLines == 0) gaps.add('لا توجد أسطر أصناف ضمن الفواتير المحللة');
    if (namedCounterparties < finalInvoices) {
      gaps.add('بعض الفواتير بلا اسم طرف مقابل');
    }
    return 'المصدر: قاعدة SQLite المحلية عبر مستندات التطبيق؛ '
        'آخر تحليل: $time. المستندات المحملة: $allDocuments؛ '
        'الفواتير النهائية المحتسبة في ملخص المصدر: $finalInvoices؛ '
        'المسودات المستبعدة من ملخص المصدر: $drafts؛ أسطر الفواتير: $invoiceLines؛ '
        'الفواتير بأسماء أطراف مقابلة: $namedCounterparties.'
        '$currencyNote'
        '${gaps.isEmpty ? '' : ' نقص البيانات: ${gaps.join('؛ ')}.'} '
        'التحليل الحالي لا يربط المصروفات وتكلفة المشتريات بدفتر الأرباح؛ '
        'لذلك لا يُعدّ إجمالي الإيراد ربحاً صافياً. الأرقام الحسابية تُحسب محلياً؛ '
        'أي شرح سحابي تكميلي لا يستبدلها.';
  }
}
