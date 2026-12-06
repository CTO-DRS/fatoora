/// ذاكرة المساعد الذكي: ما تعلّمه عن المتجر وعن كل منتج، محفوظة محلياً
/// (SharedPreferences) لكل متجر على حدة، بلا ترحيل قاعدة وبلا أسرار.
library;

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// ما يعرفه المساعد عن منتج واحد.
class ProductMemory {
  const ProductMemory({
    required this.name,
    this.category = '',
    this.price,
    this.unit = '',
    this.pack = '',
    this.uses = 1,
  });

  final String name;
  final String category;
  final double? price;
  final String unit;
  final String pack;
  final int uses;

  Map<String, Object?> toJson() => {
    'n': name,
    'c': category,
    'p': price,
    'u': unit,
    'k': pack,
    'x': uses,
  };

  static ProductMemory? fromJson(Object? o) {
    if (o is! Map) return null;
    final n = o['n'];
    if (n is! String || n.trim().isEmpty) return null;
    String s(Object? v) => v is String ? v : '';
    final p = o['p'];
    final x = o['x'];
    return ProductMemory(
      name: n,
      category: s(o['c']),
      price: p is num && p > 0 ? p.toDouble() : null,
      unit: s(o['u']),
      pack: s(o['k']),
      uses: x is int && x > 0 ? x : 1,
    );
  }
}

class AssistantMemory {
  AssistantMemory._();

  static const String _key = 'assistant_memory_v1';

  /// سقف المنتجات المحفوظة لكل متجر.
  static const int maxProducts = 300;

  /// تطبيع الاسم لمفتاح ثابت (حذف التشكيل والمسافات الزائدة وهمزات الألف).
  static String norm(String s) => s
      .replaceAll(RegExp('[\u064B-\u0652\u0640]'), '')
      .replaceAll(RegExp('[أإآ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .toLowerCase();

  static String _storeKey(String storeId) => '${_key}_$storeId';

  static Future<Map<String, ProductMemory>> _read(String storeId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storeKey(storeId));
    final out = <String, ProductMemory>{};
    if (raw == null) return out;
    try {
      final m = jsonDecode(raw);
      if (m is Map) {
        m.forEach((k, v) {
          final p = ProductMemory.fromJson(v);
          if (k is String && p != null) out[k] = p;
        });
      }
    } catch (_) {}
    return out;
  }

  /// ما يعرفه المساعد عن منتج بهذا الاسم (null إن لم يتعلمه من قبل).
  static Future<ProductMemory?> recall(String storeId, String name) async {
    final k = norm(name);
    if (k.isEmpty) return null;
    return (await _read(storeId))[k];
  }

  /// يحفظ ما تعلّمه؛ الحقول الفارغة لا تمحو معلومة قديمة.
  static Future<void> remember(
    String storeId, {
    required String name,
    String category = '',
    double? price,
    String unit = '',
    String pack = '',
  }) async {
    final k = norm(name);
    if (k.isEmpty) return;
    final all = await _read(storeId);
    final old = all[k];
    all[k] = ProductMemory(
      name: name.trim(),
      category: category.isNotEmpty ? category : (old?.category ?? ''),
      price: price ?? old?.price,
      unit: unit.isNotEmpty ? unit : (old?.unit ?? ''),
      pack: pack.isNotEmpty ? pack : (old?.pack ?? ''),
      uses: (old?.uses ?? 0) + 1,
    );
    while (all.length > maxProducts) {
      final least = all.entries.reduce(
        (a, b) => a.value.uses <= b.value.uses ? a : b,
      );
      all.remove(least.key);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _storeKey(storeId),
      jsonEncode(all.map((k, v) => MapEntry(k, v.toJson()))),
    );
  }

  /// أكثر وحدة استخدمها المتجر (للاقتراح الافتراضي).
  static Future<String> commonUnit(String storeId) async {
    final counts = <String, int>{};
    for (final p in (await _read(storeId)).values) {
      if (p.unit.isNotEmpty) counts[p.unit] = (counts[p.unit] ?? 0) + p.uses;
    }
    if (counts.isEmpty) return '';
    return counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
  }

  static Future<int> count(String storeId) async =>
      (await _read(storeId)).length;

  /// مسح ذاكرة المتجر (حق المستخدم).
  static Future<void> clear(String storeId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_storeKey(storeId));
  }
}
