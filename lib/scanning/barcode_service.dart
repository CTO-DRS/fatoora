/// خدمة الباركود: ربط الأكواد بالأصناف واقتراح البيانات (نقي + تكامل).
///
/// المسح نفسه يعتمد mobile_scanner (كاميرا على الجهاز). هذه الوحدة
/// تدير المنطق النقي: البحث عن صنف بكوده، تبنّي أكواد متعددة للصنف
/// الواحد، واقتراح السعر والوحدة.
library;

import '../intelligence/text_utils.dart';
import '../models/catalog_item.dart';

/// نتيجة ربط باركود بصنف.
class BarcodeLookupResult {
  const BarcodeLookupResult({
    required this.found,
    this.item,
    this.suggestedName = '',
    this.suggestedPrice,
    this.suggestedUnit = '',
  });

  final bool found;
  final CatalogItemRecord? item;
  final String suggestedName;
  final double? suggestedPrice;
  final String suggestedUnit;

  /// هل نحتاج إنشاء صنف جديد؟
  bool get needsNewItem => !found;
}

/// المحرك (النقي قابل للاختبار).
class BarcodeService {
  BarcodeService._();

  /// تنظيف باركود مقروء (إزالة مسافات ورموز).
  static String clean(String code) =>
      normalizeDigits(code.trim()).replaceAll(RegExp(r'[^\w]'), '');

  /// بحث باركود في الكتالوج.
  static BarcodeLookupResult lookup(
    String scannedCode,
    List<CatalogItemRecord> catalog,
  ) {
    final code = clean(scannedCode);
    if (code.isEmpty) {
      return const BarcodeLookupResult(found: false);
    }
    for (final item in catalog) {
      // الصنف قد يحمل عدة باركودات مفصولة بفاصلة.
      if (item.barcode.split(',').any((b) => clean(b) == code)) {
        return BarcodeLookupResult(
          found: true,
          item: item,
          suggestedName: item.name,
          suggestedPrice: item.defaultPrice,
          suggestedUnit: item.saleUnit.isEmpty ? item.unit : item.saleUnit,
        );
      }
    }
    // مطابقة كود الصنف كاحتياط.
    for (final item in catalog) {
      if (item.code.trim().isNotEmpty && item.code.trim() == code) {
        return BarcodeLookupResult(
          found: true,
          item: item,
          suggestedName: item.name,
          suggestedPrice: item.defaultPrice,
          suggestedUnit: item.saleUnit.isEmpty ? item.unit : item.saleUnit,
        );
      }
    }
    return BarcodeLookupResult(found: false);
  }

  /// ربط باركود بصنف موجود (أكواد متعددة تُخزن مفصولة بفاصلة).
  static List<String> addBarcode(String existingBarcodes, String newCode) {
    final code = clean(newCode);
    if (code.isEmpty) {
      return existingBarcodes
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
    final list = existingBarcodes
        .split(',')
        .map(clean)
        .where((e) => e.isNotEmpty)
        .toList();
    if (!list.contains(code)) list.add(code);
    return list;
  }

  /// اسم صنف جديد مقترح من باركود غير معروف.
  static String suggestedNameFor(String code) => 'صنف $code';
}
