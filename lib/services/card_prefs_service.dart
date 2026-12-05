/// تفضيلات بطاقة المنتج لكل صنف — القالب المختار وتعديلاته تُحفظ محلياً
/// (SharedPreferences) فتتولد البطاقة بنفس الشكل كل مرة، بلا ترحيل قاعدة.
library;

import 'package:shared_preferences/shared_preferences.dart';

import '../commerce/product_card_templates.dart';

class CardPrefsService {
  CardPrefsService._();

  static const String _prefsKey = 'card_prefs_v1';

  /// سقف السجلات المحفوظة (حماية من النمو بلا حد).
  static const int maxEntries = 500;

  static Future<Map<String, ProductCardOptions>> _read() async {
    final prefs = await SharedPreferences.getInstance();
    return ProductCardOptions.decodeMap(prefs.getString(_prefsKey));
  }

  /// تفضيلات صنف بمفتاحه (record.key)، أو الافتراضية إن لم تُحفظ من قبل.
  static Future<ProductCardOptions> forItem(String itemKey) async {
    final all = await _read();
    return all[itemKey] ?? const ProductCardOptions();
  }

  /// يحفظ تفضيلات صنف. [itemKey] الفارغ لا يُحفظ.
  static Future<void> saveForItem(
    String itemKey,
    ProductCardOptions options,
  ) async {
    if (itemKey.isEmpty) return;
    final all = await _read();
    all[itemKey] = options;
    // عند تجاوز السقف نسقط الأقدم إدراجاً (الخريطة مرتبة بالإدراج).
    while (all.length > maxEntries) {
      all.remove(all.keys.first);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, ProductCardOptions.encodeMap(all));
  }

  /// يزيل تفضيلات صنف (مثلاً عند حذفه).
  static Future<void> removeForItem(String itemKey) async {
    final all = await _read();
    if (!all.containsKey(itemKey)) return;
    all.remove(itemKey);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, ProductCardOptions.encodeMap(all));
  }
}
