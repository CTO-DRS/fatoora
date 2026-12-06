import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/services/widget_update_service.dart';
import 'package:fatoora/utils/today_summary.dart';

InvoiceDoc _invoice(String dateIso, {double total = 100}) {
  return InvoiceDoc(
    docNumber: 'FTR-1',
    docType: DocType.invoice,
    dateIso: dateIso,
    clientName: 'عميل',
    currency: 'ر.س',
    paidAmount: total,
    items: [
      InvoiceItem(
        id: 'i',
        code: 'D',
        type: 'صنف',
        quantity: 1,
        unitPrice: total,
      ),
    ],
  );
}

void main() {
  group('WidgetUpdateService — تكامل لوحة القيادة', () {
    test('TodaySummary يحسب ملخص اليوم بشكل صحيح', () {
      final today = DateTime.now();
      final docs = [
        _invoice(today.toIso8601String(), total: 200),
        _invoice(today.toIso8601String(), total: 300),
      ];
      final summary = TodaySummary.of(docs);
      expect(summary.count, 2);
      expect(summary.total, 500);
    });

    test('TodaySummary يستثني المسودات', () {
      final today = DateTime.now();
      final draft = _invoice(today.toIso8601String());
      draft.isDraft = true;
      final docs = [draft, _invoice(today.toIso8601String())];
      final summary = TodaySummary.of(docs);
      expect(summary.count, 1);
    });

    test('updateTodaySummary يقبل قيم ملخص اليوم', () async {
      // في بيئة الاختبار (لا MethodChannel) يعود false — آمن.
      final result = await WidgetUpdateService.updateTodaySummary(
        todayCount: 5,
        todaySales: '500',
      );
      expect(result, isFalse);
    });

    test('updateTodaySummary بقيم صفرية', () async {
      final result = await WidgetUpdateService.updateTodaySummary(
        todayCount: 0,
        todaySales: '0',
      );
      expect(result, isFalse);
    });

    test('updateTodaySummary بقيم كبيرة', () async {
      final result = await WidgetUpdateService.updateTodaySummary(
        todayCount: 999,
        todaySales: '999999',
      );
      expect(result, isFalse);
    });
  });
}
