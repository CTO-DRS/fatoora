/// اختبار: حفظ المصروف في شاشة المصروفات ملفوف بـ `DbHelper.guardWrite`
/// عبر `guardSaveExpense`، بحيث يُرفع عدّاد الكتابة أثناء الحفظ ويُمنع
/// تبديل المتجر حتى اكتماله.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/models/expense.dart';
import 'package:fatoora/services/store_write_guard.dart';

class _SpyDb extends DbHelper {
  _SpyDb() : super.forStub();
  final Completer<int> gate = Completer<int>();
  bool saveExpenseCalled = false;

  @override
  Future<int> saveExpense(ExpenseRecord e) async {
    saveExpenseCalled = true;
    return gate.future;
  }
}

ExpenseRecord _record() => ExpenseRecord(
  title: 'فاتورة كهرباء',
  amount: 150,
  dateIso: DateTime.now().toIso8601String(),
  currency: 'SAR',
);

void main() {
  setUp(() {
    DbHelper.activeStoreId = 'default';
  });

  test(
    'guardSaveExpense يرفع عدّاد الكتابة ويمنع تبديل المتجر أثناء الحفظ',
    () async {
      expect(DbHelper.isWriteInProgress, isFalse);
      final db = _SpyDb();

      final future = guardSaveExpense(_record(), db: db);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(db.saveExpenseCalled, isTrue);
      expect(
        DbHelper.isWriteInProgress,
        isTrue,
        reason: 'العدّاد مرفوع أثناء حفظ المصروف',
      );
      expect(() => db.switchStore('branch_c'), throwsA(isA<StateError>()));

      db.gate.complete(9);
      await future;
      expect(DbHelper.isWriteInProgress, isFalse);
    },
  );

  test('guardSaveExpense يُنقص العدّاد حتى عند فشل saveExpense', () async {
    final db = _SpyDb();
    final future = guardSaveExpense(_record(), db: db);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(DbHelper.isWriteInProgress, isTrue);
    db.gate.completeError(StateError('فشل مقصود'));
    await expectLater(future, throwsA(isA<StateError>()));
    expect(DbHelper.isWriteInProgress, isFalse);
  });
}
