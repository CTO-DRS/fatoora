/// نموذج سطر الصنف الواحد داخل الفاتورة أو جدول الجرد.
///
/// الأعمدة: كود الصنف، الرقم المرجعي، النوع/الوصف، العدد، سعر الفردي، ملاحظات.
/// الإجمالي (العدد × سعر الفردي) يُحسب تلقائياً.
///
/// إضافة 2.1 (قاعدة البيانات v8):
/// - وحدة البيع المستقلة عن الكمية.
/// - بيانات الجملة: عدد الجملة، وحدة الجملة، سعر الجملة، عدد القطع في
///   العبوة، سعر التجزئة، وسعر الجملة النهائي المحسوب.
/// - رقم الصفحة المقصوص له السطر في وضع التحكم بالصفحات.
/// - الكمية المحوّلة من عرض سعر (لمنع التحويل المزدوج).
/// - تكلفة الوحدة (للربحية).
class InvoiceItem {
  InvoiceItem({
    required this.id,
    this.code = '',
    this.reference = '',
    this.type = '',
    this.quantity,
    this.unitPrice,
    this.notes = '',
    this.unit = '',
    this.pageNo = 0,
    this.wholesaleQty,
    this.wholesaleUnit = '',
    this.wholesalePrice,
    this.piecesPerPack = 0,
    this.retailPrice,
    this.convertedQty = 0,
    this.cost,
  });

  static int _seq = 0;

  /// معرف فريد يستخدم في الواجهة كمفتاح للعناصر.
  static String newId() =>
      'i${DateTime.now().microsecondsSinceEpoch}_${_seq++}';

  final String id;

  /// كود الصنف.
  String code;

  /// الرقم المرجعي.
  String reference;

  /// النوع / الوصف.
  String type;

  /// العدد (قد يكون عشرياً، ويبقى فارغاً حتى إدخاله).
  double? quantity;

  /// سعر الفردي.
  double? unitPrice;

  /// ملاحظات السطر.
  String notes;

  /// وحدة البيع المكتوبة (حبة، كرتون، باكت، كيلو... أو وحدة مخصصة).
  String unit;

  /// الصفحة المخصصة لهذا السطر في وضع التحكم بالصفحات (0 = تلقائي).
  int pageNo;

  /// عدد الجملة (الكمية بالوحدة الكبيرة: كراتين مثلاً).
  double? wholesaleQty;

  /// وحدة الجملة (كرتون، صندوق، درزن...).
  String wholesaleUnit;

  /// سعر الجملة للوحدة الكبيرة.
  double? wholesalePrice;

  /// عدد القطع في العبوة (لتحويل وحدة الجملة إلى الأساس).
  double piecesPerPack;

  /// سعر التجزئة للقطعة عند البيع بالتفرقة.
  double? retailPrice;

  /// الكمية التي حُوِّلت فعلاً من هذا السطر إلى فاتورة (للعروض).
  double convertedQty;

  /// تكلفة الوحدة المعروفة للسطر (لحساب الربح).
  double? cost;

  /// إجمالي السطر الأساسي = العدد × سعر الفردي.
  double get lineTotal => (quantity ?? 0) * (unitPrice ?? 0);

  /// إجمالي سطر الجملة = عدد الجملة × سعر الجملة (إن مُدخل).
  double get wholesaleTotal => (wholesaleQty ?? 0) * (wholesalePrice ?? 0);

  /// هل يملك السطر بيانات جملة صالحة؟ (يظهر عمود الجملة في PDF عندئذ).
  bool get hasWholesaleData =>
      (wholesaleQty ?? 0) > 0 &&
      (wholesalePrice ?? 0) > 0;

  /// الكمية المتبقية غير المحوّلة من عرض السعر.
  double get remainingToConvert =>
      ((quantity ?? 0) - convertedQty).clamp(0, double.infinity);

  /// الإجمالي الفعلي للسطر: الجملة إن وُجدت وإلا الفردي.
  double get effectiveTotal =>
      hasWholesaleData ? wholesaleTotal : lineTotal;

  /// هل السطر فارغ تماماً (يُحذف تلقائياً عند الحفظ).
  bool get isEmpty =>
      code.trim().isEmpty &&
      reference.trim().isEmpty &&
      type.trim().isEmpty &&
      quantity == null &&
      unitPrice == null &&
      wholesaleQty == null &&
      wholesalePrice == null &&
      notes.trim().isEmpty;

  /// نسخة جديدة من السطر بنفس البيانات (تُستخدم عند تكرار المستند).
  InvoiceItem clone() => InvoiceItem(
    id: newId(),
    code: code,
    reference: reference,
    type: type,
    quantity: quantity,
    unitPrice: unitPrice,
    notes: notes,
    unit: unit,
    pageNo: pageNo,
    wholesaleQty: wholesaleQty,
    wholesaleUnit: wholesaleUnit,
    wholesalePrice: wholesalePrice,
    piecesPerPack: piecesPerPack,
    retailPrice: retailPrice,
    convertedQty: 0, // النسخة الجديدة تبدأ بدون تحويل
    cost: cost,
  );

  /// نسخة جزئية لتحويل عرض السعر إلى فاتورة: كمية محددة فقط.
  InvoiceItem partialClone(double qtyToConvert) {
    final c = clone();
    c.quantity = qtyToConvert;
    c.convertedQty = 0;
    // إعادة ضبط الجملة بنسبة الكمية المحوّلة
    if ((quantity ?? 0) > 0 && hasWholesaleData) {
      final ratio = qtyToConvert / (quantity ?? 1);
      c.wholesaleQty = (wholesaleQty ?? 0) * ratio;
    }
    return c;
  }

  Map<String, Object?> toMap({
    required int invoiceId,
    required int orderIndex,
  }) => {
    'invoice_id': invoiceId,
    'order_index': orderIndex,
    'code': code,
    'reference': reference,
    'type': type,
    'quantity': quantity,
    'unit_price': unitPrice,
    'notes': notes,
    'unit': unit,
    'page_no': pageNo,
    'wholesale_qty': wholesaleQty,
    'wholesale_unit': wholesaleUnit,
    'wholesale_price': wholesalePrice,
    'pieces_per_pack': piecesPerPack,
    'retail_price': retailPrice,
    'converted_qty': convertedQty,
    'cost': cost,
  };

  factory InvoiceItem.fromMap(Map<String, Object?> map) => InvoiceItem(
    id: 'd${map['id']}',
    code: '${map['code'] ?? ''}',
    reference: '${map['reference'] ?? ''}',
    type: '${map['type'] ?? ''}',
    quantity: (map['quantity'] as num?)?.toDouble(),
    unitPrice: (map['unit_price'] as num?)?.toDouble(),
    notes: '${map['notes'] ?? ''}',
    unit: '${map['unit'] ?? ''}',
    pageNo: (map['page_no'] as num?)?.toInt() ?? 0,
    wholesaleQty: (map['wholesale_qty'] as num?)?.toDouble(),
    wholesaleUnit: '${map['wholesale_unit'] ?? ''}',
    wholesalePrice: (map['wholesale_price'] as num?)?.toDouble(),
    piecesPerPack: (map['pieces_per_pack'] as num?)?.toDouble() ?? 0,
    retailPrice: (map['retail_price'] as num?)?.toDouble(),
    convertedQty: (map['converted_qty'] as num?)?.toDouble() ?? 0,
    cost: (map['cost'] as num?)?.toDouble(),
  );
}
