/// اختبارات: استعادة نسخ احتياطية حقيقية بصيغة v14 و v15 و v16 على
/// قاعدة بيانات الإصدار v17. تُثبت أنّ القارئ يقبل الإصدارات الأقدم،
/// ويعبّئ الأعمدة الأحدث (image_path و category و dozen_price و
/// model_number و cost_center_id وغيرها) بقيم افتراضية آمنة، وأنّ
/// الاستعادة الكاملة تنجح دون فقد أي سجل.
library;

import 'dart:convert';

import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/database/migrations.dart' show kDbVersion;
import 'package:fatoora/services/backup_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _helpers = <DbHelper>[];

Future<DbHelper> _openDb() async {
  final helper = await DbHelper.openForTesting();
  _helpers.add(helper);
  return helper;
}

/// الأعمدة التي أُضيفت على جدول catalog_items بعد كل إصدار. تُزال من
/// نسخة v17 لمحاكاة نسخة ذلك الإصدار التراثي بدقة.
const Map<int, List<String>> _catalogColsAddedAfter = {
  14: ['image_path', 'category', 'dozen_price', 'model_number'],
  15: ['dozen_price', 'model_number'],
  16: ['model_number'],
};

/// عمود expenses.cost_center_id أُضيف في v14، فيُزال فقط لمحاكاة ما قبل v14.
const List<String> _expenseColsAddedAfterV13 = ['cost_center_id'];

Map<String, Object?> _stripKeys(Map<String, Object?> row, List<String> keys) {
  final copy = Map<String, Object?>.from(row);
  for (final key in keys) {
    copy.remove(key);
  }
  return copy;
}

Map<String, Object?> _buildLegacyPayload({
  required Map<String, Object?> v17Payload,
  required int legacyVersion,
}) {
  final tables = <String, Object?>{};
  for (final entry in (v17Payload['business_tables']! as Map).entries) {
    final table = entry.key as String;
    final rows = entry.value as List;
    final rowsCopy = <Object?>[
      for (final row in rows)
        _stripRowForVersion(table, row as Map<String, Object?>, legacyVersion),
    ];
    tables[table] = rowsCopy;
  }
  final payload = Map<String, Object?>.from(v17Payload)
    ..['database_version'] = legacyVersion
    ..['business_tables'] = tables;
  return payload;
}

