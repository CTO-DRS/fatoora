/// محرك الاقتراحات الذكية: يبني قاعدة معرفة من تاريخ المستندات
/// (أصناف بأسعارها الأخيرة وشهرتها، وعملاء بقيمهم وآخر استخدام)
/// ويقدم اقتراحات فورية أثناء الكتابة بالمطابقة الضبابية.
library;

import '../models/invoice.dart';
import 'analytics_engine.dart';
import 'math_utils.dart';
import 'models.dart';
import 'text_utils.dart';

/// سجل صنف مُستخلص من التاريخ.
class ItemKnowledge {
  ItemKnowledge({
    required this.key,
    required this.displayType,
    this.code = '',
    this.reference = '',
  });

  /// المفتاح المطبع للتجميع.
  final String key;
  String displayType;
  String code;
  String reference;
  double? lastPrice;
  double? typicalPrice;
  int usageCount = 0;
  DateTime? lastUsed;

  /// أقل الأسعار تفريقاً: الوسيط أقوى تمثيلاً للسعر المعتاد.
  void addPrice(double? price) {
    if (price == null || price <= 0) return;
    (_prices ??= []).add(price);
    lastPrice = price;
  }

  List<double>? _prices;

  void finalize() {
    final p = _prices;
    if (p != null && p.isNotEmpty) {
      typicalPrice = medianOf(p);
    }
  }
}

/// سجل عميل مُستخلص من التاريخ.
class ClientKnowledge {
  ClientKnowledge({required this.key, required this.display});
  final String key;
  String display;
  int docsCount = 0;
  double total = 0;
  double lastGrandTotal = 0;
  DateTime? lastUsed;
}

/// محرك الاقتراحات (يُبنى مرة من كل المستندات ويُحدَّث عند التغيير).
class SuggestionEngine {
  SuggestionEngine.build(List<InvoiceDoc> docs) {
    // المستندات قد تصل مرتبة من الأحدث؛ نرتبها بتاريخ المستند
    // تصاعدياً حتى يكون "الأخير المسجل" فعلاً هو الأحدث.
    final sorted = List<InvoiceDoc>.of(docs)
      ..sort((a, b) => a.date.compareTo(b.date));
    for (final d in sorted) {
      final when = d.date;
      // الأصناف (فواتير وعروض وجرد: كلها مفيدة لذاكرة الإدخال).
      for (final item in d.items) {
        final key = AnalyticsEngine.itemKey(item);
        if (key.isEmpty) continue;
        final k = _items.putIfAbsent(
          key,
          () => ItemKnowledge(key: key, displayType: key),
        );
        final rawType = item.type.trim();
        if (rawType.isNotEmpty) k.displayType = rawType;
        if (k.code.isEmpty && item.code.trim().isNotEmpty) {
          k.code = item.code.trim();
        }
        if (k.reference.isEmpty && item.reference.trim().isNotEmpty) {
          k.reference = item.reference.trim();
        }
        k.addPrice(item.unitPrice);
        k.usageCount++;
        k.lastUsed = when;
      }
      // العملاء (من كل الأنواع).
      final rawClient = d.clientName.trim();
      if (rawClient.isNotEmpty) {
        final key = normalizeArabic(rawClient);
        final k = _clients.putIfAbsent(
          key,
          () => ClientKnowledge(key: key, display: rawClient),
        );
        k.docsCount++;
        k.total += d.grandTotal;
        k.lastGrandTotal = d.grandTotal;
        k.lastUsed = when;
        if (rawClient.length > k.display.length) k.display = rawClient;
      }
    }
    for (final k in _items.values) {
      k.finalize();
    }
  }

  final Map<String, ItemKnowledge> _items = {};
  final Map<String, ClientKnowledge> _clients = {};

  bool get isEmpty => _items.isEmpty && _clients.isEmpty;
  int get itemsCount => _items.length;

