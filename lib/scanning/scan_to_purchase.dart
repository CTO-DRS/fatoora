/// يحوّل حقول فاتورة ممسوحة (مورد/تاريخ/رقم/إجمالي/ضريبة) إلى مسودة مشتريات
/// تُفتح في شاشة المشتريات للمراجعة. لا تُحفظ تلقائياً.
library;

import '../inventory/inventory_models.dart';

class ScanToPurchase {
  ScanToPurchase._();

  /// اسم السطر العام حين لا تتوفر أصناف مقروءة؛ يعدّله المستخدم قبل الحفظ.
  static const String genericLine = 'مشتريات (من فاتورة ممسوحة)';

  /// null إن لم يوجد إجمالي ولا مورد (لا شيء مفيد للتحويل).
  static PurchaseDoc? build({
    required String vendor,
    required String dateIso,
    required String invoiceNumber,
    required double? total,
    required double? vat,
    required String currency,
  }) {
    if ((total == null || total <= 0) && vendor.trim().isEmpty) return null;
    final t = total != null && total > 0 ? total : 0.0;
    final v = (vat != null && vat > 0 && vat < t) ? vat : 0.0;
    final net = t - v;
    var rate = 0.0;
    if (net > 0 && v > 0) {
      rate = double.parse((v / net * 100).toStringAsFixed(2));
      if ((rate - 15).abs() < 0.3) rate = 15; // تقريب فروق التقريب.
      if ((rate - 5).abs() < 0.3) rate = 5;
    }
    final d = DateTime.tryParse(dateIso.trim());
    return PurchaseDoc(
      supplierName: vendor.trim(),
      dateIso: (d ?? DateTime.now()).toIso8601String(),
      refNumber: invoiceNumber.trim(),
      currency: currency,
      vatRate: rate,
      lines: [PurchaseLine(itemName: genericLine, quantity: 1, unitCost: net)],
    );
  }
}
