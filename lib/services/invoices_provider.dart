import 'package:flutter/foundation.dart';

import '../database/db_helper.dart';
import '../intelligence/registry_engine.dart';
import '../invoices/recurring_schedule.dart';
import '../models/catalog_item.dart';
import '../models/customer.dart';
import '../models/invoice.dart';
import '../intelligence/text_utils.dart' hide normalizeDigits;
import '../utils/formatters.dart';

/// فلترة القائمة الرئيسية حسب نوع المستند، أو المختومة بزاتكا.
enum DocFilter { all, invoice, inventory, quotation, zatca }

/// ترتيب القائمة الرئيسية.
enum DocSort { newest, oldest, amountDesc, amountAsc, client }

/// حالة الشاشة الرئيسية: قائمة المستندات + البحث + الفلترة + الترتيب
/// + الإحصائيات + الحذف والنسخ والتراجع.
class InvoicesProvider extends ChangeNotifier {
  InvoicesProvider(this._db);

  final DbHelper _db;

  List<InvoiceDoc> _invoices = [];
  List<CustomerRecord> _customers = [];
  List<CatalogItemRecord> _catalog = [];
  bool _loading = true;
  bool _registriesLoaded = false;
  String? _error;
  String _query = '';
  DocFilter _filter = DocFilter.all;
  DocSort _sort = DocSort.newest;

  bool get loading => _loading;
  bool get registriesLoaded => _registriesLoaded;
  String? get error => _error;
  String get query => _query;
  DocFilter get filter => _filter;
  DocSort get sort => _sort;

  /// كل المستندات المحفوظة (بدون أي فلترة) — للنسخ الاحتياطي.
  List<InvoiceDoc> get allInvoices => List<InvoiceDoc>.unmodifiable(_invoices);

  /// سجلات العملاء المحفوظة (بيانات التواصل).
  List<CustomerRecord> get customerRecords =>
      List<CustomerRecord>.unmodifiable(_customers);

  /// أصناف الكتالوج المحفوظة.
  List<CatalogItemRecord> get catalogRecords =>
      List<CatalogItemRecord>.unmodifiable(_catalog);

  void setQuery(String q) {
    _query = q;
    notifyListeners();
  }

  void setFilter(DocFilter f) {
    _filter = f;
    notifyListeners();
  }

  void setSort(DocSort s) {
    _sort = s;
    notifyListeners();
  }

  /// المستندات بعد تطبيق الفلترة والبحث والترتيب.
  /// البحث يقبل الأرقام العربية واللاتينية بالتبادل.
  List<InvoiceDoc> get invoices {
    Iterable<InvoiceDoc> list = _invoices;
    if (_filter == DocFilter.invoice) {
      list = list.where((d) => d.docType == DocType.invoice);
    } else if (_filter == DocFilter.inventory) {
      list = list.where((d) => d.docType == DocType.inventory);
    } else if (_filter == DocFilter.quotation) {
      list = list.where((d) => d.docType == DocType.quotation);
    } else if (_filter == DocFilter.zatca) {
      // المستندات المختومة بختم زاتكا المرحلة الثانية فقط.
      list = list.where((d) => d.isZatcaStamped);
    }
    final q = normalizeDigits(_query.trim()).toLowerCase();
    if (q.isNotEmpty) {
      list = list.where(
        (d) =>
            normalizeDigits(d.docNumber).toLowerCase().contains(q) ||
            d.clientName.toLowerCase().contains(q),
      );
    }
    final result = list.toList();
    switch (_sort) {
      case DocSort.newest:
        // ترتيب القاعدة (الأحدث تعديلاً) محفوظ في _invoices أصلاً.
        break;
      case DocSort.oldest:
        // القائمة الأصلية مرتبة من الأحدث؛ العكس يكفي.
        return List<InvoiceDoc>.unmodifiable(result.reversed);
      case DocSort.amountDesc:
        result.sort((a, b) => b.grandTotal.compareTo(a.grandTotal));
        break;
      case DocSort.amountAsc:
        result.sort((a, b) => a.grandTotal.compareTo(b.grandTotal));
        break;
      case DocSort.client:
        result.sort((a, b) => a.clientName.compareTo(b.clientName));
        break;
    }
    return List<InvoiceDoc>.unmodifiable(result);
  }

