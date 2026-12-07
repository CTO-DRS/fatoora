import 'package:fatoora/screens/general_ledger_screen.dart';
import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/accounting/double_entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  testWidgets('الشاشة تعرض رصيد الإقفال من القيود', (t) async {
    await t.runAsync(() async {
      await DbHelper.instance.postBalancedEntry(
        const BalancedEntry(
          dateIso: '2026-12-01',
          currency: 'SAR',
          sourceType: 'manual',
          sourceId: 9001,
          entryGroup: 'manual_9001',
          description: 'اختبار',
          lines: [
            JournalLine(account: 'cash', debit: 300),
            JournalLine(account: 'sales', credit: 300),
          ],
        ),
      );
      await DbHelper.instance.postBalancedEntry(
        const BalancedEntry(
          dateIso: '2026-12-02',
          currency: 'SAR',
          sourceType: 'manual',
          sourceId: 9002,
          entryGroup: 'manual_9002',
          description: 'اختبار2',
          lines: [
            JournalLine(account: 'cash', credit: 100),
            JournalLine(account: 'expenses', debit: 100),
          ],
        ),
      );
    });
    await t.pumpWidget(const MaterialApp(home: GeneralLedgerScreen()));
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(const Key('ledger_closing')), findsOneWidget);
    expect(
      (t.widget(find.byKey(const Key('ledger_closing'))) as Text).data,
      contains('200'),
    );
  });
}
