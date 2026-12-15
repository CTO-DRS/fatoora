import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/reports/daily_report.dart';
import 'package:fatoora/commerce/store_time_zone.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _now = '2026-12-15T00:00:00.000';

DailyReportSource _manualExpense(
  String key,
  String description,
  int amountMinor,
) => DailyReportSource(
  localKey: key,
  kind: 'manual',
  description: description,
  amountMinor: amountMinor,
  sourceAmountMinor: amountMinor,
);

DailyReport _report({
  required String storeId,
  String currency = 'ر.س',
  int decimals = 2,
  int yesterdayMinor = 0,
  int todayMinor = 0,
  String timeZoneId = StoreTimeZone.systemId,
  List<DailyReportSource> expenses = const [],
}) => DailyReport(
  storeId: storeId,
  storeName: storeId,
  reportDateIso: '2026-12-14',
  currency: currency,
  currencyDecimals: decimals,
  timezoneOffsetMinutes: 180,
  timezoneLabel: 'التوقيت المحلي للجهاز (UTC+03:00)',
  timeZoneId: timeZoneId,
  yesterdaySales: DailyReportSalesSnapshot.manual(yesterdayMinor),
  todaySales: DailyReportSalesSnapshot.manual(todayMinor),
  expenses: expenses,
  createdAtIso: '',
  updatedAtIso: '',
);

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('DailyReport amounts and source rules', () {
    test('computes the requested sales, expenses and remaining exactly', () {
      final report = _report(
        storeId: 'test-store',
        yesterdayMinor: 83000,
        todayMinor: 58500,
        expenses: [
          _manualExpense('e1', 'الكهرباء', 80000),
          _manualExpense('e2', 'عباس', 20000),
          _manualExpense('e3', 'شراء آلة حاسبة', 8500),
        ],
      );

      report.validate();
      expect(report.salesTotalMinor, 141500);
      expect(report.expensesTotalMinor, 108500);
      expect(report.remainingMinor, 33000);
      expect(formatMinorAmount(report.salesTotalMinor, 2), '1,415.00');
      expect(formatMinorAmount(report.remainingMinor, 2), '330.00');
      expect(report.isDeficit, isFalse);
    });

    test('represents a deficit as a negative remaining amount', () {
      final report = _report(
        storeId: 'test-store',
        yesterdayMinor: 10000,
        expenses: [_manualExpense('e1', 'مصروف', 12550)],
      );
      report.validate();
      expect(report.remainingMinor, -2550);
      expect(report.isDeficit, isTrue);
      expect(formatMinorAmount(report.remainingMinor, 2), '-25.50');
    });

    test('retains three decimal places for currencies such as KWD', () {
      final minor = amountToMinor(1.234, 3);
      expect(minor, 1234);
      expect(formatMinorAmount(minor, 3), '1.234');
    });

    test('normalizes currency aliases without combining unlike currencies', () {
      expect(normalizeCurrencyKey('SAR'), normalizeCurrencyKey('ر.س'));
      expect(normalizeCurrencyKey('USD'), isNot(normalizeCurrencyKey('SAR')));
    });

    test('rejects an invalid IANA time zone in a report snapshot', () {
      expect(
        () => _report(
          storeId: 'test-store',
          timeZoneId: 'Mars/Olympus',
        ).validate(),
        throwsArgumentError,
      );
    });

    test('deduplicates repeated imported invoice IDs before summing', () {
      const source = DailyReportSource(
        localKey: 'invoice:9',
        kind: 'invoice',
        sourceId: 9,
        reference: 'FTR-0009',
        description: 'FTR-0009',
        sourceDescription: 'FTR-0009',
        amountMinor: 83000,
        sourceAmountMinor: 83000,
      );
      final sales = DailyReportSalesSnapshot.fromRecords([source, source]);
      expect(sales.amountMinor, 83000);
      expect(sales.sources, hasLength(1));
    });

    test('rejects the same imported invoice across yesterday and today', () {
      const source = DailyReportSource(
        localKey: 'invoice:9',
        kind: 'invoice',
        sourceId: 9,
        reference: 'FTR-0009',
        description: 'FTR-0009',
        sourceDescription: 'FTR-0009',
        amountMinor: 83000,
        sourceAmountMinor: 83000,
      );
      final report = DailyReport(
        storeId: 'test-store',
        storeName: 'المتجر',
        reportDateIso: '2026-12-14',
        currency: 'ر.س',
        currencyDecimals: 2,
        timezoneOffsetMinutes: 180,
        timezoneLabel: 'UTC+03:00',
        yesterdaySales: DailyReportSalesSnapshot.fromRecords([source]),
        todaySales: DailyReportSalesSnapshot.fromRecords([source]),
        expenses: const [],
        createdAtIso: '',
        updatedAtIso: '',
      );
      expect(report.validate, throwsArgumentError);
    });

    test(
      'serializes a fixed snapshot independent of later source-list changes',
      () {
        final snapshotItems = [_manualExpense('manual:1', 'الكهرباء', 80000)];
        final report = _report(
          storeId: 'test-store',
          yesterdayMinor: 83000,
          timeZoneId: 'Asia/Riyadh',
          expenses: snapshotItems,
        );
        final stored = report.toMap(nowIso: _now);
        snapshotItems[0] = _manualExpense('manual:1', 'تعديل المصدر', 1);
        final restored = DailyReport.fromMap(stored);
        expect(restored.expenses.single.description, 'الكهرباء');
        expect(restored.expenses.single.amountMinor, 80000);
        expect(restored.salesTotalMinor, 83000);
        expect(restored.timeZoneId, 'Asia/Riyadh');

        final legacy = Map<String, Object?>.from(stored)..remove('timezone_id');
        expect(DailyReport.fromMap(legacy).timeZoneId, StoreTimeZone.systemId);
      },
    );
  });

  test(
    'persists daily-report snapshots in isolated store databases and currency scopes',
    () async {
      DbHelper.activeStoreId = 'daily-report-test-a';
      final storeA = await DbHelper.openForTesting();
      DbHelper.activeStoreId = 'daily-report-test-b';
      final storeB = await DbHelper.openForTesting();
      try {
        DbHelper.activeStoreId = 'daily-report-test-a';
        final sourceItems = [_manualExpense('manual:1', 'الكهرباء', 80000)];
        final report = _report(
          storeId: 'daily-report-test-a',
          yesterdayMinor: 83000,
          todayMinor: 58500,
          timeZoneId: 'Asia/Riyadh',
          expenses: sourceItems,
        );
        final dbA = await storeA.database;
        final beforeInvoices = Sqflite.firstIntValue(
          await dbA.rawQuery('SELECT COUNT(*) FROM invoices'),
        );
        final beforeExpenses = Sqflite.firstIntValue(
          await dbA.rawQuery('SELECT COUNT(*) FROM expenses'),
        );
        final beforeJournal = Sqflite.firstIntValue(
          await dbA.rawQuery('SELECT COUNT(*) FROM journal'),
        );

        final reportId = await storeA.saveDailyReport(report);
        sourceItems[0] = _manualExpense('manual:1', 'تعديل لاحق للمصدر', 1);
        final restored = await storeA.getDailyReport(reportId);
        expect(restored!.expenses.single.description, 'الكهرباء');
        expect(restored.expenses.single.amountMinor, 80000);
        expect(restored.timeZoneId, 'Asia/Riyadh');

        await expectLater(
          storeA.saveDailyReport(report),
          throwsA(isA<StateError>()),
        );
        final usdReport = _report(
          storeId: 'daily-report-test-a',
          currency: 'USD',
          yesterdayMinor: 10000,
        );
        await storeA.saveDailyReport(usdReport);
        expect(await storeA.getDailyReports(), hasLength(2));

        expect(
          Sqflite.firstIntValue(
            await dbA.rawQuery('SELECT COUNT(*) FROM invoices'),
          ),
          beforeInvoices,
        );
        expect(
          Sqflite.firstIntValue(
            await dbA.rawQuery('SELECT COUNT(*) FROM expenses'),
          ),
          beforeExpenses,
        );
        expect(
          Sqflite.firstIntValue(
            await dbA.rawQuery('SELECT COUNT(*) FROM journal'),
          ),
          beforeJournal,
        );

        DbHelper.activeStoreId = 'daily-report-test-b';
        expect(await storeB.getDailyReports(), isEmpty);
        final reportB = _report(
          storeId: 'daily-report-test-b',
          todayMinor: 9000,
          timeZoneId: 'America/New_York',
        );
        await storeB.saveDailyReport(reportB);
        final restoredB = await storeB.getDailyReports();
        expect(restoredB, hasLength(1));
        expect(restoredB.single.timeZoneId, 'America/New_York');

        DbHelper.activeStoreId = 'daily-report-test-a';
        expect(await storeA.getDailyReports(), hasLength(2));
      } finally {
        DbHelper.activeStoreId = 'daily-report-test-a';
        await (await storeA.database).close();
        DbHelper.activeStoreId = 'daily-report-test-b';
        await (await storeB.database).close();
        DbHelper.activeStoreId = 'default';
      }
    },
  );
}
