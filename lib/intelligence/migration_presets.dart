/// قوالب الترحيل من الأنظمة المحاسبية الشهيرة (البند 13 — إضافات).
///
/// يوفّر تعيينات أعمدة صريحة لملفات التصدير من تطبيقات محاسبية
/// شهيرة في السوق السعودي، ليستخدمها مركز الاستيراد كخطوة أولى قبل
/// المطابقة العامة بالكلمات المفتاحية. هذا يرفع ثقة التعيين ويختصر
/// على المستخدم تعديل الأعمدة يدوياً عند الترحيل من نظام معروف.
///
/// القوالب المضمنة مستندة إلى وثائق الاستيراد الرسمية المنشورة:
/// - **دفترة (Daftra)**: أعمدة المنتجات والعملاء كما في docs.daftra.com
///   (Business Name, Retail Price, Buy Price, Product Code, VAT Number...).
///
/// النظام قابل للتوسعة: إضافة قالب جديد = إضافة عنصر إلى
/// [kMigrationPresets] بلا مساس ببقية الكود. القوالب اختيارية —
/// المستخدم يبقى حراً في التعديل اليدوي بعد التحليل.
library;

import 'import_engine.dart' show ImportField, ImportTarget;

/// قالب ترحيل من نظام محاسبي معروف.
class MigrationPreset {
  const MigrationPreset({
    required this.id,
    required this.name,
    required this.description,
    required this.supportedTargets,
    required this.columnMappings,
    required this.sampleColumns,
  });

  /// معرّف ثابت للقالب (يُخزَّن في التفضيلات لو أردنا تذكره).
  final String id;

  /// الاسم العربي للعرض.
  final String name;

  /// وصف مختصر يوضح المصدر والصيغة.
  final String description;

  /// أنواع الاستيراد المدعومة (أصناف/عملاء).
  final Set<ImportTarget> supportedTargets;

  /// تعيين اسم العمود (كما في ملف المصدر) → حقل fatoora.
  /// المطابقة حساسة للحالة بعد تطبيع المسافات (لا لحالة الأحرف).
  final Map<String, ImportField> columnMappings;

  /// عينة من أسماء الأعمدة المتوقعة — للعرض في الواجهة فقط.
  final List<String> sampleColumns;

  /// هل القالب يدعم نوع استيراد معين؟
  bool supports(ImportTarget target) => supportedTargets.contains(target);

  /// تعيين عمود واحد عبر القالب. يعود [ImportField.none] إن لم يطابق.
  ///
  /// تطبيع: إزالة المسافات الطرفية وتوحيد الكسور المتعددة، ومقارنة
  /// غير حساسة لحالة الأحرف الإنجليزية. هذا يكفي لأن أسماء أعمدة
  /// دفترة ثابتة في القوالب الرسمية.
  ImportField mapColumn(String header) {
    final normalized = _normalize(header);
    if (normalized.isEmpty) return ImportField.none;
    for (final entry in columnMappings.entries) {
      if (_normalize(entry.key) == normalized) {
        return entry.value;
      }
    }
    return ImportField.none;
  }

  /// تطبيع اسم العمود: تقليم المسافات، توحيد الكسور المتعددة، lowercase.
  static String _normalize(String s) {
    return s.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
  }

  @override
  String toString() => 'MigrationPreset($id: $name)';
}

/// الأهداف المدعوبة للاستيراد معرّفة في `import_engine.dart` وتُستورد
/// عبر `import 'import_engine.dart' show ImportField, ImportTarget;`.

