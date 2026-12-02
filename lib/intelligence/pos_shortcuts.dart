/// اختصارات لوحة المفاتيح للكاشير السريع (البند 14 — تحسينات عالمية).
///
/// يعرّف خريطة الاختصارات المنطقية (Intent-based) للكاشير، مع وصف عربي
/// لكل اختصار يظهر في حوار المساعدة. النمط: نقي بلا Flutter — قابل
/// للاختبار بمعزل عن الواجهة.
///
/// الاختصارات المعتمدة (تحترم RTL: F1-F12 للحركات الكبرى، أحرف للإجراءات):
/// - **F1**: مسح البحث (تركيز حقل البحث وإفراغه).
/// - **F2**: مسح باركود بالكاميرا.
/// - **F3**: إضافة صنف حر (بلا كتالوج).
/// - **F4**: تركيز حقل العميل.
/// - **F9**: دفع نقداً (checkout cash).
/// - **F10**: دفع بالشبكة (checkout card).
/// - **F11**: دفع آجل (checkout credit).
/// - **F12** / **Delete** / **Backspace** (سلة فارغة من البحث): إفراغ السلة.
///
/// القصد (Intent) معرّف كـ enum بسيط بدل `Intent` الخاص بـ Flutter
/// ليكون قابلاً للاختبار النقي دون اعتماد على widgets.
library;

import 'package:flutter/services.dart';

/// قصد اختصار الكاشير.
enum PosShortcutIntent {
  /// F1 — مسح البحث وتركيز الحقل.
  clearSearch,

  /// F2 — مسح باركود بالكاميرا.
  scanBarcode,

  /// F3 — إضافة صنف حر.
  customItem,

  /// F4 — تركيز حقل العميل.
  focusClient,

  /// F9 — دفع نقداً.
  checkoutCash,

  /// F10 — دفع بالشبكة.
  checkoutCard,

  /// F11 — دفع آجل.
  checkoutCredit,

  /// F12 — إفراغ السلة.
  clearCart,
}

/// خريطة الاختصارات المنطقية: LogicalKeyboardKey → Intent.
///
/// تُستهلك من `Shortcuts` widget في الواجهة. مفاتيح الدالة (F1-F12)
/// محترمة عالمياً، لا تتأثر بـ RTL/LTR.
///
/// **ملاحظة**: `LogicalKeyboardKey` يoverride `==`/`hashCode` فلا يمكن
/// استخدامه كمفتاح في خريطة `const` — لذا الخريطة `final` (تبقى غير
/// قابلة للتعديل بعد التهيئة).
final Map<LogicalKeyboardKey, PosShortcutIntent> kPosShortcuts = {
  LogicalKeyboardKey.f1: PosShortcutIntent.clearSearch,
  LogicalKeyboardKey.f2: PosShortcutIntent.scanBarcode,
  LogicalKeyboardKey.f3: PosShortcutIntent.customItem,
  LogicalKeyboardKey.f4: PosShortcutIntent.focusClient,
  LogicalKeyboardKey.f9: PosShortcutIntent.checkoutCash,
  LogicalKeyboardKey.f10: PosShortcutIntent.checkoutCard,
  LogicalKeyboardKey.f11: PosShortcutIntent.checkoutCredit,
  LogicalKeyboardKey.f12: PosShortcutIntent.clearCart,
};

/// صف وصف اختصار للعرض في حوار المساعدة.
class ShortcutDescription {
  const ShortcutDescription({
    required this.intent,
    required this.keyLabel,
    required this.label,
    required this.description,
  });

  /// القصد المرتبط.
  final PosShortcutIntent intent;

  /// تسمية المفتاح للعرض (F1، F2...).
  final String keyLabel;

  /// عنوان عربي قصير.
  final String label;

  /// وصف عربي مفصل.
  final String description;
}

/// قائمة وصف الاختصارات للعرض — مرتبة حسب المفتاح.
final List<ShortcutDescription> kShortcutDescriptions = [
  const ShortcutDescription(
    intent: PosShortcutIntent.clearSearch,
    keyLabel: 'F1',
    label: 'مسح البحث',
    description: 'يفرغ حقل البحث ويعيد التركيز إليه لإدخال صنف جديد بسرعة.',
  ),
  const ShortcutDescription(
    intent: PosShortcutIntent.scanBarcode,
    keyLabel: 'F2',
    label: 'مسح باركود',
    description: 'يفتح الكاميرا لمسح باركود الصنف وإضافته للسلة.',
  ),
  const ShortcutDescription(
    intent: PosShortcutIntent.customItem,
    keyLabel: 'F3',
    label: 'صنف حر',
    description: 'يضيف صنفاً غير موجود في الكتالوج باسم وسعر يدويين.',
  ),
  const ShortcutDescription(
    intent: PosShortcutIntent.focusClient,
    keyLabel: 'F4',
    label: 'اسم العميل',
    description: 'ينقل التركيز لحقل اسم العميل لإدخال أو تعديل الاسم.',
  ),
  const ShortcutDescription(
    intent: PosShortcutIntent.checkoutCash,
    keyLabel: 'F9',
    label: 'دفع نقداً',
    description: 'يحفظ الفاتورة ويسجل دفعة نقدية بكامل المبلغ.',
  ),
  const ShortcutDescription(
    intent: PosShortcutIntent.checkoutCard,
    keyLabel: 'F10',
    label: 'دفع بالشبكة',
    description: 'يحفظ الفاتورة ويسجل دفعة شبكة (مدى/فيزا) بكامل المبلغ.',
  ),
  const ShortcutDescription(
    intent: PosShortcutIntent.checkoutCredit,
    keyLabel: 'F11',
    label: 'دفع آجل',
    description: 'يحفظ الفاتورة كآجل بلا دفعة (يُحصّل لاحقاً).',
  ),
  const ShortcutDescription(
    intent: PosShortcutIntent.clearCart,
    keyLabel: 'F12',
    label: 'إفراغ السلة',
    description: 'يحذف كل أصناف السلة والخصم والكوبون لبدء فاتورة جديدة.',
  ),
];

/// يحول حدث لوحة المفاتيح الخام إلى قصد اختصار، أو null إن لم يطابق.
///
/// نقي قابل للاختبار — يأخذ `LogicalKeyboardKey` ويعيد القصد المناسب
/// أو null. يُستخدم من `KeyboardListener` أو `Shortcuts` في الواجهة.
PosShortcutIntent? resolveShortcut(LogicalKeyboardKey key) {
  return kPosShortcuts[key];
}

/// هل المفتاح المعطى اختصار كاشير معروف؟
bool isShortcutKey(LogicalKeyboardKey key) => kPosShortcuts.containsKey(key);

/// وصف اختصار بمعرّف القصد، أو null إن لم يوجد.
ShortcutDescription? descriptionFor(PosShortcutIntent intent) {
  for (final d in kShortcutDescriptions) {
    if (d.intent == intent) return d;
  }
  return null;
}
