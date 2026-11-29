import '../intelligence/text_utils.dart';

/// مفتاح الصنف المطبّع (نفس صيغة كتالوج الأصناف: t:الوصف أو c:الكود).
String stockKeyFor({String name = '', String code = ''}) {
  final n = name.trim();
  final c = code.trim();
  if (n.isNotEmpty) return 't:${normalizeArabic(n)}';
  if (c.isNotEmpty) return 'c:${c.toLowerCase()}';
  return '';
}

class SupplierRecord {
  SupplierRecord({
    this.id,
    required this.name,
    this.phone = '',
    this.address = '',
    this.note = '',
  });

  int? id;
  String name;
  String phone;
  String address;
  String note;

  factory SupplierRecord.fromMap(Map<String, Object?> m) => SupplierRecord(
    id: m['id'] as int?,
    name: '${m['name'] ?? ''}',
    phone: '${m['phone'] ?? ''}',
    address: '${m['address'] ?? ''}',
    note: '${m['note'] ?? ''}',
  );
}

class PurchaseLine {
  PurchaseLine({required this.itemName, this.quantity = 0, this.unitCost = 0});

  String itemName;
  double quantity;
  double unitCost;

  String get key => stockKeyFor(name: itemName);
  bool get isEmpty => itemName.trim().isEmpty || quantity <= 0;
  double get total => quantity * unitCost;
}

class PurchaseDoc {
  PurchaseDoc({
    this.id,
    required this.supplierName,
    required this.dateIso,
    this.docNumber = '',
    this.refNumber = '',
    this.currency = '',
    this.vatRate = 0,
    this.paidAmount = 0,
    this.notes = '',
    List<PurchaseLine>? lines,
  }) : lines = lines ?? <PurchaseLine>[];

  int? id;
  String supplierName;
  String dateIso;

  /// رقم مستند المشتريات التسلسلي (PUR-0001) — مستقل عن الرقم المرجعي.
  String docNumber;
  String refNumber;
  String currency;
  double vatRate;
  double paidAmount;
  String notes;
  final List<PurchaseLine> lines;

  List<PurchaseLine> get validLines => lines.where((l) => !l.isEmpty).toList();
  double get subtotal => validLines.fold(0.0, (s, l) => s + l.total);
  double get vatAmount => subtotal * vatRate.clamp(0, 100) / 100.0;
  double get total => subtotal + vatAmount;
  double get remaining => (total - paidAmount) < 0 ? 0 : total - paidAmount;
  DateTime get date => DateTime.tryParse(dateIso) ?? DateTime.now();
}

/// حركة مخزون موقّعة: الموجب إدخال، السالب إخراج.
/// المبيعات لا تُسجَّل هنا؛ تُشتق من الفواتير مباشرة فلا تختل الأرصدة
/// عند تعديل فاتورة أو حذفها.
class StockMovement {
  StockMovement({
    this.id,
    required this.itemKey,
    required this.itemName,
    required this.qty,
    required this.kind, // purchase | adjust | purchase_return
    this.refId,
    required this.dateIso,
    this.note = '',
  });

  int? id;
  String itemKey;
  String itemName;
  double qty;
  String kind;
  int? refId;
  String dateIso;
  String note;

  factory StockMovement.fromMap(Map<String, Object?> m) => StockMovement(
    id: m['id'] as int?,
    itemKey: '${m['item_key'] ?? ''}',
    itemName: '${m['item_name'] ?? ''}',
    qty: (m['qty'] as num?)?.toDouble() ?? 0,
    kind: '${m['kind'] ?? ''}',
    refId: m['ref_id'] as int?,
    dateIso: '${m['date_iso'] ?? ''}',
    note: '${m['note'] ?? ''}',
  );
}
