import 'invoice_item.dart';
import 'payment.dart';

/// أنواع المستندات المدعومة: فاتورة، جدول جرد، أو عرض سعر.
enum DocType { invoice, inventory, quotation, creditNote, debitNote }

extension DocTypeX on DocType {
  /// الاسم المعروض بالعربية.
  String get label {
    switch (this) {
      case DocType.invoice:
        return 'فاتورة';
      case DocType.inventory:
        return 'جدول جرد';
      case DocType.quotation:
        return 'عرض سعر';
      case DocType.creditNote:
        return 'إشعار دائن';
      case DocType.debitNote:
        return 'إشعار مدين';
    }
  }

  /// بادئة ترقيم المستند.
  String get prefix {
    switch (this) {
      case DocType.invoice:
        return 'FTR';
      case DocType.inventory:
        return 'JRD';
      case DocType.quotation:
        return 'QTN';
      case DocType.creditNote:
        return 'CRN';
      case DocType.debitNote:
        return 'DBN';
    }
  }
}

DocType parseDocType(String value) {
  switch (value) {
    case 'inventory':
      return DocType.inventory;
    case 'quotation':
      return DocType.quotation;
    case 'creditNote':
      return DocType.creditNote;
    case 'debitNote':
      return DocType.debitNote;
    default:
      return DocType.invoice;
  }
}

/// حالة السداد للمستند (تُحسب تلقائياً من المدفوع مقابل الإجمالي).
enum PaymentStatus { paid, partial, unpaid, none }

/// حالة سير المستند التجاري (منفصلة عن حالة السداد).
///
/// القيم الفارغة تعني «جديدة بلا إجراءات»، والمتأخر يُحسب تلقائياً
/// من تاريخ الاستحقاق، ولا يعترض قيمة السداد على هذه الحالة.
enum DocStatus { none, approved, sent, viewed, overdue, cancelled }

extension DocStatusX on DocStatus {
  /// الاسم المعروض بالعربية.
  String get label {
    switch (this) {
      case DocStatus.none:
        return 'جديدة';
      case DocStatus.approved:
        return 'معتمد';
      case DocStatus.sent:
        return 'مُرسل';
      case DocStatus.viewed:
        return 'مشاهد';
      case DocStatus.overdue:
        return 'متأخر';
      case DocStatus.cancelled:
        return 'ملغي';
    }
  }

  /// الاسم المخزن في قاعدة البيانات.
  String get storage => name;

  /// هل الحالة معروضة كشارة في البطاقات؟
  bool get isBadge => this != DocStatus.none;
}

/// تحليل حالة مخزنة إلى قيمة enum بأمان (القيم غير المعروفة = none).
DocStatus parseDocStatus(String value) {
  for (final s in DocStatus.values) {
    if (s.name == value) return s;
  }
  return DocStatus.none;
}

/// تاريخ استحقاق محسوب: تاريخ الإصدار + أيام السماح (افتراضي 30).
String computeDueDateIso(String issuedIso, int creditDays) {
  final d = DateTime.tryParse(issuedIso) ?? DateTime.now();
  return d
      .add(Duration(days: creditDays < 0 ? 0 : creditDays))
      .toIso8601String();
}

extension PaymentStatusX on PaymentStatus {
  /// الاسم الكامل المعروض (في PDF والإحصائيات).
  String get label {
    switch (this) {
      case PaymentStatus.paid:
        return 'مدفوعة بالكامل';
      case PaymentStatus.partial:
        return 'مدفوعة جزئياً';
      case PaymentStatus.unpaid:
        return 'غير مدفوعة';
      case PaymentStatus.none:
        return 'بدون مبالغ';
    }
  }

  /// الاسم المختصر (في البطاقات والشارات).
  String get shortLabel {
    switch (this) {
      case PaymentStatus.paid:
        return 'مسددة';
      case PaymentStatus.partial:
        return 'سداد جزئي';
      case PaymentStatus.unpaid:
        return 'غير مسددة';
      case PaymentStatus.none:
        return '—';
    }
  }
}

