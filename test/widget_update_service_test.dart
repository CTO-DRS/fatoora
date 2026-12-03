import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/services/widget_update_service.dart';

void main() {
  group('WidgetUpdateService', () {
    test('updateTodaySummary يعيد false على منصة غير مدعومة', () async {
      // في بيئة الاختبار (لا قناة فعلية) يعود false.
      final result = await WidgetUpdateService.updateTodaySummary(
        todayCount: 5,
        todaySales: '500.00',
      );
      expect(result, isFalse);
    });

    test('updateTodaySummary ببيانات صفرية', () async {
      final result = await WidgetUpdateService.updateTodaySummary(
        todayCount: 0,
        todaySales: '0',
      );
      expect(result, isFalse);
    });

    test('updateTodaySummary ببيانات كبيرة', () async {
      final result = await WidgetUpdateService.updateTodaySummary(
        todayCount: 999,
        todaySales: '999999.99',
      );
      expect(result, isFalse);
    });

    test('isSupported يعيد true (المحاولة آمنة)', () {
      expect(WidgetUpdateService.isSupported, isTrue);
    });

    test('updateFullSummary يعيد false على منصة غير مدعومة', () async {
      final result = await WidgetUpdateService.updateFullSummary(
        todayCount: 5,
        todaySales: '500',
        weekSales: '2500',
        topItem: 'سكر',
      );
      expect(result, isFalse);
    });

    test('updateFullSummary ببيانات صفرية', () async {
      final result = await WidgetUpdateService.updateFullSummary(
        todayCount: 0,
        todaySales: '0',
        weekSales: '0',
        topItem: '--',
      );
      expect(result, isFalse);
    });

    test('updateFullSummary ببيانات كبيرة', () async {
      final result = await WidgetUpdateService.updateFullSummary(
        todayCount: 999,
        todaySales: '999999',
        weekSales: '4999999',
        topItem: 'صنف فاخر',
      );
      expect(result, isFalse);
    });
  });
}
