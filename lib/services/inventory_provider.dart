import 'package:flutter/foundation.dart';

import '../database/db_helper.dart';
import '../inventory/inventory_models.dart';
import '../inventory/stock_engine.dart';
import '../models/catalog_item.dart';
import '../models/invoice.dart';

/// حالة الموردين والمشتريات وحركة المخزون (تعمل محلياً دون إنترنت).
class InventoryProvider extends ChangeNotifier {
  InventoryProvider(this._db);

  final DbHelper _db;

  List<SupplierRecord> _suppliers = [];
  List<PurchaseDoc> _purchases = [];
  List<StockMovement> _movements = [];
  String? _error;
  bool _loaded = false;

  List<SupplierRecord> get suppliers => List.unmodifiable(_suppliers);
  List<PurchaseDoc> get purchases => List.unmodifiable(_purchases);
  List<StockMovement> get movements => List.unmodifiable(_movements);
  String? get error => _error;
  bool get loaded => _loaded;

  Future<void> load() async {
    _loaded = false;
    try {
      _suppliers = await _db.getSuppliers();
      _purchases = await _db.getPurchases();
      _movements = await _db.getStockMovements();
      _error = null;
    } catch (_) {
      _error = 'تعذر تحميل بيانات المخزون والمشتريات.';
    }
    _loaded = true;
    notifyListeners();
  }

  /// أرصدة الأصناف المتتبَّعة (تُحسب من الحركات والفواتير).
  List<StockStatus> statuses(
    List<InvoiceDoc> docs,
    List<CatalogItemRecord> records,
  ) => StockEngine.compute(movements: _movements, docs: docs, records: records);

  /// أكثر المنتجات مبيعاً في آخر 30 يوماً (تُحسب من الفواتير والكتالوج).
  List<BestSeller> bestSellers(
    List<InvoiceDoc> docs,
    List<CatalogItemRecord> records, {
    int limit = 10,
    int windowDays = 30,
  }) => StockEngine.bestSellers(
    docs: docs,
    records: records,
    windowDays: windowDays,
    limit: limit,
  );

  /// تنبيهات النقص: الأصناف المنخفضة أو النافدة أو قليلة التغطية.
  List<StockStatus> lowStockAlerts(
    List<InvoiceDoc> docs,
    List<CatalogItemRecord> records, {
    int windowDays = 30,
  }) => StockEngine.lowStockAlerts(
    movements: _movements,
    docs: docs,
    records: records,
    windowDays: windowDays,
  );

  /// توقع إعادة الطلب على مستوى رقم الموديل (يجمع أصناف الموديل الواحد).
  List<ModelReorderSuggestion> reorderByModel(
    List<InvoiceDoc> docs,
    List<CatalogItemRecord> records, {
    int windowDays = 30,
  }) => StockEngine.reorderByModel(
    movements: _movements,
    docs: docs,
    records: records,
    windowDays: windowDays,
  );

  /// إجمالي المستحق للموردين لكل عملة (الفرق بين الإجمالي والمدفوع).
  Map<String, double> payablesByCurrency() {
    final out = <String, double>{};
    for (final p in _purchases) {
      final r = p.remaining;
      if (r <= 0) continue;
      final c = p.currency.trim();
      out[c] = (out[c] ?? 0) + r;
    }
    return out;
  }

  Future<bool> savePurchase(PurchaseDoc p) async {
    try {
      await _db.guardWrite(() => _db.savePurchase(p));
      await load();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> deletePurchase(int id) async {
    try {
      await _db.guardWrite(() => _db.deletePurchase(id));
      await load();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// حفظ سجل مورد (إضافة أو تعديل) داخل guardWrite.
  Future<bool> saveSupplier(SupplierRecord s) async {
    try {
      await _db.guardWrite(() => _db.saveSupplier(s));
      await load();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// حذف سجل مورد داخل guardWrite. يعيد false إن كان مستخدماً في مشتريات.
  Future<bool> deleteSupplier(int id) async {
    try {
      final ok = await _db.guardWrite(() => _db.deleteSupplier(id));
      if (!ok) return false;
      await load();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> adjustTo({
    required StockStatus item,
    required double actualCount,
    String note = 'تسوية جرد',
  }) async {
    try {
      await _db.guardWrite(
        () => _db.addStockAdjustment(
          itemKey: item.key,
          itemName: item.name,
          delta: actualCount - item.onHand,
          note: note,
        ),
      );
      await load();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// إدخال رصيد افتتاحي لصنف لم يُتتبَّع بعد (حركة تسوية بالكمية).
  Future<bool> addOpeningStock(String name, double qty) async {
    final key = stockKeyFor(name: name);
    if (key.isEmpty || qty <= 0) return false;
    try {
      await _db.guardWrite(
        () => _db.addStockAdjustment(
          itemKey: key,
          itemName: name.trim(),
          delta: qty,
          note: 'رصيد افتتاحي',
        ),
      );
      await load();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> saveStockSettings(
    String key, {
    required double minStock,
    required int leadDays,
    required double packSize,
  }) async {
    try {
      await _db.guardWrite(
        () => _db.updateStockSettings(
          key,
          minStock: minStock,
          leadDays: leadDays,
          packSize: packSize,
        ),
      );
      return true;
    } catch (_) {
      return false;
    }
  }
}