/// رأس المستند (فاتورة، جدول جرد، أو عرض سعر) مع قائمة أصنافه
/// وبيانات السداد والخصم والضريبة.
class InvoiceDoc {
  InvoiceDoc({
    this.id,
    required this.docNumber,
    this.docType = DocType.invoice,
    required this.dateIso,
    this.clientName = '',
    this.currency = '',
    this.notes = '',
    this.paidAmount = 0.0,
    this.vatRate = 0.0,
    this.discount = 0.0,
    this.refNumber = '',
    this.isDraft = false,
    this.docStatus = DocStatus.none,
    this.sourceDocId,
    this.dueDateIso,
    this.customerSignature = '',
    this.zatcaUuid = '',
    this.zatcaQr = '',
    this.zatcaHash = '',
    this.zatcaSignature = '',
    this.zatcaPublicKey = '',
    this.zatcaStamp = '',
    this.zatcaXml = '',
    this.zatcaStampedAt = '',
    this.zatcaReportStatus = '',
    this.zatcaReportAt = '',
    List<InvoiceItem>? items,
    List<PaymentRecord>? payments,
    this.createdAtIso,
    this.updatedAtIso,
  }) : items = items ?? <InvoiceItem>[],
       payments = payments ?? <PaymentRecord>[];

  /// معرف قاعدة البيانات (null للمستند الجديد قبل الحفظ).
  int? id;

  /// رقم المستند (FTR-0001 / JRD-0001) قابل للتعديل.
  String docNumber;

  /// نوع المستند.
  DocType docType;

  /// تاريخ المستند بصيغة ISO.
  String dateIso;

  /// اسم العميل / المورد.
  String clientName;

  /// العملة (اختيارية، مثل: ر.س).
  String currency;

  /// ملاحظات عامة.
  String notes;

  /// المبلغ المدفوع من هذا المستند (الافتراضي 0 = غير مدفوع).
  double paidAmount;

  /// نسبة ضريبة القيمة المضافة بالبالمئة (0-100، والصفر = بدون ضريبة).
  double vatRate;

  /// مبلغ الخصم بالعملة (يُطبق قبل الضريبة ولا يتجاوز المجموع).
  double discount;

  /// رقم الفاتورة الأصلية التي يستند إليها الإشعار الدائن/المدين.
  String refNumber;

  /// مسودة (تُنشأ تلقائياً من فاتورة متكررة وتنتظر اعتماد المستخدم).
  bool isDraft;

  /// حالة سير المستند (معتمد/مرسل/مشاهد/متأخر/ملغي) — منفصلة عن السداد.
  DocStatus docStatus;

  /// معرف المستند المصدر (عرض السعر الذي حُوِّل إلى هذه الفاتورة).
  int? sourceDocId;

  /// تاريخ الاستحقاق الصريح (اختياري؛ يُشتق من أيام السماح إن تُرك فارغاً).
  String? dueDateIso;

  /// اسم ملف صورة توقيع العميل (PNG داخل مجلد التوقيعات، نفس نمط
  /// صور المنتجات). فارغ = بلا توقيع. تُعرض الصورة في ملف PDF فوق
  /// سطر «توقيع المشتري».
  String customerSignature;

  /// معرف UUID الخاص بفاتورة ZATCA المرحلة الثانية (يُولّد عند أول ختم
  /// ويُحفظ ليظل ثابتاً عبر إعادة الختم والإبلاغ).
  String zatcaUuid;

  /// نص رمز QR المرحلة الثانية (Base64 لوسوم TLV 1-9) الجاهز للطباعة.
  String zatcaQr;

  /// بصمة XML SHA-256 (الوسم 6) بعد الختم.
  String zatcaHash;

  /// توقيع البصمة (الوسم 7) بعد الختم.
  String zatcaSignature;

  /// المفتاح العام SPKI DER بBase64 (الوسم 8) لحظة الختم.
  String zatcaPublicKey;

  /// ختم التوقيع (الوسم 9) بعد الختم.
  String zatcaStamp;

  /// نص XML UBL الكامل لحظة الختم (مدخل الإبلاغ للبوابة).
  String zatcaXml;

  /// وقت الختم بصيغة ISO (فارغ = غير مختوم).
  String zatcaStampedAt;

  /// حالة الإبلاغ للبوابة (فارغ = لم يُبلّغ؛ REPORTED = قُبل).
  String zatcaReportStatus;

  /// وقت آخر محاولة إبلاغ بصيغة ISO.
  String zatcaReportAt;

  /// هل المستند مختوم بختم ZATCA المرحلة الثانية؟
  bool get isZatcaStamped =>
      zatcaQr.trim().isNotEmpty && zatcaUuid.trim().isNotEmpty;

  /// هل أُبلغت البوابة بهذا المستند ونجحت العملية؟
  bool get isZatcaReported =>
      zatcaReportStatus.trim().toUpperCase() == 'REPORTED';

