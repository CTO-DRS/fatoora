/// محرّك البحث السريع عن الأصناف برقم الصنف (الكود) أو الباركود.
///
/// يطبّق مطابقة متدرجة:
/// 1. تطابق تام للباركود.
/// 2. تطابق تام للكود.
/// 3. بادئة باركود.
/// 4. بادئة كود.
/// 5. بحث عام مرتّب بالصلة (اسم/كود/باركود/تصنيف).
///
/// نقي (بلا Flutter) وقابل للاختبار.
library;

import '../models/catalog_item.dart';

class QuickItemSearch {
  QuickItemSearch._();

  /// يبحث عن أفضل تطابق بالكود أو الباركود. يعود null إن لم يُعثر.
  /// مثالي للمسح الضوئي: إدخال باركود → مطابقة فورية.
  static CatalogItemRecord? findByCodeOrBarcode(
    List<CatalogItemRecord> catalog,
    String query,
  ) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return null;
    // 1. تطابق تام للباركود.
    for (final item in catalog) {
      if (item.barcode.trim().toLowerCase() == q) return item;
    }
    // 2. تطابق تام للكود.
    for (final item in catalog) {
      if (item.code.trim().toLowerCase() == q) return item;
    }
    // 3. بادئة باركود.
    for (final item in catalog) {
      final b = item.barcode.trim().toLowerCase();
      if (b.isNotEmpty && b.startsWith(q)) return item;
    }
    // 4. بادئة كود.
    for (final item in catalog) {
      final c = item.code.trim().toLowerCase();
      if (c.isNotEmpty && c.startsWith(q)) return item;
    }
    return null;
  }

  /// بحث عام مرتّب بالصلة — يطابق الاسم/الكود/الباركود/التصنيف.
  static List<CatalogItemRecord> search(
    List<CatalogItemRecord> catalog,
    String query, {
    int limit = 10,
  }) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final results = <_SearchHit>[];
    for (final item in catalog) {
      final score = _score(item, q);
      if (score > 0) results.add(_SearchHit(item, score));
    }
    results.sort((a, b) => b.score.compareTo(a.score));
    return results.take(limit).map((h) => h.item).toList();
  }

  static int _score(CatalogItemRecord item, String q) {
    var score = 0;
    final code = item.code.trim().toLowerCase();
    final barcode = item.barcode.trim().toLowerCase();
    final name = item.name.trim().toLowerCase();
    final category = item.category.trim().toLowerCase();
    if (barcode == q) {
      score += 100;
    } else if (code == q) {
      score += 90;
    } else if (barcode.isNotEmpty && barcode.startsWith(q)) {
      score += 50;
    } else if (code.isNotEmpty && code.startsWith(q)) {
      score += 40;
    }
    if (name == q) {
      score += 80;
    } else if (name.startsWith(q)) {
      score += 35;
    } else if (name.contains(q)) {
      score += 20;
    }
    if (code.contains(q)) score += 10;
    if (barcode.contains(q)) score += 10;
    if (category.contains(q)) score += 5;
    return score;
  }

  /// هل يبدو النص كباركود (أرقام/أحرف لاتينية فقط، طول ≥ 4)؟
  static bool looksLikeBarcode(String text) {
    final t = text.trim();
    if (t.length < 4) return false;
    return RegExp(r'^[0-9A-Za-z\-]+$').hasMatch(t);
  }
}

class _SearchHit {
  const _SearchHit(this.item, this.score);
  final CatalogItemRecord item;
  final int score;
}
