/// نموذج سجل الصنف في كتالوج الأصناف الدائم (نقي دون Flutter).
///
/// الكتالوج يبني نفسه تلقائياً من الأصناف المدخلة في المستندات
/// (المفتاح: الوصف بعد التطبيع أو الكود إن وُجد)، ويحتفظ بسعر
/// افتراضي محدث بآخر سعر استُخدم.
library;

/// سجل صنف واحد في الكتالوج.
class CatalogItemRecord {
  CatalogItemRecord({
    this.id,
    required this.key,
    required this.name,
    this.code = '',
    this.unit = '',
    this.defaultPrice,
    this.note = '',
    this.minStock = 0,
    this.leadDays = 0,
    this.packSize = 0,
    this.lastCost,
    this.avgCost,
    this.barcode = '',
    this.saleUnit = '',
    this.purchaseUnit = '',
    this.wholesalePrice,
    this.dozenPrice,
    this.imagePath = '',
    this.category = '',
    this.modelNumber = '',
    this.createdAtIso,
    this.updatedAtIso,
  });

  /// معرف قاعدة البيانات (null قبل أول حفظ).
  int? id;

  /// المفتاح المطبع (الوصف بعد التطبيع العربي) — فريد في الكتالوج.
  String key;

  /// الاسم المعروض (الوصف الأصلي).
  String name;

  /// كود الصنف الأكثر استخداماً.
  String code;

  /// وحدة القياس (كجم، علبة، قطعة...).
  String unit;

  /// السعر الافتراضي (آخر سعر معروف للصنف).
  double? defaultPrice;

  String note;

  /// حد إعادة الطلب (0 = غير محدد).
  double minStock;

  /// مدة التوريد بالأيام (0 = الافتراضي).
  int leadDays;

  /// عدد الوحدات في العبوة/الكرتونة لتقريب كمية إعادة الطلب (0 = بلا تقريب).
  double packSize;

  /// آخر تكلفة شراء معروفة.
  double? lastCost;

  /// متوسط التكلفة المرجّح بالكميات (يُحدّث من المشتريات — للربحية).
  double? avgCost;

  /// الباركود المرتبط بالصنف (يدعم البحث والربط عند المسح).
  String barcode;

  /// وحدة البيع الافتراضية (مستقلة عن وحدة القياس العامة).
  String saleUnit;

  /// وحدة الشراء الافتراضية.
  String purchaseUnit;

  /// سعر الجملة الافتراضي للعبوة الكبيرة.
  double? wholesalePrice;

  /// سعر الدرزن (12 حبة) — يتيح تسعير المنتج بسعرين: للحبة وللدرزن.
  /// NULL = لا سعر درزن. يُستخدم في عروض الدرزن وحساب الفاتورة التلقائي.
  double? dozenPrice;

  /// مسار صورة المنتج نسبياً لمجلد صور التطبيق (فارغ = بلا صورة).
  /// المسار النسبي يحفظ الصلاحية عند نقل قاعدة البيانات أو استعادتها.
  String imagePath;

  /// تصنيف الصنف (مجوهرات/ملابس/إلكترونيات...) — فارغ = غير مصنّف.
  String category;

  /// رقم الموديل: يجمع عدة أصناف (مثال: ألوان/مقاسات لنفس الموديل) تحت
  /// رقم واحد، يُستخدم لتوقع إعادة الطلب على مستوى الموديل بدل الصنف
  /// المنفرد. فارغ = لا يُجمَّع (يُعامَل كصنف مستقل).
  String modelNumber;

  String? createdAtIso;
  String? updatedAtIso;

  Map<String, Object?> toMap({required String nowIso}) => {
    'key': key,
    'name': name.trim(),
    'code': code,
    'unit': unit,
    'default_price': defaultPrice,
    'note': note,
    'min_stock': minStock,
    'lead_days': leadDays,
    'pack_size': packSize,
    'last_cost': lastCost,
    'avg_cost': avgCost,
    'barcode': barcode,
    'sale_unit': saleUnit,
    'purchase_unit': purchaseUnit,
    'wholesale_price': wholesalePrice,
    'dozen_price': dozenPrice,
    'image_path': imagePath,
    'category': category,
    'model_number': modelNumber,
    'created_at': createdAtIso ?? nowIso,
    'updated_at': nowIso,
  };

  factory CatalogItemRecord.fromMap(Map<String, Object?> map) =>
      CatalogItemRecord(
        id: map['id'] as int?,
        key: '${map['key'] ?? ''}',
        name: '${map['name'] ?? ''}',
        code: '${map['code'] ?? ''}',
        unit: '${map['unit'] ?? ''}',
        defaultPrice: (map['default_price'] as num?)?.toDouble(),
        note: '${map['note'] ?? ''}',
        minStock: (map['min_stock'] as num?)?.toDouble() ?? 0,
        leadDays: (map['lead_days'] as num?)?.toInt() ?? 0,
        packSize: (map['pack_size'] as num?)?.toDouble() ?? 0,
        lastCost: (map['last_cost'] as num?)?.toDouble(),
        avgCost: (map['avg_cost'] as num?)?.toDouble(),
        barcode: '${map['barcode'] ?? ''}',
        saleUnit: '${map['sale_unit'] ?? ''}',
        purchaseUnit: '${map['purchase_unit'] ?? ''}',
        wholesalePrice: (map['wholesale_price'] as num?)?.toDouble(),
        dozenPrice: (map['dozen_price'] as num?)?.toDouble(),
        imagePath: '${map['image_path'] ?? ''}',
        category: '${map['category'] ?? ''}',
        modelNumber: '${map['model_number'] ?? ''}',
        createdAtIso: map['created_at'] as String?,
        updatedAtIso: map['updated_at'] as String?,
      );

  /// إحصاءات البيع المجمّعة من المستندات.
  CatalogSalesStats sales({
    required double quantity,
    required double revenue,
    required int docsCount,
    required String lastSoldIso,
  }) => CatalogSalesStats(
    item: this,
    quantity: quantity,
    revenue: revenue,
    docsCount: docsCount,
    lastSoldIso: lastSoldIso,
  );
}

/// إحصاءات بيع صنف في الكتالوج (نقية قابلة للاختبار).
class CatalogSalesStats {
  const CatalogSalesStats({
    required this.item,
    required this.quantity,
    required this.revenue,
    required this.docsCount,
    required this.lastSoldIso,
  });

  final CatalogItemRecord item;
  final double quantity;
  final double revenue;
  final int docsCount;
  final String lastSoldIso;

  DateTime get lastSold => DateTime.tryParse(lastSoldIso) ?? DateTime(1970);

  /// متوسط السعر الفعلي المباع به.
  double get avgPrice => quantity > 0 ? revenue / quantity : 0;

  /// أيام منذ آخر بيع (تقديري منذ 1970 إن لم يبع).
  int get daysSinceLastSold => DateTime.now().difference(lastSold).inDays;
}