  /// إشعار دائن أو مدين.
  bool get isNote =>
      docType == DocType.creditNote || docType == DocType.debitNote;

  /// هل المستند متأخر؟ (مستحق غير مسدد وتجاوز تاريخ الاستحقاق).
  bool isOverdue({int creditDays = 30, DateTime? now}) {
    if (docStatus == DocStatus.cancelled) return false;
    if (isDraft || docType == DocType.quotation) return false;
    if (remaining <= 0) return false;
    final nowX = now ?? DateTime.now();
    final due = effectiveDueDate(creditDays);
    return nowX.isAfter(due.add(const Duration(days: 1)));
  }

  /// تاريخ الاستحقاق الفعلي: الصريح إن وُجد وإلا المشتق من أيام السماح.
  DateTime effectiveDueDate(int creditDays) {
    if (dueDateIso != null && dueDateIso!.isNotEmpty) {
      return DateTime.tryParse(dueDateIso!) ??
          date.add(const Duration(days: 30));
    }
    return DateTime.tryParse(computeDueDateIso(dateIso, creditDays)) ??
        date.add(const Duration(days: 30));
  }

  /// الحالة الفعالة المعروضة: تُدمج الحالة اليدوية والتأخر التلقائي.
  DocStatus effectiveStatus({int creditDays = 30, DateTime? now}) {
    if (docStatus == DocStatus.cancelled) return DocStatus.cancelled;
    if (isOverdue(creditDays: creditDays, now: now)) {
      return DocStatus.overdue;
    }
    return docStatus;
  }

  /// صفوف جدول الأصناف.
  final List<InvoiceItem> items;

  /// سجل الدفعات المسجلة على هذا المستند (مجموعها يغذي المبلغ المدفوع).
  final List<PaymentRecord> payments;

  String? createdAtIso;
  String? updatedAtIso;

  DateTime get date => DateTime.tryParse(dateIso) ?? DateTime.now();

  /// عدد الأصناف (عدد الصفوف غير الفارغة).
  int get itemsCount => items.where((e) => !e.isEmpty).length;

  /// إجمالي القطع (مجموع الأعداد).
  double get totalQuantity =>
      items.fold(0.0, (sum, e) => sum + (e.quantity ?? 0));

  /// المجموع قبل الخصم والضريبة (مجموع إجماليات الأسطر).
  double get totalAmount => items.fold(0.0, (sum, e) => sum + e.lineTotal);

  /// مبلغ الخصم الفعلي (لا يتجاوز المجموع ولا يكون سالباً).
  double get discountAmount {
    final d = discount;
    if (d <= 0) return 0.0;
    return d > totalAmount ? totalAmount : d;
  }

  /// الصافي بعد الخصم وقبل الضريبة.
  double get netTotal => totalAmount - discountAmount;

  /// مبلغ الضريبة المحسوب من الصافي.
  double get vatAmount => netTotal * vatRate.clamp(0, 100) / 100.0;

  /// المبلغ الإجمالي النهائي (الصافي + الضريبة).
  double get grandTotal => netTotal + vatAmount;

  /// هل يظهر تفصيل الخصم/الضريبة لهذا المستند؟
  bool get hasChargesBreakdown => discountAmount > 0 || vatRate > 0;

  /// المبلغ المتبقي غير المسدد (لا يكون سالباً).
  double get remaining {
    final r = grandTotal - paidAmount;
    return r <= 0 ? 0 : r;
  }

  /// حالة السداد تُحسب تلقائياً.
  PaymentStatus get paymentStatus {
    if (grandTotal <= 0) {
      return paidAmount > 0 ? PaymentStatus.paid : PaymentStatus.none;
    }
    if (paidAmount + 0.005 >= grandTotal) return PaymentStatus.paid;
    if (paidAmount <= 0) return PaymentStatus.unpaid;
    return PaymentStatus.partial;
  }

  /// هل تُعرض بيانات السداد لهذا المستند؟
  /// تُعرض دائماً للفواتير، ولبقية الأنواع فقط إذا أُدخل مبلغ مدفوع.
  bool get paymentTracked => docType == DocType.invoice || paidAmount > 0;

  /// لاحقة العملة للعرض (مثال: ' ر.س').
  String get currencySuffix =>
      currency.trim().isEmpty ? '' : ' ${currency.trim()}';

