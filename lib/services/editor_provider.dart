import 'package:flutter/foundation.dart';

import '../database/db_helper.dart';
import '../intelligence/error_guard.dart';
import '../intelligence/models.dart';
import '../models/invoice.dart';
import '../models/invoice_item.dart';
import '../models/payment.dart';
import '../utils/formatters.dart';

/// حقول الترتيب المدعومة لصفوف الجدول.
enum SortField { none, code, reference, quantity }

enum SortDirection { asc, desc }

enum EditorSaveStatus {
  saved,
  blocked,
  confirmationRequired,
  cancelled,
  failed,
}

typedef SaveWarningConfirmer =
    Future<bool> Function(List<GuardMessage> warnings);

class EditorSaveResult {
  const EditorSaveResult({required this.status, this.messages = const []});

  final EditorSaveStatus status;
  final List<GuardMessage> messages;

  bool get isSaved => status == EditorSaveStatus.saved;
}

/// حالة شاشة إنشاء/تعديل المستند (فاتورة أو جدول جرد):
/// رأس المستند + صفوف الأصناف + السداد + التثبيت + البحث + الترتيب.
class EditorProvider extends ChangeNotifier {
  EditorProvider({
    required InvoiceDoc doc,
    DbHelper? db,
    this.defaultCurrency = '',
    this.guardDocsSource,
  }) : _doc = doc,
       _db = db ?? DbHelper.instance,
       _originalOrder = List<String>.of(doc.items.map((e) => e.id));

  final DbHelper _db;

  /// مصدر سياق الفحص الوقائي (المرحلة 1 — R6): يُمرَّر من مزود الفواتير
  /// القائم في الذاكرة بدل إعادة تحميل كل المستندات من القاعدة عند كل
  /// حفظ. null → التحميل من القاعدة كما سابقاً (الاختبارات).
  final List<InvoiceDoc> Function()? guardDocsSource;
  final InvoiceDoc _doc;
  final String defaultCurrency;

  InvoiceDoc get doc => _doc;

  /// هل هذا مستند جديد (لم يُحفظ بعد)؟
  bool get isNew => _doc.id == null;

  /// هل توجد تعديلات غير محفوظة في الجلسة الحالية؟
  bool _dirty = false;
  bool get isDirty => _dirty;

  String _searchQuery = '';
  String get searchQuery => _searchQuery;

  SortField sortField = SortField.none;
  SortDirection sortDirection = SortDirection.asc;

  /// القيم المثبتة لتسريع إدخال الأسطر المتكررة:
  /// كل سطر جديد يرث النوع والسعر المثبتين تلقائياً.
  String? pinnedType;
  double? pinnedPrice;

  bool get hasPinnedType => pinnedType != null;
  bool get hasPinnedPrice => pinnedPrice != null;
  bool get hasAnyPin => pinnedType != null || pinnedPrice != null;

  /// ترتيب الإدخال الأصلي للسطور (لإعادة الترتيب عند الطلب).
  final List<String> _originalOrder;

  /// الصفوف بعد تطبيق البحث (الترتيب مطبق على القائمة الأصلية).
  List<InvoiceItem> get visibleItems {
    final q = _searchQuery.trim();
    if (q.isEmpty) {
      return List<InvoiceItem>.unmodifiable(_doc.items);
    }
    final nq = normalizeDigits(q).toLowerCase();
    return List<InvoiceItem>.unmodifiable(
      _doc.items.where((e) {
        if (e.code.toLowerCase().contains(nq)) return true;
        if (e.reference.toLowerCase().contains(nq)) return true;
        if (e.type.toLowerCase().contains(nq)) return true;
        if (e.notes.toLowerCase().contains(nq)) return true;
        if (e.quantity != null && plainNum(e.quantity!).contains(nq))
          return true;
        if (e.unitPrice != null && plainNum(e.unitPrice!).contains(nq)) {
          return true;
        }
        if (plainNum(e.lineTotal).contains(nq)) return true;
        return false;
      }),
    );
  }

  // ---------- رأس المستند ----------

  void setDocNumber(String v) {
    _doc.docNumber = v;
    _dirty = true;
    notifyListeners();
  }

  void setClientName(String v) {
    _doc.clientName = v;
    _dirty = true;
    notifyListeners();
  }

  /// تغيير حالة المسودة يتطلب إجراءً صريحاً من المستخدم.
  void setDraft(bool value) {
    if (_doc.isDraft == value) return;
    _doc.isDraft = value;
    _dirty = true;
    notifyListeners();
  }

  void setCurrency(String v) {
    _doc.currency = v;
    _dirty = true;
    notifyListeners();
  }

  void setNotes(String v) {
    _doc.notes = v;
    _dirty = true;
    notifyListeners();
  }

  void setDate(DateTime d) {
    _doc.dateIso = d.toIso8601String();
    _dirty = true;
    notifyListeners();
  }

  /// تحديث المبلغ المدفوع (نص فارغ يعني صفر).
  void setPaidAmount(double? v) {
    _doc.paidAmount = v ?? 0.0;
    _dirty = true;
    notifyListeners();
  }

