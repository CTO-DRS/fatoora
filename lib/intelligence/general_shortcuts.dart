/// اختصارات لوحة المفاتيح لشاشات إضافية (البند 14 — تحسينات عالمية).
///
/// يكمّل [PosShortcuts] (الكاشير) باختصارات لشاشات أخرى:
/// - **المحرر** (EditorScreen): حفظ، طباعة، إضافة صنف، حذف صنف.
/// - **التقارير** (ReportsScreen): تصدير PDF، تبديل الفترة.
/// - **الإعدادات** (SettingsScreen): بحث، تبديل القسم.
/// - **عامة**: بحث شامل، رجوع، قائمة.
///
/// نقي بلا Flutter للعرض — قابل للاختبار بمعزل عن الواجهة.
library;

import 'package:flutter/services.dart';

/// قصد اختصار لشاشة عامة.
enum GeneralShortcutIntent {
  /// Ctrl+S — حفظ.
  save,

  /// Ctrl+P — طباعة/معاينة PDF.
  print,

  /// Ctrl+N — جديد (فاتورة/صنف).
  newDoc,

  /// Ctrl+F — بحث.
  search,

  /// Ctrl+B — تبديل القسم (الإعدادات).
  toggleSection,

  /// Ctrl+E — تصدير.
  export,

  /// Escape — رجوع/إغلاق.
  back,

  /// Ctrl+, — فتح الإعدادات.
  openSettings,

  /// Ctrl+D — حذف العنصر الحالي.
  delete,

  /// Ctrl+Shift+A — إضافة صنف.
  addItem,

  /// Ctrl+Shift+C — إضافة عميل.
  addCustomer,

  /// Ctrl+1..5 — تبديل التبويب الرئيسي.
  tab1,
  tab2,
  tab3,
  tab4,
  tab5,
}

extension GeneralShortcutIntentX on GeneralShortcutIntent {
  /// الاسم العربي للعرض.
  String get label => switch (this) {
    GeneralShortcutIntent.save => 'حفظ',
    GeneralShortcutIntent.print => 'طباعة',
    GeneralShortcutIntent.newDoc => 'جديد',
    GeneralShortcutIntent.search => 'بحث',
    GeneralShortcutIntent.toggleSection => 'تبديل القسم',
    GeneralShortcutIntent.export => 'تصدير',
    GeneralShortcutIntent.back => 'رجوع',
    GeneralShortcutIntent.openSettings => 'الإعدادات',
    GeneralShortcutIntent.delete => 'حذف',
    GeneralShortcutIntent.addItem => 'إضافة صنف',
    GeneralShortcutIntent.addCustomer => 'إضافة عميل',
    GeneralShortcutIntent.tab1 => 'التبويب 1',
    GeneralShortcutIntent.tab2 => 'التبويب 2',
    GeneralShortcutIntent.tab3 => 'التبويب 3',
    GeneralShortcutIntent.tab4 => 'التبويب 4',
    GeneralShortcutIntent.tab5 => 'التبويب 5',
  };

  /// وصف عربي مختصر.
  String get description => switch (this) {
    GeneralShortcutIntent.save => 'يحفظ المستند الحالي.',
    GeneralShortcutIntent.print => 'يفتح معاينة PDF للطباعة.',
    GeneralShortcutIntent.newDoc => 'ينشئ مستنداً جديداً.',
    GeneralShortcutIntent.search => 'يفتح البحث الشامل.',
    GeneralShortcutIntent.toggleSection => 'ينقل بين أقسام الإعدادات.',
    GeneralShortcutIntent.export => 'يصدّر البيانات.',
    GeneralShortcutIntent.back => 'يرجع أو يغلق الحوار.',
    GeneralShortcutIntent.openSettings => 'يفتح شاشة الإعدادات.',
    GeneralShortcutIntent.delete => 'يحذف العنصر الحالي.',
    GeneralShortcutIntent.addItem => 'يضيف صنفاً جديداً.',
    GeneralShortcutIntent.addCustomer => 'يضيف عميلاً جديداً.',
    GeneralShortcutIntent.tab1 => 'ينقل للتبويب الأول.',
    GeneralShortcutIntent.tab2 => 'ينقل للتبويب الثاني.',
    GeneralShortcutIntent.tab3 => 'ينقل للتبويب الثالث.',
    GeneralShortcutIntent.tab4 => 'ينقل للتبويب الرابع.',
    GeneralShortcutIntent.tab5 => 'ينقل للتبويب الخامس.',
  };
}

