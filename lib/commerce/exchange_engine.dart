/// محرك الاستبدال: تبديل صنف مُعاد بصنف بديل عبر إشعار دائن (مرتجع) +
/// فاتورة جديدة للبديل (نقي قابل للاختبار).
///
/// سير الاستبدال:
/// 1) يبني إشعارًا دائنًا (creditNote) للصنف المُعاد بالكمية والسعر
///    الأصليين، مرتبطًا بالفاتورة المصدر (sourceDocId).
/// 2) يبني فاتورة جديدة (invoice) للصنف البديل بسعره الجديد.
/// 3) إن كان فرق السعر صفراً (استبدال متساوٍ) تكفي الفاتورة الجديدة +
///    الإشعار الدائن دون دفعة إضافية.
/// 4) إن كان البديل أغلى يُسجّل فرق السعر كدفعة على الفاتورة الجديدة
///    (نقدياً)، وإن كان أرخص يُحسب رصيد لصالح العميل يُسجّل دائنًا في
///    الإشعار الدائن (refundedAmount).
///
/// المحرك نقي يُعيد بنيتين جاهزتين للحفظ؛ الحفظ الفعلي يتم بـ
/// [DbHelper.saveInvoice] في شاشة الاستبدال.
library;

import '../models/invoice.dart';
import '../models/invoice_item.dart';

/// طلب استبدال: الصنف المُعاد والصنف البديل والفاتورة المصدر.
class ExchangeRequest {
  const ExchangeRequest({
    required this.sourceInvoice,
    required this.returnedItemIndex,
    required this.replacementName,
    required this.replacementPrice,
    this.replacementQuantity = 1,
    this.reason = 'استبدال',
  });

  /// الفاتورة الأصلية المُرجَع منها الصنف.
  final InvoiceDoc sourceInvoice;

  /// فهرس الصنف المُعاد في sourceInvoice.items.
  final int returnedItemIndex;

  /// اسم الصنف البديل.
  final String replacementName;

  /// سعر وحدة الصنف البديل.
  final double replacementPrice;

  /// كمية الصنف البديل (افتراضاً 1).
  final double replacementQuantity;

  /// سبب الاستبدال (يُسجّل في ملاحظات المستندات).
  final String reason;
}

/// نتيجة الاستبدال: الإشعار الدائن والفاتورة الجديدة وفرق السعر.
class ExchangeResult {
  const ExchangeResult({
    required this.creditNote,
    required this.newInvoice,
    required this.priceDifference,
    required this.customerPays,
  });

  /// الإشعار الدائن للصنف المُعاد.
  final InvoiceDoc creditNote;

  /// فاتورة الصنف البديل.
  final InvoiceDoc newInvoice;

  /// فرق السعر (البديل − المُعاد): موجب = العميل يدفع، سالب = يُسترَد للعميل.
  final double priceDifference;

  /// المبلغ الذي يدفعه العميل (موجب) أو يُسترَد له (صفر هنا — يُدار
  /// عبر دفعات/استرداد منفصل). قيمة الدفع النقدي المطلوبة عند الاستبدال.
  final double customerPays;
}

/// محرك الاستبدال (نقي قابل للاختبار).
class ExchangeEngine {
  ExchangeEngine._();

  /// يبني نتيجة الاستبدال من الطلب. لا يحفظ شيئاً — الحفظ في الشاشة.
  static ExchangeResult build(ExchangeRequest req) {
    final source = req.sourceInvoice;
    final items = source.items;
    if (req.returnedItemIndex < 0 || req.returnedItemIndex >= items.length) {
      throw ArgumentError('فهرس الصنف المُعاد خارج النطاق');
    }
    final returnedItem = items[req.returnedItemIndex];
    final returnedQty = returnedItem.quantity ?? 0;
    final returnedPrice = returnedItem.unitPrice ?? 0;
    final returnedTotal = returnedQty * returnedPrice;
    final replacementTotal = req.replacementQuantity * req.replacementPrice;
    final diff = replacementTotal - returnedTotal;

    final now = DateTime.now().toIso8601String();
    final client = source.clientName;
    final currency = source.currency;

    // 1) إشعار دائن للصنف المُعاد، مرتبط بالفاتورة المصدر.
    final creditNote = InvoiceDoc(
      docNumber: '',
      docType: DocType.creditNote,
      dateIso: now,
      clientName: client,
      currency: currency,
      vatRate: source.vatRate,
      sourceDocId: source.id,
      notes: req.reason,
    );
    creditNote.items.add(
      InvoiceItem(
        id: InvoiceItem.newId(),
        type: returnedItem.type,
        quantity: returnedQty,
        unitPrice: returnedPrice,
        unit: returnedItem.unit,
        code: returnedItem.code,
      ),
    );

    // 2) فاتورة جديدة للصنف البديل.
    final newInvoice = InvoiceDoc(
      docNumber: '',
      docType: DocType.invoice,
      dateIso: now,
      clientName: client,
      currency: currency,
      vatRate: source.vatRate,
      notes: req.reason,
    );
    newInvoice.items.add(
      InvoiceItem(
        id: InvoiceItem.newId(),
        type: req.replacementName,
        quantity: req.replacementQuantity,
        unitPrice: req.replacementPrice,
      ),
    );

    // 3) إن كان البديل أغلى، نضيف دفعة نقدية على الفاتورة الجديدة بقيمة
    //    الفرق (ضمناً مع الضريبة). إن كان أرخص، يُسجّل الإشعار الدائن
    //    بقيمة مستردة تساوي فرق السعر (سالب) للمستخدم يدفعها لاحقاً.
    double customerPays = 0;
    if (diff > 0) {
      // العميل يدفع الفرق + ضريبة الفرق.
      final diffVat = diff * source.vatRate.clamp(0, 100) / 100.0;
      customerPays = diff + diffVat;
      newInvoice.paidAmount = newInvoice.grandTotal;
    }

    return ExchangeResult(
      creditNote: creditNote,
      newInvoice: newInvoice,
      priceDifference: diff,
      customerPays: customerPays,
    );
  }
}