/// القوالب المضمنة الجاهزة.
///
/// الترتيب يهم للعرض: الأكثر شيوعاً أولاً.
final List<MigrationPreset> kMigrationPresets = [
  MigrationPreset(
    id: 'daftra_products',
    name: 'دفترة — المنتجات',
    description:
        'قالب تصدير المنتجات من نظام دفترة (Daftra) — '
        '16 عموداً يشمل الاسم والكود والباركود والسعر والتكلفة والتصنيف. '
        'المصدر: وثائق الاستيراد الرسمية docs.daftra.com.',
    supportedTargets: const {ImportTarget.auto, ImportTarget.items},
    sampleColumns: const [
      'Name',
      'Product Code',
      'Barcode',
      'Retail Price',
      'Buy Price',
      'Category',
      'Stock Level',
    ],
    columnMappings: const {
      // الأعمدة الرسمية من قالب دفترة للمنتجات.
      'Name': ImportField.name,
      'Description': ImportField.note,
      'Product Code': ImportField.code,
      'Barcode': ImportField.code,
      'Type': ImportField.none,
      'Retail Price': ImportField.price,
      'Buy Price': ImportField.cost,
      'Minimum Price': ImportField.price,
      'Tax1': ImportField.none,
      'Tax2': ImportField.none,
      'Category': ImportField.none, // التصنيف يُحفظ في حقل خاص
      'Brand': ImportField.none,
      'Warehouse': ImportField.none,
      'Supplier': ImportField.none,
      'Stock Level': ImportField.qty,
      'Track Stock': ImportField.none,
    },
  ),
  MigrationPreset(
    id: 'daftra_customers',
    name: 'دفترة — العملاء',
    description:
        'قالب تصدير العملاء من نظام دفترة (Daftra) — '
        'يشمل اسم النشاط والهاتف والبريد والعنوان والرقم الضريبي '
        'ورصيد الافتتاح. المصدر: docs.daftra.com.',
    supportedTargets: const {ImportTarget.auto, ImportTarget.customers},
    sampleColumns: const [
      'Business Name',
      'Telephone',
      'Mobile',
      'Email',
      'VAT Number',
      'Address',
      'City',
      'Client Number',
    ],
    columnMappings: const {
      // الأعمدة الرسمية من قالب دفترة للعملاء.
      'Business Name': ImportField.name,
      'First Name': ImportField.none,
      'Last Name': ImportField.none,
      'Email': ImportField.email,
      'Client Number': ImportField.code,
      'Telephone': ImportField.phone,
      'Mobile': ImportField.phone,
      'Address': ImportField.address,
      'City': ImportField.address,
      'District': ImportField.address,
      'Postal Code': ImportField.none,
      'Country': ImportField.none,
      'Opening Balance': ImportField.none,
      'Opening Balance Date': ImportField.none,
      'Type': ImportField.none,
      'Client Gender': ImportField.none,
      'Price Group': ImportField.none,
      'VAT Number': ImportField.taxNumber,
      'C.R': ImportField.taxNumber,
      'Unified Number': ImportField.taxNumber,
      'Government Entity': ImportField.none,
      'Identifier Type': ImportField.none,
    },
  ),
  MigrationPreset(
    id: 'generic_arabic',
    name: 'قالب عربي عام',
    description:
        'تعيينات شائعة لأسماء الأعمدة العربية المستخدمة في '
        'أنظمة محاسبية متعددة (اسم الصنف، السعر، الكمية، الهاتف...). '
        'يكمّل المطابقة العامة بالكلمات المفتاحية.',
    supportedTargets: const {
      ImportTarget.auto,
      ImportTarget.items,
      ImportTarget.customers,
    },
    sampleColumns: const [
      'اسم الصنف',
      'السعر',
      'الكمية',
      'اسم العميل',
      'رقم الهاتف',
    ],
    columnMappings: const {
      // أصناف.
      'اسم الصنف': ImportField.name,
      'اسم المنتج': ImportField.name,
      'وصف الصنف': ImportField.name,
      'الكود': ImportField.code,
      'كود الصنف': ImportField.code,
      'رقم الصنف': ImportField.code,
      'الباركود': ImportField.code,
      'السعر': ImportField.price,
      'سعر البيع': ImportField.price,
      'سعر الوحدة': ImportField.price,
      'التكلفة': ImportField.cost,
      'سعر الشراء': ImportField.cost,
      'الكمية': ImportField.qty,
      'العدد': ImportField.qty,
      'الحد الأدنى': ImportField.minStock,
      'الوحدة': ImportField.unit,
      'الملاحظة': ImportField.note,
      // عملاء.
      'اسم العميل': ImportField.name,
      'اسم الشركة': ImportField.name,
      'اسم النشاط': ImportField.name,
      'رقم العميل': ImportField.code,
      'رقم الهاتف': ImportField.phone,
      'رقم الجوال': ImportField.phone,
      'العنوان': ImportField.address,
      'الرقم الضريبي': ImportField.taxNumber,
      'السجل التجاري': ImportField.taxNumber,
      'البريد الإلكتروني': ImportField.email,
    },
  ),
];

/// يبحث عن قالب بمعرّفه. يعود null إن لم يوجد.
MigrationPreset? findPresetById(String id) {
  for (final p in kMigrationPresets) {
    if (p.id == id) return p;
  }
  return null;
}

/// القوالب المدعومة لنوع استيراد معين (للعرض في الواجهة).
List<MigrationPreset> presetsForTarget(ImportTarget target) {
  return kMigrationPresets
      .where((p) => p.supports(target))
      .toList(growable: false);
}

/// تطبيق قالب على تعيين أعمدة موجود.
///
/// لكل عمود في [tableHeaders]:
/// 1. إن كان القالب [preset] يحدد حقلاً صريحاً لاسم العمود، يُستخدم.
/// 2. وإلا، يُترك التعيين الحالي [existing] كما هو (من المطابقة العامة).
///
/// يعاد تعيين أعمدة جديد مع نفس الطول والترتيب. هذا يضمن أن القالب
/// يضيف دقة دون كسر ما عملته المطابقة العامة.
List<ImportField> applyPresetToFields({
  required List<String> tableHeaders,
  required List<ImportField> existing,
  MigrationPreset? preset,
}) {
  if (preset == null) return existing;
  if (tableHeaders.length != existing.length) return existing;
  final result = List<ImportField>.from(existing);
  for (var i = 0; i < tableHeaders.length; i++) {
    final mapped = preset.mapColumn(tableHeaders[i]);
    if (mapped != ImportField.none) {
      result[i] = mapped;
    }
  }
  return result;
}
