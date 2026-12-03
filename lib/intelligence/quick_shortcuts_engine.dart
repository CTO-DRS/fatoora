/// محرك اختصارات سريعة قابلة للتخصيص (البند 14 — تحسينات عالمية).
///
/// يسمح للمستخدم بتخصيص شريط اختصارات سريعة في الشاشة الرئيسية — يختار
/// من قائمة اختصارات جاهزة (فاتورة، عرض سعر، كاشير، مسح، تقارير...)،
/// ويُحفظ اختياره بين الجلسات. الاختصارات الظاهرة في الشريط قابلة
/// للإضافة والحذف والترتيب.
///
/// نقي بلا Flutter — قابل للاختبار بمعزل عن الواجهة.
library;

/// معرّف اختصار سريع ثابت.
enum QuickShortcutId {
  /// إنشاء فاتورة جديدة.
  newInvoice,

  /// إنشاء عرض سعر.
  newQuotation,

  /// فتح الكاشير السريع.
  pos,

  /// مسح فاتورة بالكاميرا.
  scanInvoice,

  /// فتح شاشة التقارير.
  reports,

  /// فتح شاشة المصروفات.
  expenses,

  /// فتح مركز الأوامر.
  commandCenter,

  /// فتح شاشة المخزون.
  inventory,

  /// فتح شاشة العملاء.
  customers,

  /// فتح شاشة كشف الذروة.
  salesPeak,
}

extension QuickShortcutIdX on QuickShortcutId {
  /// الاسم العربي للعرض.
  String get label => switch (this) {
    QuickShortcutId.newInvoice => 'فاتورة جديدة',
    QuickShortcutId.newQuotation => 'عرض سعر',
    QuickShortcutId.pos => 'كاشير',
    QuickShortcutId.scanInvoice => 'مسح فاتورة',
    QuickShortcutId.reports => 'التقارير',
    QuickShortcutId.expenses => 'المصروفات',
    QuickShortcutId.commandCenter => 'مركز الأوامر',
    QuickShortcutId.inventory => 'المخزون',
    QuickShortcutId.customers => 'العملاء',
    QuickShortcutId.salesPeak => 'ذروة المبيعات',
  };

  /// وصف مختصر.
  String get description => switch (this) {
    QuickShortcutId.newInvoice => 'إنشاء فاتورة جديدة بسرعة.',
    QuickShortcutId.newQuotation => 'إنشاء عرض سعر للعميل.',
    QuickShortcutId.pos => 'فتح الكاشير السريع للselling.',
    QuickShortcutId.scanInvoice => 'مسح فاتورة ورقية بالكاميرا.',
    QuickShortcutId.reports => 'فتح مركز التقارير المحاسبية.',
    QuickShortcutId.expenses => 'تسجيل ومراجعة المصروفات.',
    QuickShortcutId.commandCenter => 'بحث وأوامر عربية من مكان واحد.',
    QuickShortcutId.inventory => 'مراجعة المخزون وحركاته.',
    QuickShortcutId.customers => 'إدارة العملاء وكشوف حساباتهم.',
    QuickShortcutId.salesPeak => 'تحليل ساعات وأيام الذروة.',
  };
}

/// محرك الاختصارات السريعة (نقي، قابل للاختبار).
class QuickShortcutsEngine {
  QuickShortcutsEngine._();

  /// الاختصارات الافتراضية الظاهرة في الشريط عند أول استخدام.
  static const List<QuickShortcutId> defaultShortcuts = [
    QuickShortcutId.newInvoice,
    QuickShortcutId.pos,
    QuickShortcutId.scanInvoice,
    QuickShortcutId.reports,
  ];

  /// كل الاختصارات المتاحة للاختيار.
  static List<QuickShortcutId> get allAvailable =>
      QuickShortcutId.values.toList();

  /// الحد الأقصى للاختصارات الظاهرة في الشريط.
  static const int maxVisible = 6;

  /// الحد الأدنى للاختصارات الظاهرة.
  static const int minVisible = 0;

  /// هل قائمة الاختصارات صالحة؟ (لا تكرار، ضمن الحدود).
  static bool isValid(List<QuickShortcutId> shortcuts) {
    if (shortcuts.length > maxVisible) return false;
    if (shortcuts.toSet().length != shortcuts.length) return false; // تكرار.
    return true;
  }

  /// إضافة اختصار للقائمة إن لم يكن موجوداً ولم يتجاوز الحد.
  static List<QuickShortcutId> add(
    List<QuickShortcutId> current,
    QuickShortcutId id,
  ) {
    if (current.contains(id)) return List.unmodifiable(current);
    if (current.length >= maxVisible) return List.unmodifiable(current);
    return [...current, id];
  }

  /// حذف اختصار من القائمة.
  static List<QuickShortcutId> remove(
    List<QuickShortcutId> current,
    QuickShortcutId id,
  ) {
    return current.where((s) => s != id).toList();
  }

  /// تحريك اختصار للأعلى (أقرب للبداية).
  static List<QuickShortcutId> moveUp(
    List<QuickShortcutId> current,
    QuickShortcutId id,
  ) {
    final idx = current.indexOf(id);
    if (idx <= 0) return List.unmodifiable(current);
    final list = [...current];
    final tmp = list[idx - 1];
    list[idx - 1] = list[idx];
    list[idx] = tmp;
    return list;
  }

  /// تحريك اختصار للأسفل.
  static List<QuickShortcutId> moveDown(
    List<QuickShortcutId> current,
    QuickShortcutId id,
  ) {
    final idx = current.indexOf(id);
    if (idx < 0 || idx >= current.length - 1) return List.unmodifiable(current);
    final list = [...current];
    final tmp = list[idx + 1];
    list[idx + 1] = list[idx];
    list[idx] = tmp;
    return list;
  }

  /// إعادة التعيين للافتراضي.
  static List<QuickShortcutId> resetToDefault() =>
      List.unmodifiable(defaultShortcuts);

  /// الاختصارات المتاحة للإضافة (ليست في القائمة الحالية).
  static List<QuickShortcutId> availableToAdd(List<QuickShortcutId> current) {
    final set = current.toSet();
    return QuickShortcutId.values.where((s) => !set.contains(s)).toList();
  }

  /// تحويل قائمة المعرّفات لقائمة enum (للقراءة من التفضيلات).
  static List<QuickShortcutId> fromIndices(List<int> indices) {
    final out = <QuickShortcutId>[];
    for (final i in indices) {
      if (i >= 0 && i < QuickShortcutId.values.length) {
        out.add(QuickShortcutId.values[i]);
      }
    }
    return out;
  }

  /// تحويل قائمة enum لقائمة فهارس (للحفظ في التفضيلات).
  static List<int> toIndices(List<QuickShortcutId> shortcuts) {
    return shortcuts.map((s) => s.index).toList();
  }
}
