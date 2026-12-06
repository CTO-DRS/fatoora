/// تقرير ضريبة القيمة المضافة لفترة محاسبية (نقي دون Flutter).
///
/// يحسب ضريبة المخرجات (المبيعات) وضريبة المدخلات (المشتريات) والصافي
/// المستحق (المخرجات − المدخلات) لفترة زمنية محددة، مقسّماً حسب العملة.
/// الإشعارات الدائنة (creditNote) تُقلل ضريبة المخرجات، والإشعارات
/// المدينة (debitNote) تزيدها — مطابقاً لقواعد الضريبة.
library;

import '../models/invoice.dart';
import '../inventory/inventory_models.dart';
import 'period_engine.dart';

/// صف ضريبة لعملة واحدة.
class VatRow {
  const VatRow({
    required this.currency,
    required this.salesNet,
    required this.outputVat,
    required this.purchasesNet,
    required this.inputVat,
  });

  final String currency;

  /// صافي المبيعات (بعد خصم الإشعارات الدائنة).
  final double salesNet;

  /// ضريبة المخرجات (المبيعات + مدين − دائن).
  final double outputVat;

  /// صافي المشتريات.
  final double purchasesNet;

  /// ضريبة المدخلات (المشتريات).
  final double inputVat;

  /// الصافي المستحق = المخرجات − المدخلات (سالب = مستحق للاسترداد).
  double get payable => outputVat - inputVat;
}

/// تقرير ضريبة القيمة المضافة لفترة.
class VatReport {
  const VatReport({
    required this.range,
    required this.rows,
    required this.generatedAt,
  });

  final PeriodRange range;
  final List<VatRow> rows;
  final DateTime generatedAt;

  List<String> get currencies => [for (final r in rows) r.currency];

  double get totalOutputVat => rows.fold(0, (s, r) => s + r.outputVat);
  double get totalInputVat => rows.fold(0, (s, r) => s + r.inputVat);
  double get totalPayable => rows.fold(0, (s, r) => s + r.payable);
  double get totalSalesNet => rows.fold(0, (s, r) => s + r.salesNet);
  double get totalPurchasesNet => rows.fold(0, (s, r) => s + r.purchasesNet);

  bool get isEmpty =>
      rows.isEmpty ||
      (totalOutputVat == 0 && totalInputVat == 0 && totalSalesNet == 0);
}

/// محرك تقرير ضريبة القيمة المضافة (نقي قابل للاختبار).
class VatReportEngine {
  VatReportEngine._();

  /// يبني التقرير من الفواتير والمشتريات لفترة محددة.
  static VatReport build({
    required List<InvoiceDoc> invoices,
    required List<PurchaseDoc> purchases,
    required PeriodRange range,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final (start, end) = range.bounds(at);
    final byCurrency = <String, _VatAccumulator>{};

    // ضريبة المخرجات من الفواتير (البيعية) والإشعارات.
    for (final d in invoices) {
      final date = DateTime.tryParse(d.dateIso);
      if (date == null) continue;
      if (date.isBefore(start) || !date.isBefore(end)) continue;
      if (d.isDraft) continue;
      if (d.docStatus == DocStatus.cancelled) continue;
      final acc = byCurrency.putIfAbsent(
        d.currency.isEmpty ? 'SAR' : d.currency,
        () => _VatAccumulator(),
      );
      final sign = _docVatSign(d);
      acc.salesNet += sign * d.netTotal;
      acc.outputVat += sign * d.vatAmount;
    }

    // ضريبة المدخلات من المشتريات.
    for (final p in purchases) {
      final date = p.date;
      if (date.isBefore(start) || !date.isBefore(end)) continue;
      final acc = byCurrency.putIfAbsent(
        p.currency.isEmpty ? 'SAR' : p.currency,
        () => _VatAccumulator(),
      );
      acc.purchasesNet += p.subtotal;
      acc.inputVat += p.vatAmount;
    }

    final rows = [
      for (final entry in byCurrency.entries)
        VatRow(
          currency: entry.key,
          salesNet: entry.value.salesNet,
          outputVat: entry.value.outputVat,
          purchasesNet: entry.value.purchasesNet,
          inputVat: entry.value.inputVat,
        ),
    ]..sort((a, b) => a.currency.compareTo(b.currency));

    return VatReport(range: range, rows: rows, generatedAt: at);
  }

  /// معامل إشارة الضريبة بحسب نوع المستند: +1 للفاتورة والمدين، −1 للدائن.
  static double _docVatSign(InvoiceDoc d) {
    switch (d.docType) {
      case DocType.invoice:
      case DocType.debitNote:
        return 1;
      case DocType.creditNote:
        return -1;
      case DocType.inventory:
      case DocType.quotation:
        return 0;
    }
  }
}

class _VatAccumulator {
  double salesNet = 0;
  double outputVat = 0;
  double purchasesNet = 0;
  double inputVat = 0;
}