  /// تحديث نسبة الضريبة (محدودة بين 0 و 100).
  void setVatRate(double? v) {
    final value = (v ?? 0.0).clamp(0.0, 100.0).toDouble();
    if (_doc.vatRate == value) return;
    _doc.vatRate = value;
    _dirty = true;
    notifyListeners();
  }

  /// تحديث مبلغ الخصم (لا يكون سالباً).
  void setDiscount(double? v) {
    final value = (v ?? 0.0) < 0 ? 0.0 : (v ?? 0.0);
    if (_doc.discount == value) return;
    _doc.discount = value;
    _dirty = true;
    notifyListeners();
  }

  // ---------- الدفعات المتعددة (جديد 2.0) ----------

  /// سجل الدفعات الحالي على المستند.
  List<PaymentRecord> get payments => List.unmodifiable(_doc.payments);

  bool get hasPayments => _doc.payments.isNotEmpty;

  /// إضافة دفعة جديدة: تُحدّث المبلغ المدفوع تلقائياً.
  void addPayment(PaymentRecord payment) {
    _doc.payments.add(payment);
    _doc.paidAmount = PaymentMath.total(_doc.payments);
    _dirty = true;
    notifyListeners();
  }

  /// تعديل دفعة قائمة بالمعرف المرجعي.
  void updatePayment(String reference, PaymentRecord updated) {
    final idx = _doc.payments.indexWhere((p) => p.reference == reference);
    if (idx < 0) return;
    _doc.payments[idx] = updated;
    _doc.paidAmount = PaymentMath.total(_doc.payments);
    _dirty = true;
    notifyListeners();
  }

  /// حذف دفعة: المبلغ المدفوع يُعاد حسابه تلقائياً.
  void removePayment(String reference) {
    _doc.payments.removeWhere((p) => p.reference == reference);
    _doc.paidAmount = PaymentMath.total(_doc.payments);
    _dirty = true;
    notifyListeners();
  }

  /// حذف كل الدفعات (مسار استرجاع الحقل السريع القديم).
  void clearPayments() {
    if (_doc.payments.isEmpty && _doc.paidAmount == 0) return;
    _doc.payments.clear();
    _doc.paidAmount = 0;
    _dirty = true;
    notifyListeners();
  }

  // ---------- الصفوف ----------

  /// إضافة سطر جديد (يرث النوع والسعر المثبتين إن وُجدا).
  InvoiceItem addItem() {
    final item = InvoiceItem(
      id: InvoiceItem.newId(),
      type: pinnedType ?? '',
      unitPrice: pinnedPrice,
    );
    _doc.items.add(item);
    _originalOrder.add(item.id);
    _dirty = true;
    notifyListeners();
    return item;
  }

  /// تحديث حقول سطر معين.
  void updateItem(
    String id, {
    String? code,
    String? reference,
    String? type,
    String? notes,
    double? quantity,
    bool quantityEmpty = false,
    double? unitPrice,
    bool unitPriceEmpty = false,
  }) {
    final idx = _doc.items.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    final item = _doc.items[idx];
    if (code != null) item.code = code;
    if (reference != null) item.reference = reference;
    if (type != null) item.type = type;
    if (notes != null) item.notes = notes;
    if (quantityEmpty) {
      item.quantity = null;
    } else if (quantity != null) {
      item.quantity = quantity;
    }
    if (unitPriceEmpty) {
      item.unitPrice = null;
    } else if (unitPrice != null) {
      item.unitPrice = unitPrice;
    }
    _dirty = true;
    notifyListeners();
  }

  /// حذف سطر.
  void removeItem(String id) {
    _doc.items.removeWhere((e) => e.id == id);
    _originalOrder.remove(id);
    _dirty = true;
    notifyListeners();
  }

  /// تكرار سطر N مرة بنفس الكود والنوع والسعر (يُترك العدد فارغاً لكل نسخة)
  /// لإدخال أسطر متعددة لنفس الصنف بضغطة واحدة.
  void duplicateItem(String id, int times) {
    final idx = _doc.items.indexWhere((e) => e.id == id);
    if (idx < 0 || times <= 0) return;
    final src = _doc.items[idx];
    final copies = List<InvoiceItem>.generate(
      times,
      (_) => InvoiceItem(
        id: InvoiceItem.newId(),
        code: src.code,
        reference: src.reference,
        type: src.type,
        unitPrice: src.unitPrice,
      ),
    );
    _doc.items.insertAll(idx + 1, copies);
    // النسخ تأتي مباشرة بعد السطر الأصلي حتى في الترتيب الأصلي
    // (استعادة الترتيب تعيدها لمكانها الصحيح).
    final pos = _originalOrder.indexOf(id);
    final ids = [for (final c in copies) c.id];
    if (pos < 0) {
      _originalOrder.addAll(ids);
    } else {
      _originalOrder.insertAll(pos + 1, ids);
    }
    _dirty = true;
    notifyListeners();
  }

  // ---------- التثبيت ----------

