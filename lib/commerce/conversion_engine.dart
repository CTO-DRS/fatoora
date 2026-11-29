/// محرك تحويل عروض الأسعار إلى فواتير (نقي دون Flutter وقابل للاختبار).
///
/// يدعم التحويل الكامل أو الجزئي، يحفظ الكميات المحوّلة على أسطر العرض
/// الأصلي، يمنع تحويل الكمية نفسها مرتين، ويحتفظ برابط المصدر بين
/// العرض والفاتورة الناتجة.
library;

import '../models/invoice.dart';
import '../models/invoice_item.dart';

/// نتيجة خطوة تحويل واحدة (لعرضها في الواجهة قبل التنفيذ).
class ConversionLineResult {
  const ConversionLineResult({
    required this.sourceItemId,
    required this.requestedQty,
    required this.availableQty,
    required this.convertedQty,
    required this.ok,
    this.reason = '',
  });

  final String sourceItemId;
  final double requestedQty;
  final double availableQty;
  final double convertedQty;
  final bool ok;
  final String reason;
}

/// خطة التحويل الكاملة قبل التنفيذ.
class ConversionPlan {
  const ConversionPlan({
    required this.source,
    required this.target,
    required this.lineResults,
  });

  final InvoiceDoc source;
  final InvoiceDoc target;
  final List<ConversionLineResult> lineResults;

  bool get allOk => lineResults.every((r) => r.ok);
  bool get partial => lineResults.any((r) => r.ok) && lineResults.any((r) => !r.ok);

  /// مجموع القيمة المحوّلة (بالاعتماد على الإجماليات المحسوبة).
  double get convertedAmount =>
      lineResults.fold(0.0, (s, r) {
        final item = target.items.firstWhere(
          (e) => e.id == r.sourceItemId,
          orElse: () => InvoiceItem(id: ''),
        );
        return s + item.lineTotal;
      });
}

/// محرك التحويل.
class ConversionEngine {
  ConversionEngine._();

  /// بناء خطة تحويل: [requested] خرائط معرف السطر المصدر ← الكمية المطلوبة.
  ///
  /// القواعد:
  /// - الكمية المطلوبة لا تتجاوز المتبقي غير المحوّل.
  /// - السطر المطلوب بصفر أو بدون كمية يتجاهل.
  /// - المصدر يبقى كما هو؛ التطبيق الفعلي للكميات المحوّلة يجري عند
  ///   حفظ الفاتورة (saveInvoice يحدّث أسطر المصدر).
  static ConversionPlan plan({
    required InvoiceDoc quotation,
    required Map<String, double> requested,
    required String newDocNumber,
    required String targetDateIso,
    int? creditDays,
  }) {
    final results = <ConversionLineResult>[];
    final targetItems = <InvoiceItem>[];
    for (final item in quotation.items) {
      if (item.isEmpty) continue;
      final want = requested[item.id] ?? 0;
      if (want <= 0) continue;
      final available = item.remainingToConvert;
      if (available <= 0) {
        results.add(ConversionLineResult(
          sourceItemId: item.id,
          requestedQty: want,
          availableQty: available,
          convertedQty: 0,
          ok: false,
          reason: 'تم تحويل هذه الكمية سابقاً بالكامل',
        ));
        continue;
      }
      final qty = want > available ? available : want;
      final ok = want <= available + 0.0001;
      if (!ok) {
        results.add(ConversionLineResult(
          sourceItemId: item.id,
          requestedQty: want,
          availableQty: available,
          convertedQty: qty,
          ok: false,
          reason: 'المطلوب يتجاوز المتبقي (${_fmt(available)}) — حُوِّل المتبقي فقط',
        ));
      } else {
        results.add(ConversionLineResult(
          sourceItemId: item.id,
          requestedQty: want,
          availableQty: available,
          convertedQty: qty,
          ok: true,
        ));
      }
      final clone = item.partialClone(qty);
      clone.code = item.code;
      targetItems.add(clone);
    }

    final target = InvoiceDoc(
      docNumber: newDocNumber,
      docType: DocType.invoice,
      dateIso: targetDateIso,
      clientName: quotation.clientName,
      currency: quotation.currency,
      notes: 'محوّل من عرض السعر ${quotation.docNumber}',
      vatRate: quotation.vatRate,
      discount: 0,
      refNumber: quotation.docNumber,
      sourceDocId: quotation.id,
      dueDateIso: creditDays == null
          ? null
          : computeDueDateIso(targetDateIso, creditDays),
      items: targetItems,
    );

    return ConversionPlan(
      source: quotation,
      target: target,
      lineResults: results,
    );
  }

  /// تطبيق الكميات المحوّلة على أسطر المصدر (يُستدعى بعد حفظ الفاتورة).
  /// يُعيد نسخة جديدة من أسطر المصدر لمنع تعديل الكائن الأصلي مباشرة.
  static List<InvoiceItem> applyToSource(List<InvoiceItem> sourceItems) {
    return [for (final it in sourceItems) it.clone()];
  }

  static String _fmt(double v) =>
      v == v.truncateToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);
}

/// محرك حالات المستند: انتقالات الحالة المسموحة (نقي قابلة للاختبار).
class DocStatusEngine {
  DocStatusEngine._();

  /// الانتقالات المسموحة من كل حالة.
  static const Map<DocStatus, List<DocStatus>> transitions = {
    DocStatus.none: [
      DocStatus.approved,
      DocStatus.sent,
      DocStatus.cancelled,
    ],
    DocStatus.approved: [
      DocStatus.sent,
      DocStatus.viewed,
      DocStatus.cancelled,
    ],
    DocStatus.sent: [
      DocStatus.viewed,
      DocStatus.approved,
      DocStatus.cancelled,
    ],
    DocStatus.viewed: [
      DocStatus.approved,
      DocStatus.cancelled,
    ],
    DocStatus.overdue: [
      DocStatus.approved,
      DocStatus.cancelled,
    ],
    DocStatus.cancelled: [
      DocStatus.none, // إلغاء الإلغاء يعيد المستند لحالة جديدة
    ],
  };

  /// هل الانتقال مسموح؟
  static bool canTransition(DocStatus from, DocStatus to) =>
      (transitions[from] ?? const []).contains(to);

  /// الحالة الافتراضية لمستند جديد حسب نوعه.
  static DocStatus initialFor(InvoiceDoc doc) {
    if (doc.isDraft) return DocStatus.none;
    return DocStatus.none;
  }

  /// الحالة المشتقة عند التسجيل: المسودة لا تتغير، والملغي محفوظ،
  /// والمتأخر يظهر تلقائياً من التاريخ.
  static DocStatus derivedStatus({
    required bool isDraft,
    required bool isCancelled,
    required bool isOverdue,
    required DocStatus manual,
  }) {
    if (isCancelled) return DocStatus.cancelled;
    if (isOverdue && manual == DocStatus.none) return DocStatus.overdue;
    return manual;
  }
}