/// نوع الشاشة للاختصارات.
enum ShortcutScreen {
  /// شاشة المحرر (فاتورة/عرض سعر).
  editor,

  /// شاشة التقارير.
  reports,

  /// شاشة الإعدادات.
  settings,

  /// أي شاشة (اختصارات عامة).
  general,
}

extension ShortcutScreenX on ShortcutScreen {
  String get label => switch (this) {
    ShortcutScreen.editor => 'المحرر',
    ShortcutScreen.reports => 'التقارير',
    ShortcutScreen.settings => 'الإعدادات',
    ShortcutScreen.general => 'عامة',
  };
}

/// خريطة اختصارات عامة: تركيبة المفاتيح → قصد.
///
/// التركيبات تستخدم Ctrl على المكتبية (Windows/Linux) وCmd على macOS.
/// هنا نتعامل مع LogicalKeyboardKey فقط — تطبيع Ctrl/Cmd يحدث في الواجهة.
class GeneralShortcutBinding {
  const GeneralShortcutBinding({
    required this.key,
    required this.control,
    required this.shift,
    required this.intent,
  });

  final LogicalKeyboardKey key;
  final bool control; // Ctrl أو Cmd.
  final bool shift;
  final GeneralShortcutIntent intent;

  /// هل التركيبة تطابق حدثاً؟
  bool matches(LogicalKeyboardKey k, bool ctrl, bool shft) {
    return key == k && control == ctrl && shift == shft;
  }

  /// تسمية العرض (مثل «Ctrl+S»).
  String get label {
    final parts = <String>[];
    if (control) parts.add('Ctrl');
    if (shift) parts.add('Shift');
    parts.add(key.keyLabel.isNotEmpty ? key.keyLabel : '?');
    return parts.join('+');
  }
}

/// محرك الاختصارات العامة (نقي، قابل للاختبار).
class GeneralShortcutsEngine {
  GeneralShortcutsEngine._();

  /// كل الروابط الافتراضية.
  static final List<GeneralShortcutBinding> bindings = [
    // Ctrl+S — حفظ.
    GeneralShortcutBinding(
      key: LogicalKeyboardKey.keyS,
      control: true,
      shift: false,
      intent: GeneralShortcutIntent.save,
    ),
    // Ctrl+P — طباعة.
    GeneralShortcutBinding(
      key: LogicalKeyboardKey.keyP,
      control: true,
      shift: false,
      intent: GeneralShortcutIntent.print,
    ),
    // Ctrl+N — جديد.
    GeneralShortcutBinding(
      key: LogicalKeyboardKey.keyN,
      control: true,
      shift: false,
      intent: GeneralShortcutIntent.newDoc,
    ),
    // Ctrl+F — بحث.
    GeneralShortcutBinding(
      key: LogicalKeyboardKey.keyF,
      control: true,
      shift: false,
      intent: GeneralShortcutIntent.search,
    ),
    // Ctrl+E — تصدير.
    GeneralShortcutBinding(
      key: LogicalKeyboardKey.keyE,
      control: true,
      shift: false,
      intent: GeneralShortcutIntent.export,
    ),
    // Ctrl+B — تبديل القسم.
    GeneralShortcutBinding(
      key: LogicalKeyboardKey.keyB,
      control: true,
      shift: false,
      intent: GeneralShortcutIntent.toggleSection,
    ),
    // Ctrl+, — الإعدادات.
    GeneralShortcutBinding(
      key: LogicalKeyboardKey.comma,
      control: true,
      shift: false,
      intent: GeneralShortcutIntent.openSettings,
    ),
    // Ctrl+D — حذف.
    GeneralShortcutBinding(
      key: LogicalKeyboardKey.keyD,
      control: true,
      shift: false,
      intent: GeneralShortcutIntent.delete,
    ),
    // Ctrl+Shift+A — إضافة صنف.
    GeneralShortcutBinding(
      key: LogicalKeyboardKey.keyA,
      control: true,
      shift: true,
      intent: GeneralShortcutIntent.addItem,
    ),
    // Ctrl+Shift+C — إضافة عميل.
    GeneralShortcutBinding(
      key: LogicalKeyboardKey.keyC,
      control: true,
      shift: true,
      intent: GeneralShortcutIntent.addCustomer,
    ),
    // Ctrl+1..5 — تبويبات.
    GeneralShortcutBinding(
      key: LogicalKeyboardKey.digit1,
      control: true,
      shift: false,
      intent: GeneralShortcutIntent.tab1,
    ),
    GeneralShortcutBinding(
      key: LogicalKeyboardKey.digit2,
      control: true,
      shift: false,
      intent: GeneralShortcutIntent.tab2,
    ),
    GeneralShortcutBinding(
      key: LogicalKeyboardKey.digit3,
      control: true,
      shift: false,
      intent: GeneralShortcutIntent.tab3,
    ),
    GeneralShortcutBinding(
      key: LogicalKeyboardKey.digit4,
      control: true,
      shift: false,
      intent: GeneralShortcutIntent.tab4,
    ),
    GeneralShortcutBinding(
      key: LogicalKeyboardKey.digit5,
      control: true,
      shift: false,
      intent: GeneralShortcutIntent.tab5,
    ),
  ];