Map<String, Object?> _stripRowForVersion(
  String table,
  Map<String, Object?> row,
  int legacyVersion,
) {
  if (table == 'catalog_items') {
    final cols = _catalogColsAddedAfter[legacyVersion];
    if (cols != null) return _stripKeys(row, cols);
  }
  if (table == 'expenses' && legacyVersion < 14) {
    return _stripKeys(row, _expenseColsAddedAfterV13);
  }
  return Map<String, Object?>.from(row);
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  tearDown(() async {
    for (final helper in _helpers) {
      await (await helper.database).close();
    }
    _helpers.clear();
  });

  test(
    'parseBackup يقبل نسخة بصيغة v14 ويعبّئ أعمدة v15/v16/v17 بالافتراضي',
    () {
      final v17 = _buildV17Payload();
      final v14Payload = _buildLegacyPayload(
        v17Payload: v17,
        legacyVersion: 14,
      );
      // التأكيد أنّ المحاكاة فعلاً أزالت الأعمدة الأحدث.
      final catalogRows =
          (v14Payload['business_tables']! as Map)['catalog_items']! as List;
      expect(catalogRows, hasLength(1));
      expect(catalogRows.single, isNot(contains('image_path')));
      expect(catalogRows.single, isNot(contains('category')));
      expect(catalogRows.single, isNot(contains('dozen_price')));
      expect(catalogRows.single, isNot(contains('model_number')));
      expect(v14Payload['database_version'], 14);

      final data = BackupService.parseBackup(jsonEncode(v14Payload));
      expect(data.hasFullSnapshot, isTrue);
      expect(data.catalogItems, hasLength(1));
      final item = data.catalogItems.single;
      // القيم الأحدث تُعبّأ بالافتراضي الموروث من الترحيلات.
      expect(item.imagePath, '');
      expect(item.category, '');
      expect(item.dozenPrice, isNull);
      expect(item.modelNumber, '');
      // القيم الأصلية من النسخة تبقى محفوظة.
      expect(item.name, 'خاتم ذهب');
      expect(item.code, 'SKU-GOLD-001');
    },
  );

  test('parseBackup يقبل نسخة بصيغة v15 ويعبّئ أعمدة v16/v17 فقط', () {
    final v17 = _buildV17Payload();
    final v15Payload = _buildLegacyPayload(v17Payload: v17, legacyVersion: 15);
    final catalogRows =
        (v15Payload['business_tables']! as Map)['catalog_items']! as List;
    // v15 لديه image_path و category لكن يفتقد dozen_price و model_number.
    expect(catalogRows.single, contains('image_path'));
    expect(catalogRows.single, contains('category'));
    expect(catalogRows.single, isNot(contains('dozen_price')));
    expect(catalogRows.single, isNot(contains('model_number')));

    final data = BackupService.parseBackup(jsonEncode(v15Payload));
    final item = data.catalogItems.single;
    // image_path و category محفوظتان من النسخة.
    expect(item.imagePath, 'img/gold-ring.jpg');
    expect(item.category, 'مجوهرات');
    // الأحدث معبّأ بالافتراضي.
    expect(item.dozenPrice, isNull);
    expect(item.modelNumber, '');
  });

  test('parseBackup يقبل نسخة بصيغة v16 ويعبّئ عمود v17 فقط', () {
    final v17 = _buildV17Payload();
    final v16Payload = _buildLegacyPayload(v17Payload: v17, legacyVersion: 16);
    final catalogRows =
        (v16Payload['business_tables']! as Map)['catalog_items']! as List;
    expect(catalogRows.single, contains('image_path'));
    expect(catalogRows.single, contains('category'));
    expect(catalogRows.single, contains('dozen_price'));
    expect(catalogRows.single, isNot(contains('model_number')));

    final data = BackupService.parseBackup(jsonEncode(v16Payload));
    final item = data.catalogItems.single;
    expect(item.imagePath, 'img/gold-ring.jpg');
    expect(item.category, 'مجوهرات');
    expect(item.dozenPrice, 1200.0);
    expect(item.modelNumber, '');
  });

  test('parseBackup يرفض نسخة من إصدار أحدث من التطبيق (v18 على v17)', () {
    final v17 = _buildV17Payload();
    final future = Map<String, Object?>.from(v17)
      ..['database_version'] = kDbVersion + 1;
    expect(
      () => BackupService.parseBackup(jsonEncode(future)),
      throwsA(isA<FormatException>()),
    );
  });

  test('استعادة كاملة لنسخة v14 على قاعدة v17 تنجح وتحفظ البيانات', () async {
    final source = await _openDb();
    await _seedRichCatalog(source);
    final snapshot = await source.readBackupSnapshot();
    final v17 = BackupService.buildFullBackupJson(
      snapshot,
      defaultCurrency: 'SAR',
    );
    final v14Payload = _buildLegacyPayload(v17Payload: v17, legacyVersion: 14);
    final encoded = jsonEncode(v14Payload);

    final target = await _openDb();
    final db = await target.database;
    // ندرج صفّاً عشوائياً سابقاً لنؤكد أنّ الاستعادة تستبدله بالكامل.
    await db.insert('catalog_items', {
      'key': 't:قديم',
      'name': 'قديم',
      'code': '',
      'unit': '',
      'default_price': null,
      'note': '',
      'min_stock': 0,
      'lead_days': 0,
      'pack_size': 0,
      'barcode': '',
      'sale_unit': '',
      'purchase_unit': '',
      'image_path': '',
      'category': '',
      'model_number': '',
      'created_at': '2026-01-01',
      'updated_at': '2026-01-01',
    });

    final data = BackupService.parseBackup(encoded);
    expect(data.hasFullSnapshot, isTrue);
    await target.replaceAllBackupTables(data.businessTables);

    final restored = await target.readBackupSnapshot();
    final catalog = restored['catalog_items']!;
    // صفنا العشوائي السابق اختفى (استبدال كامل) وبقي صنف الذهب.
    expect(catalog.any((r) => r['name'] == 'قديم'), isFalse);
    final goldRow = catalog.firstWhere((r) => r['name'] == 'خاتم ذهب');
    // الأعمدة الأحدث معبّأة بقيم افتراضية صالحة بعد الاستعادة.
    expect(goldRow['image_path'], '');
    expect(goldRow['category'], '');
    expect(goldRow['dozen_price'], isNull);
    expect(goldRow['model_number'], '');
    // البيانات الأصلية محفوظة.
    expect(goldRow['code'], 'SKU-GOLD-001');
  });

  test(
    'استعادة كاملة لنسخة v16 على قاعدة v17 تنجح بالأعمدة الموجودة',
    () async {
      final source = await _openDb();
      await _seedRichCatalog(source);
      final snapshot = await source.readBackupSnapshot();
      final v17 = BackupService.buildFullBackupJson(
        snapshot,
        defaultCurrency: 'SAR',
      );
      final v16Payload = _buildLegacyPayload(
        v17Payload: v17,
        legacyVersion: 16,
      );
      final encoded = jsonEncode(v16Payload);

      final target = await _openDb();
      final data = BackupService.parseBackup(encoded);
      await target.replaceAllBackupTables(data.businessTables);

      final restored = await target.readBackupSnapshot();
      final row = restored['catalog_items']!.single;
      // dozen_price محفوظ من النسخة، model_number معبّأ بالافتراضي.
      expect(row['dozen_price'], 1200.0);
      expect(row['model_number'], '');
      expect(row['image_path'], 'img/gold-ring.jpg');
      expect(row['category'], 'مجوهرات');
    },
  );

  test('استعادة نسخة v27 بلا جدول التقارير اليومية تنجح على v29', () async {
    final payload = _buildV17Payload()..['database_version'] = 27;
    final tables = Map<String, Object?>.from(payload['business_tables']! as Map)
      ..remove('daily_reports');
    payload['business_tables'] = tables;

    final data = BackupService.parseBackup(jsonEncode(payload));
    expect(data.businessTables['daily_reports'], isEmpty);

    final target = await _openDb();
    await target.replaceAllBackupTables(data.businessTables);
    final restored = await target.readBackupSnapshot();
    expect(restored['daily_reports'], isEmpty);
  });
}