  // ---------- الإحصائيات (تعكس كل المستندات المحفوظة) ----------

  int get totalCount => _invoices.length;

  int get invoicesCount =>
      _invoices.where((d) => d.docType == DocType.invoice).length;

  int get inventoryCount =>
      _invoices.where((d) => d.docType == DocType.inventory).length;

  int get quotationCount =>
      _invoices.where((d) => d.docType == DocType.quotation).length;

  /// أسماء العملاء المستخدمة سابقاً (الأحدث أولاً بدون تكرار)
  /// لتعبئة اسم العميل بسرعة عند إنشاء مستند جديد.
  List<String> get clientSuggestions {
    final seen = <String>{};
    final out = <String>[];
    for (final d in _invoices) {
      final name = d.clientName.trim();
      if (name.isEmpty || seen.contains(name)) continue;
      seen.add(name);
      out.add(name);
      if (out.length >= 50) break;
    }
    return out;
  }

  double get totalAmountAll =>
      _invoices.fold(0.0, (sum, d) => sum + d.grandTotal);

  double get totalPiecesAll =>
      _invoices.fold(0.0, (sum, d) => sum + d.totalQuantity);

  /// مجموع المتبقي غير المسدد على المستندات التي تُتتبع فيها السداد.
  double get totalRemainingAll => _invoices.fold(
    0.0,
    (sum, d) => sum + (d.paymentTracked ? d.remaining : 0),
  );

  /// ملخصات العملاء (سجل + إحصاءات مجمعة من المستندات).
  List<CustomerSummary> get customerSummaries =>
      RegistryEngine.customerSummaries(
        _invoices,
        records: _customers,
        includeEmptyRecords: true,
      );

  /// ملخصات أصناف الكتالوج (سجل + إحصاءات بيع).
  List<CatalogSummary> get catalogSummaries =>
      RegistryEngine.catalogSummaries(_invoices, records: _catalog);

  /// ملخص عميل واحد بالاسم (null إن لم يوجد).
  CustomerSummary? customerSummaryByName(String name) {
    final key = normalizeArabic(name.trim());
    if (key.isEmpty) return null;
    for (final s in customerSummaries) {
      if (normalizeArabic(s.name.trim()) == key) return s;
    }
    return null;
  }

  /// مستندات عميل معين (كل الأنواع) الأحدث أولاً.
  List<InvoiceDoc> docsOfCustomer(String name) {
    final key = normalizeArabic(name.trim());
    if (key.isEmpty) return const [];
    final out = _invoices
        .where((d) => normalizeArabic(d.clientName.trim()) == key)
        .toList();
    out.sort((a, b) => b.date.compareTo(a.date));
    return out;
  }

  // ---------- العمليات ----------

  bool _recurringChecked = false;

  /// تحديث مستند واحد في الذاكرة من القاعدة (المرحلة 1 — R6): بدل إعادة
  /// تحميل كل المستندات وأصنافها ودفعاتها بعد كل دورة حفظ، يُجلب المستند
  /// المتأثر فقط ويوضع في المقدمة (ترتيب updated_at DESC). المستند المحذوف
  /// يُزال من الذاكرة. عند تعذر القراءة يُرجع للتحميل الكامل مساراً آمناً.
  Future<void> refreshInvoice(int? id) async {
    if (id == null) return;
    try {
      final fresh = await _db.getInvoice(id);
      _invoices.removeWhere((e) => e.id == id);
      if (fresh != null) {
        _invoices.insert(0, fresh);
      }
      notifyListeners();
    } catch (_) {
      await load();
    }
  }

