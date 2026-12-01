/// اختبار: حقل `modelNumber` على `CatalogItemRecord` و`CatalogSummary`
/// (القيمة الافتراضية، دورة toMap/fromMap، التسامح مع غياب العمود).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/registry_engine.dart';
import 'package:fatoora/models/catalog_item.dart';

void main() {
  group('CatalogItemRecord.modelNumber', () {
    test('القيمة الافتراضية فارغة', () {
      final r = CatalogItemRecord(key: 't:صنف', name: 'صنف');
      expect(r.modelNumber, '');
    });

    test('toMap يكتب model_number وfromMap يقرؤه (دورة كاملة)', () {
      final r = CatalogItemRecord(
        key: 't:ساعة',
        name: 'ساعة يد',
        code: 'W001',
        modelNumber: 'SM-2026-1',
      );
      final m = r.toMap(nowIso: '2026-12-02T09:00:00');
      expect(m['model_number'], 'SM-2026-1');

      final loaded = CatalogItemRecord.fromMap({
        'id': 1,
        'key': 't:ساعة',
        'name': 'ساعة يد',
        'code': 'W001',
        'model_number': 'SM-2026-1',
        'created_at': '2026-12-02T09:00:00',
        'updated_at': '2026-12-02T09:00:00',
      });
      expect(loaded.modelNumber, 'SM-2026-1');
    });

    test('fromMap يتسامح مع غياب العمود (قواعد ما قبل v17)', () {
      final loaded = CatalogItemRecord.fromMap({
        'id': 2,
        'key': 't:حذاء',
        'name': 'حذاء',
        'code': 'SHO1',
        // لا model_number في الخريطة (عمود غائب قبل الترحيل).
        'created_at': '2026-12-02T09:00:00',
        'updated_at': '2026-12-02T09:00:00',
      });
      expect(loaded.modelNumber, '', reason: 'الفارغة عند غياب العمود');
    });

    test('toMap يكتب قيمة فارغة كفارغة (لا يكتب null)', () {
      final r = CatalogItemRecord(key: 't:صنف', name: 'صنف', modelNumber: '');
      final m = r.toMap(nowIso: '2026-12-02T09:00:00');
      expect(m['model_number'], '');
    });
  });

  group('CatalogSummary.modelNumber', () {
    test('من سجل له موديل', () {
      final rec = CatalogItemRecord(
        key: 't:قميص',
        name: 'قميص',
        modelNumber: 'SH-A1',
      );
      final s = CatalogSummary(
        name: rec.name,
        code: rec.code,
        quantity: 5,
        revenue: 100,
        docsCount: 2,
        lastSold: DateTime(2026, 12, 1),
        record: rec,
        lastPrice: rec.defaultPrice,
      );
      expect(s.modelNumber, 'SH-A1');
      expect(s.hasModelNumber, isTrue);
    });

    test('سجل بلا موديل → فارغ وhasModelNumber خاطئ', () {
      final rec = CatalogItemRecord(key: 't:صنف', name: 'صنف');
      final s = CatalogSummary(
        name: rec.name,
        code: rec.code,
        quantity: 0,
        revenue: 0,
        docsCount: 0,
        lastSold: DateTime(1970),
        record: rec,
        lastPrice: rec.defaultPrice,
      );
      expect(s.modelNumber, '');
      expect(s.hasModelNumber, isFalse);
    });

    test('بدون سجل → فارغ', () {
      final s = CatalogSummary(
        name: 'صنف من المستندات',
        code: '',
        quantity: 1,
        revenue: 10,
        docsCount: 1,
        lastSold: DateTime(2026, 12, 1),
      );
      expect(s.modelNumber, '');
      expect(s.hasModelNumber, isFalse);
    });
  });
}