  /// تاريخ آخر دفعة مسجلة (null إن لم توجد دفعات).
  DateTime? get lastPaymentDate {
    DateTime? latest;
    for (final p in payments) {
      final d = p.date;
      if (latest == null || d.isAfter(latest)) latest = d;
    }
    return latest;
  }

  /// نسبة السداد 0..1 (لشريط التقدم في البطاقات).
  double get paymentProgress {
    if (grandTotal <= 0) return paidAmount > 0 ? 1 : 0;
    return (paidAmount / grandTotal).clamp(0, 1);
  }

  /// نسخ الدفعات من مستند آخر (تُستخدم عند الاستعادة والمعاينة).
  void adoptPaymentsFrom(InvoiceDoc other) {
    payments
      ..clear()
      ..addAll([for (final p in other.payments) p.clone()]);
  }

  Map<String, Object?> toMap({required String nowIso}) => {
    'doc_number': docNumber.trim(),
    'doc_type': docType.name,
    'date_iso': dateIso,
    'client_name': clientName.trim(),
    'currency': currency.trim(),
    'notes': notes,
    'paid_amount': paidAmount,
    'vat_rate': vatRate,
    'discount': discount,
    'ref_number': refNumber.trim(),
    'is_draft': isDraft ? 1 : 0,
    'doc_status': docStatus.name,
    'source_doc_id': sourceDocId,
    'due_date_iso': dueDateIso,
    // التوقيع يُكتب فقط عند وجوده: خرائط السجلات القديمة (نسخ احتياطية
    // أو جداول قديمة في الاختبارات) بلا عمود customer_signature تقبل
    // الخريطة كما هي — والفارغ يعود لافتراضي العمود '' تلقائياً.
    if (customerSignature.trim().isNotEmpty)
      'customer_signature': customerSignature.trim(),
    'zatca_uuid': zatcaUuid,
    'zatca_qr': zatcaQr,
    'zatca_hash': zatcaHash,
    'zatca_signature': zatcaSignature,
    'zatca_public_key': zatcaPublicKey,
    'zatca_stamp': zatcaStamp,
    'zatca_xml': zatcaXml,
    'zatca_stamped_at': zatcaStampedAt,
    'zatca_report_status': zatcaReportStatus,
    'zatca_report_at': zatcaReportAt,
    'created_at': createdAtIso ?? nowIso,
    'updated_at': nowIso,
  };

  factory InvoiceDoc.fromMap(
    Map<String, Object?> map,
    List<InvoiceItem> items,
  ) => InvoiceDoc(
    id: map['id'] as int?,
    docNumber: '${map['doc_number'] ?? ''}',
    docType: parseDocType('${map['doc_type'] ?? ''}'),
    dateIso: '${map['date_iso'] ?? ''}',
    clientName: '${map['client_name'] ?? ''}',
    currency: '${map['currency'] ?? ''}',
    notes: '${map['notes'] ?? ''}',
    paidAmount: (map['paid_amount'] as num?)?.toDouble() ?? 0.0,
    vatRate: ((map['vat_rate'] as num?)?.toDouble() ?? 0.0)
        .clamp(0, 100)
        .toDouble(),
    discount: (map['discount'] as num?)?.toDouble() ?? 0.0,
    refNumber: '${map['ref_number'] ?? ''}',
    isDraft: ((map['is_draft'] as num?)?.toInt() ?? 0) == 1,
    docStatus: parseDocStatus('${map['doc_status'] ?? ''}'),
    sourceDocId: map['source_doc_id'] as int?,
    dueDateIso: map['due_date_iso'] as String?,
    customerSignature: '${map['customer_signature'] ?? ''}',
    zatcaUuid: '${map['zatca_uuid'] ?? ''}',
    zatcaQr: '${map['zatca_qr'] ?? ''}',
    zatcaHash: '${map['zatca_hash'] ?? ''}',
    zatcaSignature: '${map['zatca_signature'] ?? ''}',
    zatcaPublicKey: '${map['zatca_public_key'] ?? ''}',
    zatcaStamp: '${map['zatca_stamp'] ?? ''}',
    zatcaXml: '${map['zatca_xml'] ?? ''}',
    zatcaStampedAt: '${map['zatca_stamped_at'] ?? ''}',
    zatcaReportStatus: '${map['zatca_report_status'] ?? ''}',
    zatcaReportAt: '${map['zatca_report_at'] ?? ''}',
    createdAtIso: map['created_at'] as String?,
    updatedAtIso: map['updated_at'] as String?,
    items: items,
  );
}