  Future<void> load() async {
    _loading = true;
    _registriesLoaded = false;
    _error = null;
    notifyListeners();
    try {
      _invoices = await _db.getAllInvoices();
    } catch (_) {
      _error = 'تعذر تحميل البيانات من قاعدة البيانات المحلية.';
    }
    _loading = false;
    notifyListeners();
    // السجلات تحميل ثانوي هادئ: فشلها لا يمس قائمة المستندات.
    try {
      _customers = await _db.getCustomers();
      _catalog = await _db.getCatalogItems();
    } catch (_) {
      // تجاهل بأمان — السجلات تعمل من المستندات مباشرة.
    }
    _registriesLoaded = true;
    notifyListeners();
    // الفواتير المتكررة: تُفحص مرة واحدة عند أول تحميل في كل تشغيل.
    if (!_recurringChecked) {
      _recurringChecked = true;
      await runRecurring();
    }
  }

  /// إعادة تحميل السجلات فقط (بعد تعديل هاتف عميل مثلاً).
  Future<void> reloadRegistries() async {
    try {
      _customers = await _db.getCustomers();
      _catalog = await _db.getCatalogItems();
    } catch (_) {
      // تجاهل بأمان.
    }
    _registriesLoaded = true;
    notifyListeners();
  }

  /// حفظ بيانات تواصل عميل ثم تحديث السجل.
  Future<bool> saveCustomer(CustomerRecord customer) async {
    final ok = await _db.guardWrite(() => _db.saveCustomer(customer));
    if (ok) await reloadRegistries();
    return ok;
  }

  /// حذف سجل عميل (لا يحذف مستنداته).
  Future<bool> deleteCustomerRecord(int id) async {
    final ok = await _db.guardWrite(() => _db.deleteCustomer(id));
    if (ok) await reloadRegistries();
    return ok;
  }

  /// حفظ صنف في الكتالوج ثم تحديث السجل.
  Future<bool> saveCatalogItem(CatalogItemRecord item) async {
    final ok = await _db.guardWrite(() => _db.saveCatalogItem(item));
    if (ok) await reloadRegistries();
    return ok;
  }

  /// حذف صنف من الكتالوج.
  Future<bool> deleteCatalogItem(int id) async {
    final ok = await _db.guardWrite(() => _db.deleteCatalogItem(id));
    if (ok) await reloadRegistries();
    return ok;
  }

  /// جلب مستند كامل (بأصنافه) حسب المعرف.
  Future<InvoiceDoc?> getFull(int id) async {
    try {
      return await _db.getInvoice(id);
    } catch (_) {
      return null;
    }
  }

