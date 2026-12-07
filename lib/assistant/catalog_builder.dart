/// يبني سجل الكتالوج من مسودة المساعد، ويدمج مع الصنف الموجود دون أن يمحو
/// حقوله الأخرى (حد الطلب، التكلفة، الكود...).
library;

import '../models/catalog_item.dart';
import 'assistant_engine.dart';

String assistantCatalogKey(String name) => 't:${name.trim().toLowerCase()}';

/// أول رقم في نص العبوة («12 حبة» → 12)، أو 0.
double parsePackSize(String pack) {
  final m = RegExp(
    r'\d+(?:\.\d+)?',
  ).firstMatch(AssistantEngine.normDigits(pack));
  return m == null ? 0 : (double.tryParse(m.group(0)!) ?? 0);
}

CatalogItemRecord buildCatalogRecord(
  AssistantDraft d,
  CatalogItemRecord? existing,
  String imagePath,
) {
  final r =
      existing ??
      CatalogItemRecord(key: assistantCatalogKey(d.name), name: d.name.trim());
  r.name = d.name.trim();
  if (d.price != null) r.defaultPrice = d.price;
  if (d.unit.isNotEmpty) {
    r.saleUnit = d.unit;
    if (r.unit.isEmpty) r.unit = d.unit;
  }
  final pack = parsePackSize(d.pack);
  if (pack > 0) r.packSize = pack;
  if (d.category.isNotEmpty) r.category = d.category;
  if (imagePath.isNotEmpty) r.imagePath = imagePath;
  if (d.description.isNotEmpty && r.note.isEmpty) r.note = d.description;
  return r;
}
