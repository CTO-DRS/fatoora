/// مساعد مطابقة الكتالوج للشاشات (جسر بين المحلل وكتالوج قاعدة البيانات).
library;

import '../models/catalog_item.dart';
import 'ocr_parser.dart';

/// جسر ثابت يغلف CatalogMatcher بواجهة سريعة للشاشات.
class CatalogMatchHelper {
  CatalogMatchHelper._();

  /// مطابقة اسم من OCR/مسح مع كتالوج.
  static List<CatalogMatchResult> match(
    String name, {
    required List<CatalogItemRecord> catalog,
  }) {
    final asMaps = [
      for (final c in catalog)
        <String, Object?>{
          'key': c.key,
          'name': c.name,
          'code': c.code,
          'barcode': c.barcode,
          'default_price': c.defaultPrice,
          'unit': c.unit,
        },
    ];
    return CatalogMatcher.matchAll(name, catalog: asMaps);
  }
}