  /// حذف مستند. يعيد true عند النجاح.
  Future<bool> deleteInvoice(int id) async {
    try {
      await _db.guardWrite(() => _db.deleteInvoice(id));
      _invoices.removeWhere((e) => e.id == id);
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// تراجع عن حذف: إعادة إدراج المستند بنفس معرفته وبياناته.
  Future<bool> restoreInvoice(InvoiceDoc doc) async {
    try {
      await _db.restoreInvoice(doc);
      await refreshInvoice(doc.id);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// إنشاء إشعار دائن أو مدين مرتبط بفاتورة أصلية: ينسخ الأصناف والعميل
  /// والعملة والضريبة ويحفظ رقم الفاتورة الأصلية كمرجع. يعدّل المستخدم
  /// الأسطر المعنية (كميات/أسعار) من المحرر بعد الإنشاء.
  Future<InvoiceDoc?> createNote(InvoiceDoc src, DocType type) async {
    if (type != DocType.creditNote && type != DocType.debitNote) return null;
    try {
      final full = await _db.getInvoice(src.id!);
      if (full == null) return null;
      final note = InvoiceDoc(
        docNumber: '',
        docType: type,
        dateIso: todayIso(),
        clientName: full.clientName,
        currency: full.currency,
        notes: 'مرجع: ${full.docNumber}',
        vatRate: full.vatRate,
        refNumber: full.docNumber,
        items: [for (final e in full.items) e.clone()],
        createdAtIso: nowIso(),
        updatedAtIso: nowIso(),
      );
      final id = await _db.guardWrite(() => _db.saveInvoice(note));
      note.id = id;
      await refreshInvoice(id);
      return note;
    } catch (_) {
      return null;
    }
  }

  /// اعتماد مسودة فتصبح فاتورة عادية.
  Future<bool> finalizeDraft(InvoiceDoc src) async {
    try {
      final full = await _db.getInvoice(src.id!);
      if (full == null) return false;
      full.isDraft = false;
      await _db.guardWrite(() => _db.saveInvoice(full));
      await refreshInvoice(full.id);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// جعل فاتورة متكررة: أول إصدار بعد فترة واحدة من اليوم.
  Future<bool> makeRecurring(InvoiceDoc src, RecurFrequency f) async {
    try {
      if (src.id == null) return false;
      final first = RecurringSchedule.next(DateTime.now(), f);
      await _db.addRecurringTemplate(
        sourceInvoiceId: src.id!,
        frequency: f.name,
        nextRunIso: isoOf(first),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// تشغيل القوالب المستحقة: ينشئ مسودات فقط (لا فواتير نهائية) دون دفعات.
  /// إن حُذفت الفاتورة المصدر يُوقف القالب. يعيد عدد المسودات المنشأة.
  Future<int> runRecurring({DateTime? now}) async {
    var created = 0;
    try {
      final at = now ?? DateTime.now();
      final templates = await _db.getRecurringTemplates();
      for (final t in templates) {
        if (((t['active'] as num?)?.toInt() ?? 0) != 1) continue;
        final id = (t['id'] as num).toInt();
        final next = DateTime.tryParse('${t['next_run_iso']}');
        if (next == null) continue;
        final f = parseRecurFrequency('${t['frequency']}');
        final r = RecurringSchedule.dueRuns(next, at, f);
        if (r.due.isEmpty) continue;
        final src = await _db.getInvoice(
          (t['source_invoice_id'] as num).toInt(),
        );
        if (src == null) {
          await _db.deactivateRecurring(id);
          continue;
        }
        for (final day in r.due) {
          final draft = InvoiceDoc(
            docNumber: '',
            docType: DocType.invoice,
            dateIso: isoOf(day),
            clientName: src.clientName,
            currency: src.currency,
            notes: src.notes,
            vatRate: src.vatRate,
            discount: src.discount,
            isDraft: true,
            items: [for (final e in src.items) e.clone()],
            createdAtIso: nowIso(),
            updatedAtIso: nowIso(),
          );
          final draftId =
              await _db.guardWrite(() => _db.saveInvoice(draft));
          draft.id = draftId;
          await refreshInvoice(draftId);
          created++;
        }
        await _db.updateRecurringRun(
          id,
          nextRunIso: isoOf(r.resumeAt),
          lastRunIso: isoOf(r.due.last),
        );
      }
    } catch (_) {
      // التكرار خدمة ثانوية: فشلها لا يعطّل التطبيق.
    }
    return created;
  }

  /// إنشاء نسخة مطابقة من مستند برقم جديد وتاريخ اليوم
  /// (بدون المبلغ المدفوع — النسخة الجديدة تبدأ غير مسددة).
  /// يمكن تحويل النسخة إلى نوع آخر (مثال: عرض سعر إلى فاتورة).
  Future<InvoiceDoc?> duplicate(InvoiceDoc src, {DocType? asType}) async {
    try {
      final full = await _db.getInvoice(src.id!);
      if (full == null) return null;
      final type = asType ?? src.docType;
      final copy = InvoiceDoc(
        docNumber: '',
        docType: type,
        dateIso: todayIso(),
        clientName: src.clientName,
        currency: src.currency,
        notes: src.notes,
        paidAmount: 0.0,
        vatRate: src.vatRate,
        discount: src.discount,
        items: [for (final e in full.items) e.clone()],
        createdAtIso: nowIso(),
        updatedAtIso: nowIso(),
      );
      final copyId = await _db.guardWrite(() => _db.saveInvoice(copy));
      copy.id = copyId;
      await refreshInvoice(copyId);
      return copy;
    } catch (_) {
      return null;
    }
  }
}