  /// تثبيت/إلغاء تثبيت النوع.
  void togglePinType(String type) {
    if (type.trim().isEmpty) return;
    pinnedType = (pinnedType == type) ? null : type;
    notifyListeners();
  }

  /// تثبيت/إلغاء تثبيت سعر الفردي.
  void togglePinPrice(double price) {
    pinnedPrice = (pinnedPrice == price) ? null : price;
    notifyListeners();
  }

  void clearPins() {
    pinnedType = null;
    pinnedPrice = null;
    notifyListeners();
  }

  // ---------- البحث والترتيب ----------

  void setSearchQuery(String q) {
    _searchQuery = q;
    notifyListeners();
  }

  /// ترتيب الصفوف حسب حقل معين؛ تكرار الاختيار يعكس الاتجاه.
  /// اختيار "none" يعيد ترتيب الإدخال الأصلي.
  void sortBy(SortField field) {
    if (field == SortField.none) {
      restoreOriginalOrder();
      return;
    }
    if (sortField == field) {
      sortDirection = sortDirection == SortDirection.asc
          ? SortDirection.desc
          : SortDirection.asc;
    } else {
      sortField = field;
      sortDirection = SortDirection.asc;
    }
    _applySort();
    notifyListeners();
  }

  /// استعادة ترتيب الإدخال الأصلي.
  void restoreOriginalOrder() {
    sortField = SortField.none;
    final orderMap = {
      for (var i = 0; i < _originalOrder.length; i++) _originalOrder[i]: i,
    };
    _doc.items.sort(
      (a, b) => (orderMap[a.id] ?? _originalOrder.length).compareTo(
        orderMap[b.id] ?? _originalOrder.length,
      ),
    );
    notifyListeners();
  }

  void _applySort() {
    int cmp(InvoiceItem a, InvoiceItem b) {
      int c;
      if (sortField == SortField.code) {
        c = compareNatural(a.code, b.code);
      } else if (sortField == SortField.reference) {
        c = compareNatural(a.reference, b.reference);
      } else {
        c = (a.quantity ?? 0).compareTo(b.quantity ?? 0);
      }
      return sortDirection == SortDirection.asc ? c : -c;
    }

    _doc.items.sort(cmp);
  }

  /// تطبيق اقتراح ذكي على سطر: يملأ النوع دائماً، ويملأ الكود والرقم
  /// المرجعي والسعر فقط إذا كانت الحقول فارغة (حفاظاً على إدخال المستخدم).
  void applyItemSuggestion(String itemId, ItemSuggestion s) {
    final idx = _doc.items.indexWhere((e) => e.id == itemId);
    if (idx < 0) return;
    final item = _doc.items[idx];
    if (s.type.isNotEmpty) item.type = s.type;
    if (s.code.isNotEmpty && item.code.trim().isEmpty) {
      item.code = s.code;
    }
    if (s.reference.isNotEmpty && item.reference.trim().isEmpty) {
      item.reference = s.reference;
    }
    if (s.price != null && s.price! > 0 && item.unitPrice == null) {
      item.unitPrice = s.price;
    }
    _dirty = true;
    notifyListeners();
  }

  // ---------- الحفظ ----------

  /// يفحص المستند محلياً قبل الكتابة؛ يمنع أخطاء الحساب ويطلب تأكيداً
  /// صريحاً للتحذيرات القابلة للتجاوز.
  Future<EditorSaveResult> save({SaveWarningConfirmer? confirmWarnings}) async {
    try {
      final source = guardDocsSource;
      final previousDocs = source != null
          ? source()
          : await _db.getAllInvoices();
      final messages = ErrorGuard.inspect(
        _doc,
        ErrorGuard.contextFrom(previousDocs, defaultCurrency),
      );
      if (messages.any((m) => m.severity == GuardSeverity.error)) {
        return EditorSaveResult(
          status: EditorSaveStatus.blocked,
          messages: messages,
        );
      }
      final warnings = messages
          .where((m) => m.severity == GuardSeverity.warning)
          .toList(growable: false);
      if (warnings.isNotEmpty) {
        if (confirmWarnings == null) {
          return EditorSaveResult(
            status: EditorSaveStatus.confirmationRequired,
            messages: messages,
          );
        }
        if (!await confirmWarnings(warnings)) {
          return EditorSaveResult(
            status: EditorSaveStatus.cancelled,
            messages: messages,
          );
        }
      }

      _doc.updatedAtIso = nowIso();
      _doc.createdAtIso ??= _doc.updatedAtIso;
      final id = await _db.guardWrite(() => _db.saveInvoice(_doc));
      _doc.id = id;
      // القاعدة تتجاهل السطور الفارغة؛ نحذفها من الذاكرة أيضاً
      // بعد نجاح الحفظ (لا قبل — حفاظاً على البيانات عند الفشل).
      _doc.items.removeWhere((e) => e.isEmpty);
      _dirty = false;
      notifyListeners();
      return EditorSaveResult(
        status: EditorSaveStatus.saved,
        messages: messages,
      );
    } catch (_) {
      return const EditorSaveResult(status: EditorSaveStatus.failed);
    }
  }
}
