import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/screens/documents_screen.dart';
import 'package:fatoora/security/access_control.dart';
import 'package:fatoora/services/invoices_provider.dart';
import 'package:fatoora/services/settings_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

InvoiceDoc inv(String n, double total, double paid, {bool draft = false}) =>
    InvoiceDoc(
      docNumber: n,
      docType: DocType.invoice,
      dateIso: '2026-12-01T10:00:00.000',
      clientName: 'عميل $n',
      currency: 'ر.س',
      paidAmount: paid,
      isDraft: draft,
      items: [
        InvoiceItem(
          id: 'i$n',
          code: 'D',
          type: 'صنف',
          quantity: 1,
          unitPrice: total,
        ),
      ],
      createdAtIso: '2026-12-01',
      updatedAtIso: '2026-12-01',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('payable: يستبعد المدفوع والمسودة والعروض', () {
    final q = inv('Q', 50, 0)..docType = DocType.quotation;
    final r = payableDocs([
      inv('A', 100, 0),
      inv('B', 100, 100),
      inv('C', 100, 0, draft: true),
      q,
    ]);
    expect(r.map((d) => d.docNumber), ['A']);
  });

  testWidgets('السداد الجماعي: تحديد بضغطة مطوّلة ثم تأكيد يسدد المتبقي', (
    t,
  ) async {
    late DbHelper testDb;
    late int idA;
    await t.runAsync(() async {
      testDb = await DbHelper.openForTesting();
      DbHelper.setInstanceForTesting(testDb);
      idA = await testDb.saveInvoice(inv('BP-1', 100, 0));
    });
    addTearDown(() async {
      await t.pumpWidget(const SizedBox.shrink());
      DbHelper.clearInstanceForTesting();
      await (await testDb.database).close();
    });
    await t.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(
            create: (_) => InvoicesProvider(DbHelper.instance)..load(),
          ),
          ChangeNotifierProvider(create: (_) => SettingsProvider()),
          ChangeNotifierProvider<AccessSession>(
            create: (_) => AccessSession(
              UsersRepository(() => DbHelper.instance.database),
              nowIso: () => DateTime.now().toIso8601String(),
            )..load(),
          ),
        ],
        child: const MaterialApp(home: DocumentsScreen()),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 120)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('عميل BP-1'), findsOneWidget);
    await t.longPress(find.text('عميل BP-1'));
    await t.pump();
    expect(find.byKey(const Key('docs_sel_pay')), findsOneWidget);
    await t.tap(find.byKey(const Key('docs_sel_pay')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('bulk_pay_confirm')), findsOneWidget);
    await t.tap(find.byKey(const Key('bulk_pay_confirm')));
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
      await t.pump(const Duration(milliseconds: 100));
    }
    final after = await t.runAsync(() => testDb.getInvoice(idA));
    expect(after!.paidAmount, 100);
    final rv = await t.runAsync(() => testDb.getReceiptVouchers(limit: 10));
    expect(rv!.length, 1);
    expect(rv.first.amount, 100);
    expect(rv.first.invoiceRef, 'BP-1');
  });
}