  /// اقتراحات الأصناف أثناء الكتابة. استعلام فارغ يعيد الأكثر استخداماً.
  List<ItemSuggestion> suggestItems(String query, {int limit = 4}) {
    final q = query.trim();
    List<ItemKnowledge> ranked;
    if (q.isEmpty) {
      ranked = _items.values.toList()
        ..sort((a, b) {
          final c = b.usageCount.compareTo(a.usageCount);
          if (c != 0) return c;
          return (b.lastUsed ?? DateTime(0)).compareTo(
            a.lastUsed ?? DateTime(0),
          );
        });
    } else {
      final matches = fuzzyRank<String>(
        q,
        _items.keys,
        (key) => _items[key]!.displayType,
        limit: limit * 2,
        minScore: 0.35,
      );
      // دعم البحث بالكود أيضاً.
      final byCode = fuzzyRank<String>(
        q,
        _items.keys,
        (key) => _items[key]!.code,
        limit: limit,
        minScore: 0.6,
      );
      final scores = <String, double>{};
      for (final m in matches) {
        scores[m.value] = m.score;
      }
      for (final m in byCode) {
        final cur = scores[m.value] ?? 0;
        if (m.score > cur) scores[m.value] = m.score;
      }
      final keys = scores.keys.toList();
      // ترتيب حسب الدرجة ثم عدد الاستخدام.
      keys.sort((a, b) {
        final c = (scores[b] ?? 0).compareTo(scores[a] ?? 0);
        if (c != 0) return c;
        return _items[b]!.usageCount.compareTo(_items[a]!.usageCount);
      });
      ranked = [for (final k in keys) _items[k]!];
    }
    final out = <ItemSuggestion>[];
    for (final k in ranked.take(limit)) {
      final price = k.typicalPrice ?? k.lastPrice;
      final usage = k.usageCount;
      final hint = price != null
          ? 'آخر سعر ${fmtMoneyEngine(k.lastPrice ?? price)} • '
                'استُخدم ${usage > 1 ? '$usage مرات' : 'مرة'}'
          : usage > 1
          ? 'استُخدم $usage مرات سابقاً'
          : 'مستخدم سابقاً';
      out.add(
        ItemSuggestion(
          type: k.displayType,
          code: k.code,
          reference: k.reference,
          price: price,
          usageCount: usage,
          score: 1,
          hint: hint,
        ),
      );
    }
    return out;
  }

  /// اقتراحات العملاء أثناء الكتابة.
  List<ClientSuggestion> suggestClients(String query, {int limit = 4}) {
    final q = query.trim();
    List<ClientKnowledge> ranked;
    if (q.isEmpty) {
      ranked = _clients.values.toList()
        ..sort(
          (a, b) =>
              (b.lastUsed ?? DateTime(0)).compareTo(a.lastUsed ?? DateTime(0)),
        );
    } else {
      final matches = fuzzyRank<String>(
        q,
        _clients.keys,
        (key) => _clients[key]!.display,
        limit: limit,
        minScore: 0.4,
      );
      ranked = [for (final m in matches) _clients[m.value]!];
    }
    final out = <ClientSuggestion>[];
    for (final k in ranked.take(limit)) {
      out.add(
        ClientSuggestion(
          name: k.display,
          docsCount: k.docsCount,
          total: k.total,
          score: 1,
          hint: k.docsCount > 1
              ? '${k.docsCount} مستندات • آخر قيمة ${fmtMoneyEngine(k.lastGrandTotal)}'
              : 'مستند واحد سابق',
        ),
      );
    }
    return out;
  }

  /// تنبيه ذكي عند إدخال سعر منحرف عن سعر الصنف المعتاد.
  /// يعيد null إذا كان السعر طبيعياً أو الصنف غير معروف.
  String? priceHint(String itemType, double enteredPrice) {
    final key = normalizeArabic(itemType);
    final k = _items[key];
    if (k == null) return null;
    final reference = k.typicalPrice ?? k.lastPrice;
    if (reference == null || reference <= 0 || enteredPrice <= 0) {
      return null;
    }
    final deviation = (enteredPrice - reference) / reference;
    if (deviation.abs() >= 0.4) {
      final dir = deviation > 0 ? 'أعلى' : 'أقل';
      return 'تنبيه ذكي: السعر المُدخل $dir بنسبة '
          '${(deviation.abs() * 100).round()}% من السعر المعتاد '
          'لهذا الصنف (${fmtMoneyEngine(reference)})';
    }
    return null;
  }
}
