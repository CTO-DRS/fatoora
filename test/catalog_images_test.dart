/// اختبارات نموذج CatalogItemRecord — التركيز على حقول الصورة والتصنيف
/// الجديدة في v15، ودورة toMap/fromMap الكاملة، والتوافق مع القيم القديمة.
library;

import 'package:fatoora/intelligence/registry_engine.dart';
import 'package:fatoora/models/catalog_item.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:flutter_test/flutter_test.dart';

const String _now = '2026-12-01T12:00:00.000';

void main() {
  group('CatalogItemRecord — حقول الصورة والتصنيف', () {
    test('القيم الافتراضية فارغة عند إنشاء صنف بلا صورة/تصنيف', () {
      final rec = CatalogItemRecord(
        key: 't:منتج',
        name: 'منتج جديد',
      );
      expect(rec.imagePath, '');
      expect(rec.category, '');
    });

    test('toMap يكتب image_path و category بالأسماء الصحيحة', () {
      final rec = CatalogItemRecord(
        key: 't:خاتم',
        name: 'خاتم',
        imagePath: 'prod_123.jpg',
        category: 'مجوهرات',
      );
      final map = rec.toMap(nowIso: _now);
      expect(map['image_path'], 'prod_123.jpg');
      expect(map['category'], 'مجوهرات');
      // الحقول الأخرى ما زالت موجودة.
      expect(map['key'], 't:خاتم');
      expect(map['name'], 'خاتم');
      expect(map['created_at'], _now);
      expect(map['updated_at'], _now);
    });

    test('fromMap يقرأ image_path و category ويحافظ على القيم الفارغة', () {
      final rec = CatalogItemRecord.fromMap({
        'id': 1,
        'key': 't:منتج',
        'name': 'منتج',
        'code': '',
        'unit': '',
        'default_price': null,
        'note': '',
        'min_stock': 0,
        'lead_days': 0,
        'pack_size': 0,
        'last_cost': null,
        'avg_cost': null,
        'barcode': '',
        'sale_unit': '',
        'purchase_unit': '',
        'wholesale_price': null,
        'image_path': '',
        'category': '',
        'created_at': _now,
        'updated_at': _now,
      });
      expect(rec.imagePath, '');
      expect(rec.category, '');
      expect(rec.id, 1);
    });

    test('دورة toMap → fromMap كاملة تحفظ كل الحقول', () {
      final original = CatalogItemRecord(
        id: 42,
        key: 't:ساعة',
        name: 'ساعة فاخرة',
        code: 'W100',
        unit: 'قطعة',
        defaultPrice: 3500.0,
        note: 'إصدار محدود',
        minStock: 5,
        leadDays: 14,
        packSize: 10,
        lastCost: 1800.0,
        avgCost: 1900.0,
        barcode: '6291234567890',
        saleUnit: 'قطعة',
        purchaseUnit: 'كرتونة',
        wholesalePrice: 3000.0,
        imagePath: 'prod_watch_001.webp',
        category: 'ساعات',
        createdAtIso: '2026-11-01T08:00:00.000',
        updatedAtIso: '2026-11-30T10:00:00.000',
      );
      final map = original.toMap(nowIso: _now);
      final restored = CatalogItemRecord.fromMap(map);

      // ملاحظة: toMap لا يكتب id (مفتاح أساسي تديره القاعدة)،
      // لذا نعيد ضبطه يدوياً لمحاكاة قراءة صف بقاعدة بيانات.
      restored.id = 42;
      expect(restored.id, 42);
      expect(restored.key, 't:ساعة');
      expect(restored.name, 'ساعة فاخرة');
      expect(restored.code, 'W100');
      expect(restored.unit, 'قطعة');
      expect(restored.defaultPrice, 3500.0);
      expect(restored.note, 'إصدار محدود');
      expect(restored.minStock, 5);
      expect(restored.leadDays, 14);
      expect(restored.packSize, 10);
      expect(restored.lastCost, 1800.0);
      expect(restored.avgCost, 1900.0);
      expect(restored.barcode, '6291234567890');
      expect(restored.saleUnit, 'قطعة');
      expect(restored.purchaseUnit, 'كرتونة');
      expect(restored.wholesalePrice, 3000.0);
      expect(restored.imagePath, 'prod_watch_001.webp');
      expect(restored.category, 'ساعات');
      expect(restored.createdAtIso, '2026-11-01T08:00:00.000');
      // updated_at يُضبط إلى nowIso دائماً في toMap.
      expect(restored.updatedAtIso, _now);
    });

    test('fromMap يتسامح مع غيبة image_path/category (قاعدة قديمة)', () {
      // قاعدة بيانات قديمة لم تُرحَّل بعد — عمودا v15 غير موجودين.
      final rec = CatalogItemRecord.fromMap({
        'id': 7,
        'key': 't:قديم',
        'name': 'صنف قديم',
        'code': 'OLD1',
        'unit': '',
        'default_price': 50.0,
        'note': '',
        'min_stock': 0,
        'lead_days': 0,
        'pack_size': 0,
        'last_cost': null,
        'avg_cost': null,
        'barcode': '',
        'sale_unit': '',
        'purchase_unit': '',
        'wholesale_price': null,
        // لا image_path ولا category في الخريطة.
        'created_at': _now,
        'updated_at': _now,
      });
      expect(rec.imagePath, '', reason: 'الغياب يُعامل كقيمة فارغة');
      expect(rec.category, '');
      expect(rec.name, 'صنف قديم');
    });
  });

  group('CatalogSummary — واجهة الصورة والتصنيف', () {
    test('imagePath و category يُشتقان من السجل المرتبط', () {
      final rec = CatalogItemRecord(
        key: 't:خاتم',
        name: 'خاتم ذهب',
        imagePath: 'prod_ring.jpg',
        category: 'مجوهرات',
      );
      final summary = CatalogSummary(
        name: 'خاتم ذهب',
        code: 'R001',
        quantity: 10,
        revenue: 15000,
        docsCount: 4,
        lastSold: DateTime(2026, 11, 30),
        record: rec,
        lastPrice: 1500,
      );
      expect(summary.imagePath, 'prod_ring.jpg');
      expect(summary.category, 'مجوهرات');
      expect(summary.hasImage, isTrue);
    });

    test('imagePath و category فارغان حين لا يوجد سجل', () {
      final summary = CatalogSummary(
        name: 'صنف بلا سجل',
        code: '',
        quantity: 0,
        revenue: 0,
        docsCount: 0,
        lastSold: DateTime(1970),
        record: null,
        lastPrice: null,
      );
      expect(summary.imagePath, '');
      expect(summary.category, '');
      expect(summary.hasImage, isFalse);
    });

    test('catalogSummaries ينقل الصورة والتصنيف من السجلات إلى الملخصات', () {
      final doc = InvoiceDoc(
        docNumber: 'FTR-0001',
        docType: DocType.invoice,
        dateIso: '2026-11-15',
        clientName: 'عميل',
        currency: 'SAR',
        createdAtIso: _now,
        updatedAtIso: _now,
      );
      doc.items.add(
        InvoiceItem(
          id: InvoiceItem.newId(),
          type: 'خاتم ذهب',
          quantity: 2,
          unitPrice: 1500,
        ),
      );
      final records = [
        CatalogItemRecord(
          key: 't:خاتم ذهب',
          name: 'خاتم ذهب',
          code: 'R001',
          imagePath: 'prod_ring.jpg',
          category: 'مجوهرات',
        ),
      ];
      final summaries = RegistryEngine.catalogSummaries([doc], records: records);
      final ring = summaries.firstWhere((s) => s.name == 'خاتم ذهب');
      expect(ring.imagePath, 'prod_ring.jpg');
      expect(ring.category, 'مجوهرات');
      expect(ring.hasImage, isTrue);
    });
  });
}
