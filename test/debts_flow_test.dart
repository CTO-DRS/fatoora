import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/debts/debt_engine.dart';
import 'package:fatoora/models/debt.dart';
import 'package:fatoora/screens/debts_screen.dart';
import 'package:fatoora/services/debts_summary_pdf_service.dart';
import 'package:fatoora/services/debt_statement_pdf_service.dart';
import 'package:fatoora/services/invoices_provider.dart';
import 'package:fatoora/services/settings_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  debtsPart2();
  debtAlerts();
  test('CRUD: حفظ ودفعات وسقف السداد وحذف بالدفعات', () async {
    final db = DbHelper.instance;
    final saved = await db.saveDebt(
      Debt(
        direction: DebtDirection.owedToMe,
        party: 'خالد',
        amount: 500,
        dateIso: '2026-12-01',
        dueIso: '2026-12-10',
        currency: 'ر.س',
      ),
    );
    expect(saved.id, isNotNull);
    await db.addDebtPayment(
      DebtPayment(debtId: saved.id!, amount: 200, dateIso: '2026-12-02'),
    );
    expect(
      () => db.addDebtPayment(
        DebtPayment(debtId: saved.id!, amount: 400, dateIso: '2026-12-03'),
      ),
      throwsA(isA<ArgumentError>()),
    );
    expect(
      () => db.addDebtPayment(
        DebtPayment(debtId: saved.id!, amount: 0, dateIso: '2026-12-03'),
      ),
      throwsA(isA<ArgumentError>()),
    );
    var all = await db.getDebts();
    final d = all.firstWhere((x) => x.id == saved.id);
    expect(d.paid, 200);
    expect(d.remaining, 300);
    await db.addDebtPayment(
      DebtPayment(debtId: saved.id!, amount: 300, dateIso: '2026-12-04'),
    );
    all = await db.getDebts();
    expect(all.firstWhere((x) => x.id == saved.id).isSettled, true);
    await db.deleteDebt(saved.id!);
    all = await db.getDebts();
    expect(all.any((x) => x.id == saved.id), false);
    expect(
      () => db.saveDebt(
        Debt(
          direction: DebtDirection.iOwe,
          party: '',
          amount: 1,
          dateIso: '2026-12-01',
        ),
      ),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('النسخ الاحتياطي يحمل جدولي الديون', () async {
    final db = DbHelper.instance;
    final d = await db.saveDebt(
      Debt(
        direction: DebtDirection.iOwe,
        party: 'ن',
        amount: 50,
        dateIso: '2026-12-01',
      ),
    );
    await db.addDebtPayment(
      DebtPayment(debtId: d.id!, amount: 10, dateIso: '2026-12-02'),
    );
    final snap = await db.readBackupSnapshot();
    expect(snap.containsKey('debts'), true);
    expect(snap['debt_payments']!.isNotEmpty, true);
  });

  testWidgets('الشاشة: لوحة الإجماليات وقائمة الأطراف وإضافة دين', (t) async {
    await t.runAsync(() async {
      await DbHelper.instance.saveDebt(
        Debt(
          direction: DebtDirection.owedToMe,
          party: 'مؤسسة الأمل',
          amount: 1500,
          dateIso: '2026-10-01',
          dueIso: '2026-11-01',
          currency: 'ر.س',
        ),
      );
      await DbHelper.instance.saveDebt(
        Debt(
          direction: DebtDirection.iOwe,
          party: 'مورد القرطاسية',
          amount: 400,
          dateIso: '2026-12-01',
          currency: 'ر.س',
        ),
      );
    });
    await t.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(
            create: (_) => InvoicesProvider(DbHelper.instance),
          ),
          ChangeNotifierProvider(create: (_) => SettingsProvider()),
        ],
        child: const MaterialApp(home: DebtsScreen()),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 120)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(const Key('debts_recv')), findsOneWidget);
    expect(find.text('مؤسسة الأمل'), findsOneWidget);
    expect(find.byKey(const Key('debts_add')), findsOneWidget);
    await t.tap(find.text('عليّ (التزامات)'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('مورد القرطاسية'), findsOneWidget);
  });

  test('إشعار الديون: متأخر لي واستحقاق اليوم', () {
    final now = DateTime(2026, 12, 7);
    final items = DebtEngine.fromManual([
      Debt(
        id: 1,
        direction: DebtDirection.owedToMe,
        party: 'أ',
        amount: 10,
        dateIso: '2026-11-01',
        dueIso: '2026-12-01',
      ),
      Debt(
        id: 2,
        direction: DebtDirection.iOwe,
        party: 'ب',
        amount: 10,
        dateIso: '2026-11-01',
        dueIso: '2026-12-07',
      ),
    ]);
    final r = DebtEngine.dueReminder(DebtEngine.parties(items), now: now)!;
    expect(r.body, contains('متأخرة لك'));
    expect(r.body, contains('عليك'));
    expect(DebtEngine.dueReminder(const [], now: now), isNull);
  });
}

void debtsPart2() {
  test('تقرير الديون الشامل PDF يُولَّد ويحمل التوقيع', () async {
    final items = DebtEngine.fromManual([
      Debt(
        id: 1,
        direction: DebtDirection.owedToMe,
        party: 'أ',
        amount: 100,
        dateIso: '2026-11-01',
        dueIso: '2026-11-10',
        currency: 'ر.س',
      ),
      Debt(
        id: 2,
        direction: DebtDirection.iOwe,
        party: 'ب',
        amount: 50,
        dateIso: '2026-11-01',
        currency: 'ر.س',
      ),
    ]);
    final parties = DebtEngine.parties(items);
    final bytes = await DebtsSummaryPdfService.build(
      parties,
      DebtEngine.summarize(parties),
      now: DateTime(2026, 12, 7),
    );
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(bytes.length, greaterThan(2000));
    final st = await DebtStatementPdfService.build(
      parties.first,
      now: DateTime(2026, 12, 7),
    );
    expect(String.fromCharCodes(st.take(5)), '%PDF-');
  });
}

void debtAlerts() {
  group('تنبيهات المواعيد', () {
    test('قبل الاستحقاق بيوم وفي يومه، الأقرب أولاً، وما فات يُتجاهل', () {
      final parties = DebtEngine.parties(
        DebtEngine.fromManual([
          Debt(
            id: 1,
            direction: DebtDirection.owedToMe,
            party: 'علي',
            amount: 500,
            dateIso: '2026-12-01',
            dueIso: '2026-12-10',
            currency: 'ر.س',
          ),
          Debt(
            id: 2,
            direction: DebtDirection.iOwe,
            party: 'مورد',
            amount: 90,
            dateIso: '2026-12-01',
            dueIso: '2026-12-05',
            currency: 'ر.س',
          ),
        ]),
      );
      final a = DebtEngine.upcomingAlerts(
        parties,
        now: DateTime(2026, 12, 7, 12),
      );
      expect(a.length, 2);
      expect(a[0].when, DateTime(2026, 12, 9, 9));
      expect(a[0].body, contains('علي'));
      expect(a[1].when, DateTime(2026, 12, 10, 9));
      expect(a[0].id, DebtEngine.alertIdBase);
      expect(a[1].id, DebtEngine.alertIdBase + 1);
    });
  });
}
