import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/utils/weekly_summary.dart';

InvoiceDoc d(String date, String item, double price, double paid) =>
    InvoiceDoc(docNumber: 'X', dateIso: date, currency: 'SAR', paidAmount: paid)
      ..items.add(
        InvoiceItem(id: item + date, type: item, quantity: 1, unitPrice: price),
      );

void main() {
  final now = DateTime(2026, 12, 7, 12);
  test('أسبوع مقابل سابقه وأعلى الأصناف', () {
    final s = WeeklySummary.of([
      d('2026-12-07T09:00:00', 'أ', 100, 100),
      d('2026-12-03T09:00:00', 'ب', 300, 0),
      d('2026-12-01T09:00:00', 'أ', 100, 0),
      d('2026-11-28T09:00:00', 'أ', 250, 0),
      d('2026-11-01T09:00:00', 'أ', 999, 0),
    ], now: now);
    expect(s.count, 3);
    expect(s.total, 500);
    expect(s.previousTotal, 250);
    expect(s.changePct, 100);
    expect(s.topItems.first.key, 'ب');
    expect(s.toText(), contains('ارتفاع 100%'));
  });
  test('بلا فواتير', () {
    expect(WeeklySummary.of([], now: now).toText(), contains('لا فواتير'));
  });
}
