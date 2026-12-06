import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/utils/today_summary.dart';

InvoiceDoc d(
  String date,
  double price,
  double paid, {
  bool draft = false,
  DocType t = DocType.invoice,
}) {
  return InvoiceDoc(
    docNumber: 'X',
    dateIso: date,
    currency: 'SAR',
    paidAmount: paid,
    isDraft: draft,
    docType: t,
  )..items.add(InvoiceItem(id: 'i', type: 'a', quantity: 1, unitPrice: price));
}

void main() {
  test('ملخص اليوم يستثني غير اليوم والمسودات والعروض', () {
    final now = DateTime(2026, 12, 1, 15);
    final s = TodaySummary.of([
      d('2026-12-01T09:00:00', 100, 60),
      d('2026-12-01T10:00:00', 50, 50),
      d('2026-11-30T10:00:00', 999, 0),
      d('2026-12-01T10:00:00', 70, 0, draft: true),
      d('2026-12-01T10:00:00', 70, 0, t: DocType.quotation),
    ], now: now);
    expect(s.count, 2);
    expect(s.total, 150);
    expect(s.collected, 110);
    expect(s.remaining, 40);
  });
}
