import 'dart:io';

import 'package:fatoora/assistant/assistant_engine.dart';
import 'package:fatoora/assistant/catalog_builder.dart';
import 'package:fatoora/commerce/product_card_composer.dart';
import 'package:fatoora/commerce/product_card_templates.dart';
import 'package:fatoora/models/catalog_item.dart';
import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/services/invoices_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

AssistantDraft _draft() => AssistantDraft()
  ..name = 'قوارير رياضية'
  ..category = 'أدوات'
  ..description = 'خفيفة'
  ..price = 15
  ..unit = 'دزينة'
  ..pack = '12 حبة';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  tearDown(DbHelper.clearInstanceForTesting);

  test('أوامر الإضافة للأصناف تُفهم والتحيات لا', () {
    for (final t in [
      'أضف للأصناف',
      'ضيف في الأصناف',
      'احفظ في الأصناف',
      'اضف المنتج الى الاصناف',
      'سجل في الكتالوج',
    ]) {
      expect(AssistantEngine.isAddToCatalog(t), isTrue, reason: t);
    }
    for (final t in ['مرحبا', 'سعره 15', 'خصم 20%', 'لا']) {
      expect(AssistantEngine.isAddToCatalog(t), isFalse, reason: t);
    }
  });

  test('البناء يملأ كل الحقول ويقرأ حجم العبوة', () {
    final r = buildCatalogRecord(_draft(), null, 'prod_1.jpg');
    expect(r.key, 't:قوارير رياضية');
    expect(r.defaultPrice, 15);
    expect(r.saleUnit, 'دزينة');
    expect(r.packSize, 12);
    expect(r.category, 'أدوات');
    expect(r.imagePath, 'prod_1.jpg');
    expect(r.note, 'خفيفة');
  });

  test('الدمج يحفظ بيانات الصنف الموجود الأخرى', () {
    final old = CatalogItemRecord(
      key: 't:قوارير رياضية',
      name: 'قوارير رياضية',
      code: 'A1',
      minStock: 5,
      leadDays: 3,
      lastCost: 9,
      note: 'ملاحظة قديمة',
      imagePath: 'old.jpg',
    );
    final r = buildCatalogRecord(_draft(), old, '');
    expect(r.code, 'A1');
    expect(r.minStock, 5);
    expect(r.leadDays, 3);
    expect(r.lastCost, 9);
    expect(r.note, 'ملاحظة قديمة');
    expect(r.imagePath, 'old.jpg');
    expect(r.defaultPrice, 15);
  });

  test('الحفظ عبر المزوّد يُظهر الصنف في قائمة الأصناف', () async {
    final db = await DbHelper.openForTesting(
      path:
          '${Directory.systemTemp.path}/fatoora_ac_${DateTime.now().microsecondsSinceEpoch}.db',
    );
    DbHelper.setInstanceForTesting(db);
    final inv = InvoicesProvider(db);
    await inv.load();
    expect(
      await inv.saveCatalogItem(buildCatalogRecord(_draft(), null, 'p.jpg')),
      isTrue,
    );
    final found = inv.catalogRecords.where((c) => c.key == 't:قوارير رياضية');
    expect(found.length, 1);
    expect(found.first.imagePath, 'p.jpg');
    // حفظ ثانٍ بالمفتاح نفسه لا يكرر الصنف
    final again = buildCatalogRecord(_draft()..price = 18, found.first, '');
    await inv.saveCatalogItem(again);
    final all = inv.catalogRecords.where((c) => c.key == 't:قوارير رياضية');
    expect(all.length, 1);
    expect(all.first.defaultPrice, 18);
    expect(all.first.imagePath, 'p.jpg');
  });

  testWidgets('البطاقة الفاتحة ترسم الوصف والوحدة/العبوة (تتغير النتيجة)', (
    t,
  ) async {
    await t.runAsync(() async {
      const store = StoreCardIdentity(name: 'م');
      final prod = ProductCardData(name: 'منتج', price: 5, currency: 'SAR');
      final plain = await ProductCardComposer.compose(
        product: prod,
        store: store,
      );
      final full = await ProductCardComposer.compose(
        product: prod,
        store: store,
        options: const ProductCardOptions(
          tagline: 'وصف المنتج',
          quantity: 'دزينة · 12 حبة',
        ),
      );
      expect(full.bytes.length, isNot(plain.bytes.length));
    });
  });
}
