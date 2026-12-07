import 'dart:io';

import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/models/scan_record.dart';
import 'package:fatoora/screens/document_hub_screen.dart';
import 'package:fatoora/services/settings_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(DbHelper.clearInstanceForTesting);

  testWidgets('المركز: أزرار الالتقاط ظاهرة والمستندات المحفوظة تُعرض', (
    t,
  ) async {
    await t.runAsync(() async {
      final db = await DbHelper.openForTesting(
        path:
            '${Directory.systemTemp.path}/fatoora_hub_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      DbHelper.setInstanceForTesting(db);
      await db.saveScan(
        ScanRecord(
          createdAtIso: '2026-12-07T10:00:00',
          kind: 'contract',
          title: 'عقد إيجار المحل',
          pages: ['a.jpg'],
        ),
      );
    });
    await t.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => SettingsProvider(),
        child: const MaterialApp(home: DocumentHubScreen()),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 80)));
      await t.pump();
    }
    expect(find.byKey(const Key('doc_camera')), findsOneWidget);
    expect(find.byKey(const Key('doc_gallery')), findsOneWidget);
    expect(find.byKey(const Key('doc_qr')), findsOneWidget);
    expect(find.text('عقد إيجار المحل'), findsOneWidget);
    expect(find.textContaining('عقد'), findsWidgets);
  });
}
