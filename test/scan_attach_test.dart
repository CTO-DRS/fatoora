import 'dart:io';

import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/models/catalog_item.dart';
import 'package:fatoora/models/scan_record.dart';
import 'package:fatoora/scanning/barcode_service.dart';
import 'package:fatoora/screens/scan_attachments_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  tearDown(DbHelper.clearInstanceForTesting);

  test('الباركود: أكثر من رمز للصنف الواحد يُطابَق', () {
    final item = CatalogItemRecord(
      key: 't:سكر',
      name: 'سكر',
      barcode: '6281000000011, 6281000000028',
    );
    expect(BarcodeService.lookup('6281000000028', [item]).found, isTrue);
    expect(BarcodeService.lookup('6281000000011', [item]).found, isTrue);
    expect(BarcodeService.lookup('123', [item]).found, isFalse);
  });

  testWidgets('ورقة المرفقات: تعرض المرتبط فقط وفك الربط يبقيه في الأرشيف', (
    t,
  ) async {
    late DbHelper db;
    await t.runAsync(() async {
      db = await DbHelper.openForTesting(
        path:
            '${Directory.systemTemp.path}/fatoora_att_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      DbHelper.setInstanceForTesting(db);
      await db.saveScan(
        ScanRecord(
          createdAtIso: '2026-12-07T10:00:00',
          title: 'إيصال استلام',
          pages: ['a.jpg'],
          linkedType: 'invoice',
          linkedId: 5,
        ),
      );
      await db.saveScan(
        ScanRecord(
          createdAtIso: '2026-12-07T10:05:00',
          title: 'مستند آخر',
          pages: ['b.jpg'],
          linkedType: 'invoice',
          linkedId: 6,
        ),
      );
    });
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: TextButton(
              onPressed: () => showScanAttachments(
                c,
                linkedType: 'invoice',
                linkedId: 5,
                label: 'فاتورة 5',
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pump();
    for (var i = 0; i < 4; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 80)));
      await t.pump();
    }
    await t.pump(const Duration(seconds: 1));
    expect(find.text('إيصال استلام'), findsOneWidget);
    expect(find.text('مستند آخر'), findsNothing);
    await t.tap(find.byIcon(Icons.link_off_rounded));
    await t.pump();
    for (var i = 0; i < 10; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
      await t.pump();
    }
    expect(find.byKey(const Key('attach_empty')), findsOneWidget);
    await t.runAsync(() async {
      expect((await db.getScans(linkedType: 'invoice', linkedId: 5)), isEmpty);
      expect((await db.getScans()).length, 2);
    });
  });
}