  /// يحل تركيبة المفاتيح لقصد. يعود null إن لا تطابق.
  static GeneralShortcutIntent? resolve(
    LogicalKeyboardKey key,
    bool control,
    bool shift,
  ) {
    for (final b in bindings) {
      if (b.matches(key, control, shift)) {
        return b.intent;
      }
    }
    // Escape — رجوع (بدون modifiers).
    if (!control && !shift && key == LogicalKeyboardKey.escape) {
      return GeneralShortcutIntent.back;
    }
    return null;
  }

  /// هل تركيبة معروفة؟
  static bool isShortcut(LogicalKeyboardKey key, bool control, bool shift) {
    return resolve(key, control, shift) != null;
  }

  /// الروابط المتاحة لشاشة معينة.
  static List<GeneralShortcutBinding> bindingsFor(ShortcutScreen screen) {
    switch (screen) {
      case ShortcutScreen.editor:
        return bindings
            .where(
              (b) =>
                  b.intent == GeneralShortcutIntent.save ||
                  b.intent == GeneralShortcutIntent.print ||
                  b.intent == GeneralShortcutIntent.newDoc ||
                  b.intent == GeneralShortcutIntent.delete ||
                  b.intent == GeneralShortcutIntent.addItem ||
                  b.intent == GeneralShortcutIntent.addCustomer ||
                  b.intent == GeneralShortcutIntent.back,
            )
            .toList();
      case ShortcutScreen.reports:
        return bindings
            .where(
              (b) =>
                  b.intent == GeneralShortcutIntent.export ||
                  b.intent == GeneralShortcutIntent.search ||
                  b.intent == GeneralShortcutIntent.print ||
                  b.intent == GeneralShortcutIntent.back,
            )
            .toList();
      case ShortcutScreen.settings:
        return bindings
            .where(
              (b) =>
                  b.intent == GeneralShortcutIntent.search ||
                  b.intent == GeneralShortcutIntent.toggleSection ||
                  b.intent == GeneralShortcutIntent.back,
            )
            .toList();
      case ShortcutScreen.general:
        return bindings
            .where(
              (b) =>
                  b.intent == GeneralShortcutIntent.search ||
                  b.intent == GeneralShortcutIntent.openSettings ||
                  b.intent == GeneralShortcutIntent.back ||
                  b.intent == GeneralShortcutIntent.tab1 ||
                  b.intent == GeneralShortcutIntent.tab2 ||
                  b.intent == GeneralShortcutIntent.tab3 ||
                  b.intent == GeneralShortcutIntent.tab4 ||
                  b.intent == GeneralShortcutIntent.tab5,
            )
            .toList();
    }
  }

  /// يبني تسمية العرض لقصد (مثل «Ctrl+S — حفظ»).
  static String labelForIntent(GeneralShortcutIntent intent) {
    for (final b in bindings) {
      if (b.intent == intent) {
        return '${b.label} — ${intent.label}';
      }
    }
    if (intent == GeneralShortcutIntent.back) {
      return 'Esc — ${intent.label}';
    }
    return intent.label;
  }
}