/// يبني محتوى نسخة v17 نظيف يحتوي صنف كتالوج واحد بأعمدة v15/v16/v17
/// مأهولة، لاستعماله كأساس لمحاكاة النسخ التراثية بقص الأعمدة.
Map<String, Object?> _buildV17Payload() {
  final now = '2026-11-30T10:00:00.000';
  final tables = <String, List<Map<String, Object?>>>{
    for (final t in DbHelper.backupTableNames) t: <Map<String, Object?>>[],
  };
  tables['accounts'] = [
    {
      'id': 1,
      'key': 'cash',
      'code': '1.1.1',
      'name': 'الصندوق',
      'type': 'asset',
      'parent_key': 'current_assets',
      'is_system': 1,
      'is_active': 1,
      'created_at': now,
    },
  ];
  tables['cost_centers'] = [
    {
      'id': 1,
      'key': 'main',
      'code': 'CC-1',
      'name': 'الرئيسي',
      'parent_id': null,
      'is_active': 1,
      'created_at': now,
    },
  ];
  tables['customers'] = [
    {
      'id': 1,
      'name': 'عميل الآجل',
      'phone': '0500000000',
      'address': '',
      'note': '',
      'tax_number': '',
      'preferred_currency': '',
      'credit_days': 30,
      'default_vat': 0.0,
      'created_at': now,
      'updated_at': now,
    },
  ];
  tables['catalog_items'] = [
    {
      'id': 1,
      'key': 't:خاتم ذهب',
      'name': 'خاتم ذهب',
      'code': 'SKU-GOLD-001',
      'unit': 'قطعة',
      'default_price': 500.0,
      'note': '',
      'min_stock': 2.0,
      'lead_days': 5,
      'pack_size': 1.0,
      'last_cost': 480.0,
      'avg_cost': 470.0,
      'barcode': '6290000000001',
      'sale_unit': 'قطعة',
      'purchase_unit': 'قطعة',
      'wholesale_price': 450.0,
      'dozen_price': 1200.0,
      'image_path': 'img/gold-ring.jpg',
      'category': 'مجوهرات',
      'model_number': 'GR-7',
      'created_at': now,
      'updated_at': now,
    },
  ];
  return BackupService.buildFullBackupJson(tables, defaultCurrency: 'SAR');
}

/// يبذر صنف كتالوج واحد بأعمدة v15/v16/v17 مأهولة في قاعدة حقيقية.
Future<void> _seedRichCatalog(DbHelper helper) async {
  final now = DateTime(2026, 11, 30, 10).toIso8601String();
  final db = await helper.database;
  await db.insert('catalog_items', {
    'key': 't:خاتم ذهب',
    'name': 'خاتم ذهب',
    'code': 'SKU-GOLD-001',
    'unit': 'قطعة',
    'default_price': 500.0,
    'note': '',
    'min_stock': 2.0,
    'lead_days': 5,
    'pack_size': 1.0,
    'last_cost': 480.0,
    'avg_cost': 470.0,
    'barcode': '6290000000001',
    'sale_unit': 'قطعة',
    'purchase_unit': 'قطعة',
    'wholesale_price': 450.0,
    'dozen_price': 1200.0,
    'image_path': 'img/gold-ring.jpg',
    'category': 'مجوهرات',
    'model_number': 'GR-7',
    'created_at': now,
    'updated_at': now,
  });
}
