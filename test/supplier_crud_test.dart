/// اختبارات: تعديل/حذف المورد (البند 11) — نقي مع قاعدة بيانات FFI.
library;

import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/inventory/inventory_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _helpers = <DbHelper>[];

Future<DbHelper> _openDb() async {
  final helper = await DbHelper.openForTesting();
  _helpers.add(helper);
  return helper;
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  tearDown(() async {
    for (final h in _helpers) {
      await (await h.database).close();
    }
    _helpers.clear();
  });

  group('saveSupplier + deleteSupplier', () {
    test('حفظ مورد جديد ثم قراءته', () async {
      final db = await _openDb();
      await db.saveSupplier(
        SupplierRecord(
          name: 'مورد النور',
          phone: '0501234567',
          address: 'الرياض',
          note: 'موزع رئيسي',
        ),
      );
      final suppliers = await db.getSuppliers();
      expect(suppliers.any((s) => s.name == 'مورد النور'), isTrue);
      final s = suppliers.firstWhere((s) => s.name == 'مورد النور');
      expect(s.phone, '0501234567');
      expect(s.address, 'الرياض');
      expect(s.note, 'موزع رئيسي');
    });

    test('تعديل مورد محفوظ', () async {
      final db = await _openDb();
      await db.saveSupplier(SupplierRecord(name: 'مورد'));
      final suppliers = await db.getSuppliers();
      final s = suppliers.firstWhere((su) => su.name == 'مورد');
      await db.saveSupplier(
        SupplierRecord(
          id: s.id,
          name: 'مورد محدّث',
          phone: '0555',
          address: 'جدة',
          note: 'محدّث',
        ),
      );
      final after = await db.getSuppliers();
      expect(after.any((su) => su.name == 'مورد محدّث'), isTrue);
      expect(after.any((su) => su.name == 'مورد'), isFalse);
      final updated = after.firstWhere((su) => su.name == 'مورد محدّث');
      expect(updated.phone, '0555');
      expect(updated.address, 'جدة');
    });

    test('حذف مورد غير مستخدم ينجح', () async {
      final db = await _openDb();
      await db.saveSupplier(SupplierRecord(name: 'مورد للحذف'));
      final s = (await db.getSuppliers()).firstWhere(
        (su) => su.name == 'مورد للحذف',
      );
      final ok = await db.deleteSupplier(s.id!);
      expect(ok, isTrue);
      final after = await db.getSuppliers();
      expect(after.any((su) => su.name == 'مورد للحذف'), isFalse);
    });

    test('حذف مورد مستخدم في مشتريات يُرفض (يعيد false)', () async {
      final db = await _openDb();
      await db.saveSupplier(SupplierRecord(name: 'مورد مشتريات'));
      final s = (await db.getSuppliers()).firstWhere(
        (su) => su.name == 'مورد مشتريات',
      );
      // إضافة مشتريات مرتبطة بالاسم.
      await db.savePurchase(
        PurchaseDoc(
          supplierName: 'مورد مشتريات',
          dateIso: '2026-12-01T09:00:00.000',
          currency: 'SAR',
          lines: [PurchaseLine(itemName: 'صنف', quantity: 1, unitCost: 10)],
        ),
      );
      final ok = await db.deleteSupplier(s.id!);
      expect(ok, isFalse);
      // المورد ما زال موجوداً.
      final after = await db.getSuppliers();
      expect(after.any((su) => su.name == 'مورد مشتريات'), isTrue);
    });

    test('حذف مورد غير موجود يعيد false', () async {
      final db = await _openDb();
      final ok = await db.deleteSupplier(99999);
      expect(ok, isFalse);
    });

    test('SupplierRecord.toMap يُنتج خريطة صحيحة', () {
      final now = '2026-12-01T09:00:00.000';
      final s = SupplierRecord(
        id: 5,
        name: 'مورد',
        phone: '0500',
        address: 'عنوان',
        note: 'ملاحظة',
      );
      final m = s.toMap(nowIso: now);
      expect(m['id'], 5);
      expect(m['name'], 'مورد');
      expect(m['phone'], '0500');
      expect(m['updated_at'], now);
      expect(
        m.containsKey('created_at'),
        isFalse,
      ); // id != null → no created_at
    });

    test('SupplierRecord.toMap لمورد جديد يضمّ created_at', () {
      final now = '2026-12-01T09:00:00.000';
      final s = SupplierRecord(name: 'مورد جديد');
      final m = s.toMap(nowIso: now);
      expect(m.containsKey('id'), isFalse);
      expect(m['created_at'], now);
      expect(m['updated_at'], now);
    });
  });
}
