import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:intl/intl.dart';

import '../database/db_helper.dart';
import '../database/migrations.dart';
import '../models/catalog_item.dart';
import '../models/customer.dart';
import '../models/invoice.dart';
import '../models/invoice_item.dart';
import '../models/payment.dart';
import '../utils/formatters.dart';
import '../security/crypto_service.dart';
import '../intelligence/backup_schedule_engine.dart';
import 'backup_attachments.dart';
import 'file_service.dart';

/// نتيجة تحليل نسخة احتياطية: المستندات + السجلات + الإعدادات.
class BackupData {
  const BackupData({
    required this.docs,
    this.customers = const [],
    this.catalogItems = const [],
    this.defaultCurrency = '',
    this.hasDefaultCurrency = false,
    this.businessTables = const {},
    this.hasFullSnapshot = false,
    this.attachments = const {},
    this.sourceDatabaseName = '',
    this.sourceStoreId = '',
  });

  final List<InvoiceDoc> docs;
  final List<CustomerRecord> customers;
  final List<CatalogItemRecord> catalogItems;

  /// العملة الافتراضية المحفوظة في النسخة (فارغة إن لم تُسجل).
  final String defaultCurrency;
  final bool hasDefaultCurrency;
  final Map<String, List<Map<String, Object?>>> businessTables;
  final bool hasFullSnapshot;

  /// مرفقات الملفات (صور المنتجات وتوقيعات العملاء) — مفتاح
  /// `مجلد/اسم` → base64. فارغ في النسخ القديمة (توارث كامل).
  final Map<String, String> attachments;

  /// اسم قاعدة بيانات المتجر المصدر للنسخة (مثل fatoora.db أو fatoora_xxx.db).
  /// فارغة للنسخ القديمة التي لم تسجّل هذا الحقل.
  final String sourceDatabaseName;

  /// معرّف المتجر المصدر للنسخة. فارغ للنسخ القديمة.
  final String sourceStoreId;

  /// هل النسخة من متجر مختلف عن المتجر النشط حالياً؟
  /// يُستخدم لتنبيه المستخدم قبل الاستعادة لمنع خلط البيانات.
  bool get isFromDifferentStore {
    if (sourceStoreId.isEmpty) return false; // نسخة قديمة — لا نعرف المصدر.
    return sourceStoreId != DbHelper.activeStoreId;
  }
}

/// نتيجة استعادة قابلة للعرض في الواجهة دون إعادة تحليل الملف.
class BackupRestoreResult {
  const BackupRestoreResult({
    required this.documentCount,
    this.defaultCurrency,
    this.safetyCopyPath,
  });

  final int documentCount;
  final String? defaultCurrency;

  /// مسار نسخة أمان من البيانات السابقة حُفظت قبل الاستبدال (أو null).
  final String? safetyCopyPath;
}

/// تصدير واستعادة نسخة احتياطية كاملة من البيانات (JSON)
/// وتصدير قائمة المستندات كملف CSV يفتح في Excel.
///
/// صيغة الإصدار 5 تحفظ جميع جداول الأعمال وبياناتها الخام ومعرّفاتها؛
/// يبقى القارئ متوافقاً مع النسخ القديمة 2–4 ذات التغطية الجزئية.
class BackupService {
  BackupService._();

  /// إصدار صيغة النسخة الاحتياطية الحالية.
  static const int schemaVersion = 5;
  static const int _legacySchemaVersion = 4;

  static String _stamp() =>
      DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());

  // ---------- JSON ----------

  /// بناء محتوى النسخة الاحتياطية (دالة نقية قابلة للاختبار).
  /// المعاملات الإضافية اختيارية حفاظاً على توافق الاستدعاءات القديمة.
  static Map<String, Object?> buildJson(
    List<InvoiceDoc> docs, {
    List<CustomerRecord> customers = const [],
    List<CatalogItemRecord> catalogItems = const [],
    String defaultCurrency = '',
  }) => {
    'app': 'fatoora',
    // يُبقي مساعد إنشاء JSON المبني على النماذج بصيغة توافقية قديمة؛
    // التصدير الفعلي يستخدم buildFullBackupJson ولقطة SQLite كاملة.
    'schema_version': _legacySchemaVersion,
    'exported_at': nowIso(),
    'invoices': [for (final d in docs) _docJson(d)],
    if (customers.isNotEmpty)
      'customers': [for (final c in customers) _customerJson(c)],
    if (catalogItems.isNotEmpty)
      'catalog_items': [for (final c in catalogItems) _catalogJson(c)],
    if (defaultCurrency.isNotEmpty)
      'settings': {'default_currency': defaultCurrency},
  };

  /// بناء صيغة النسخة الكاملة من لقطة SQLite متسقة.
  static Map<String, Object?> buildFullBackupJson(
    Map<String, List<Map<String, Object?>>> businessTables, {
    required String defaultCurrency,
    Map<String, String> attachments = const {},
  }) {
    if (businessTables.length != DbHelper.backupTableNames.length ||
        DbHelper.backupTableNames.any(
          (table) => !businessTables.containsKey(table),
        )) {
      throw ArgumentError('لقطة قاعدة البيانات لا تحتوي جميع جداول الأعمال');
    }
    return {
      'app': 'fatoora',
      'schema_version': schemaVersion,
      'database_version': kDbVersion,
      // اسم قاعدة بيانات المتجر النشط — يُستخدم عند الاستعادة للتأكد من
      // استعادة النسخة في المتجر الصحيح ومنع خلط بيانات المتاجر.
      'database_name': DbHelper.activeStoreDatabaseName,
      'store_id': DbHelper.activeStoreId,
      'exported_at': nowIso(),
      'business_tables': {
        for (final table in DbHelper.backupTableNames)
          table: [
            for (final row in businessTables[table]!)
              Map<String, Object?>.from(row),
          ],
      },
      // مرفقات الملفات (صور وتوقيعات) — مفتاح اختياري؛ القارئ القديم
      // يتجاهله والقارئ الجديد يستعيده، وصفر مرفقات لا يضيف شيئاً.
      if (attachments.isNotEmpty) 'attachments': attachments,
      'settings': {'default_currency': defaultCurrency},
    };
  }

  static Map<String, Object?> _docJson(InvoiceDoc d) => {
    'doc_number': d.docNumber,
    'doc_type': d.docType.name,
    'date_iso': d.dateIso,
    'client_name': d.clientName,
    'currency': d.currency,
    'notes': d.notes,
    'paid_amount': d.paidAmount,
    'vat_rate': d.vatRate,
    'discount': d.discount,
    'ref_number': d.refNumber,
    'is_draft': d.isDraft ? 1 : 0,
    'created_at': d.createdAtIso ?? nowIso(),
    'updated_at': d.updatedAtIso ?? nowIso(),
    'items': [
      for (var i = 0; i < d.items.length; i++) _itemJson(d.items[i], i),
    ],
    if (d.payments.isNotEmpty)
      'payments': [for (final p in d.payments) p.toJson()],
  };

  static Map<String, Object?> _itemJson(InvoiceItem e, int index) => {
    'order_index': index,
    'code': e.code,
    'reference': e.reference,
    'type': e.type,
    'quantity': e.quantity,
    'unit_price': e.unitPrice,
    'notes': e.notes,
  };

  static Map<String, Object?> _customerJson(CustomerRecord c) => {
    'name': c.name,
    'phone': c.phone,
    'address': c.address,
    'note': c.note,
    'created_at': c.createdAtIso ?? nowIso(),
    'updated_at': c.updatedAtIso ?? nowIso(),
  };

  static Map<String, Object?> _catalogJson(CatalogItemRecord c) => {
    'key': c.key,
    'name': c.name,
    'code': c.code,
    'unit': c.unit,
    'default_price': c.defaultPrice,
    'note': c.note,
    'created_at': c.createdAtIso ?? nowIso(),
    'updated_at': c.updatedAtIso ?? nowIso(),
  };

  /// تحليل نص نسخة احتياطية وإرجاع قائمة المستندات (توافق قديم).
  /// يرمي [FormatException] عند وجود بيانات غير صالحة.
  static List<InvoiceDoc> parseJson(String raw) => parseBackup(raw).docs;

  /// تحليل نص نسخة احتياطية كامل: مستندات + دفعات + سجلات + إعدادات.
  static BackupData parseBackup(String raw) {
    final Object? data;
    try {
      data = jsonDecode(raw);
    } catch (_) {
      throw const FormatException('ملف النسخة الاحتياطية غير صالح.');
    }
    final root = _objectMap(data, 'الملف');
    if (root['app'] != 'fatoora') {
      throw const FormatException(
        'الملف ليس نسخة احتياطية معروفة لتطبيق فاتورة.',
      );
    }
    final version = root['schema_version'];
    if (version is! int || version < 2 || version > schemaVersion) {
      throw const FormatException('إصدار النسخة الاحتياطية غير مدعوم.');
    }
    if (version == schemaVersion) return _parseFullBackup(root);
    final list = root['invoices'];
    if (list is! List) {
      throw const FormatException('الملف لا يحتوي على قائمة مستندات صالحة.');
    }
    final docs = <InvoiceDoc>[];
    for (var docIndex = 0; docIndex < list.length; docIndex++) {
      final e = _objectMap(list[docIndex], 'المستند رقم ${docIndex + 1}');
      final docNumber = _requiredText(e, 'doc_number', 'رقم المستند');
      final docTypeValue = _requiredText(e, 'doc_type', 'نوع المستند');
      if (!const {
        'invoice',
        'inventory',
        'quotation',
        'creditNote',
        'debitNote',
      }.contains(docTypeValue)) {
        throw FormatException('نوع المستند غير معروف في $docNumber.');
      }
      final dateIso = _requiredText(e, 'date_iso', 'تاريخ المستند');
      if (DateTime.tryParse(dateIso) == null) {
        throw FormatException('تاريخ المستند غير صالح في $docNumber.');
      }
      final items = <InvoiceItem>[];
      final itemsRaw = e['items'];
      if (itemsRaw != null && itemsRaw is! List) {
        throw FormatException('قائمة الأصناف غير صالحة في $docNumber.');
      }
      if (itemsRaw is List) {
        for (var itemIndex = 0; itemIndex < itemsRaw.length; itemIndex++) {
          final ir = _objectMap(
            itemsRaw[itemIndex],
            'الصنف رقم ${itemIndex + 1} في $docNumber',
          );
          items.add(
            InvoiceItem(
              id: InvoiceItem.newId(),
              code: _optionalText(ir, 'code', 'كود الصنف'),
              reference: _optionalText(ir, 'reference', 'مرجع الصنف'),
              type: _optionalText(ir, 'type', 'وصف الصنف'),
              quantity: _optionalNumber(ir, 'quantity', 'الكمية'),
              unitPrice: _optionalNumber(ir, 'unit_price', 'سعر الوحدة'),
              notes: _optionalText(ir, 'notes', 'ملاحظات الصنف'),
            ),
          );
        }
      }
      final payments = <PaymentRecord>[];
      final paymentsRaw = e['payments'];
      if (paymentsRaw != null && paymentsRaw is! List) {
        throw FormatException('قائمة الدفعات غير صالحة في $docNumber.');
      }
      if (paymentsRaw is List) {
        for (var i = 0; i < paymentsRaw.length; i++) {
          final pr = _objectMap(
            paymentsRaw[i],
            'الدفعة رقم ${i + 1} في $docNumber',
          );
          final amount = _number(pr, 'amount', 'مبلغ الدفعة');
          final payDate = _optionalDateText(pr, 'date_iso');
          if (payDate == null) {
            throw FormatException('تاريخ دفعة غير صالح في $docNumber.');
          }
          payments.add(
            PaymentRecord(
              amount: amount,
              dateIso: payDate,
              method: PaymentMethodX.fromName(
                _optionalText(pr, 'method', 'طريقة السداد'),
              ),
              note: _optionalText(pr, 'note', 'ملاحظة الدفعة'),
              createdAtIso: _optionalDateText(pr, 'created_at'),
            ),
          );
        }
      }
      final doc = InvoiceDoc(
        docNumber: docNumber,
        docType: parseDocType(docTypeValue),
        dateIso: dateIso,
        clientName: _optionalText(e, 'client_name', 'اسم العميل'),
        currency: _optionalText(e, 'currency', 'العملة'),
        notes: _optionalText(e, 'notes', 'الملاحظات'),
        paidAmount: _number(e, 'paid_amount', 'المبلغ المدفوع'),
        vatRate: _number(
          e,
          'vat_rate',
          'نسبة الضريبة',
        ).clamp(0, 100).toDouble(),
        discount: _number(e, 'discount', 'الخصم'),
        refNumber: _optionalText(e, 'ref_number', 'الفاتورة المرجعية'),
        isDraft: _number(e, 'is_draft', 'المسودة') == 1,
        createdAtIso: _optionalDateText(e, 'created_at'),
        updatedAtIso: _optionalDateText(e, 'updated_at'),
        items: items,
        payments: payments,
      );
      if (!doc.totalAmount.isFinite ||
          !doc.grandTotal.isFinite ||
          !doc.remaining.isFinite) {
        throw FormatException(
          'المبالغ تتجاوز النطاق الرقمي المدعوم في $docNumber.',
        );
      }
      docs.add(doc);
    }

    // سجل العملاء (اختياري — نسخ 4 وما بعدها).
    final customers = <CustomerRecord>[];
    final customersRaw = root['customers'];
    if (customersRaw != null && customersRaw is! List) {
      throw const FormatException('قائمة العملاء غير صالحة.');
    }
    if (customersRaw is List) {
      for (var i = 0; i < customersRaw.length; i++) {
        final cr = _objectMap(customersRaw[i], 'العميل رقم ${i + 1}');
        final name = _optionalText(cr, 'name', 'اسم العميل');
        if (name.trim().isEmpty) continue;
        customers.add(
          CustomerRecord(
            name: name,
            phone: _optionalText(cr, 'phone', 'هاتف العميل'),
            address: _optionalText(cr, 'address', 'عنوان العميل'),
            note: _optionalText(cr, 'note', 'ملاحظة العميل'),
            createdAtIso: _optionalDateText(cr, 'created_at'),
            updatedAtIso: _optionalDateText(cr, 'updated_at'),
          ),
        );
      }
    }

    // كتالوج الأصناف (اختياري).
    final catalog = <CatalogItemRecord>[];
    final catalogRaw = root['catalog_items'];
    if (catalogRaw != null && catalogRaw is! List) {
      throw const FormatException('قائمة كتالوج الأصناف غير صالحة.');
    }
    if (catalogRaw is List) {
      for (var i = 0; i < catalogRaw.length; i++) {
        final cr = _objectMap(catalogRaw[i], 'صنف الكتالوج رقم ${i + 1}');
        final name = _optionalText(cr, 'name', 'اسم الصنف');
        if (name.trim().isEmpty) continue;
        catalog.add(
          CatalogItemRecord(
            key: _optionalText(cr, 'key', 'مفتاح الصنف').isEmpty
                ? 't:$name'
                : _optionalText(cr, 'key', 'مفتاح الصنف'),
            name: name,
            code: _optionalText(cr, 'code', 'كود الصنف'),
            unit: _optionalText(cr, 'unit', 'وحدة الصنف'),
            defaultPrice: _optionalNumber(
              cr,
              'default_price',
              'السعر الافتراضي',
            ),
            note: _optionalText(cr, 'note', 'ملاحظة الصنف'),
            createdAtIso: _optionalDateText(cr, 'created_at'),
            updatedAtIso: _optionalDateText(cr, 'updated_at'),
          ),
        );
      }
    }

    // العملة الافتراضية (اختيارية).
    var defaultCurrency = '';
    final settingsRaw = root['settings'];
    if (settingsRaw != null && settingsRaw is! Map) {
      throw const FormatException('إعدادات النسخة غير صالحة.');
    }
    if (settingsRaw is Map) {
      final s = _objectMap(settingsRaw, 'الإعدادات');
      defaultCurrency = _optionalText(
        s,
        'default_currency',
        'العملة الافتراضية',
      );
    }

    return BackupData(
      docs: docs,
      customers: customers,
      catalogItems: catalog,
      defaultCurrency: defaultCurrency,
      hasDefaultCurrency:
          settingsRaw is Map && settingsRaw.containsKey('default_currency'),
    );
  }

  /// أعمدة الجداول التي أُضيفت عبر ترحيلات قاعدة البيانات (v2→v29) مع
  /// قيمها الافتراضية. تُستخدم لتعبئة أي عمود مفقود في النسخ القديمة عند
  /// استعادتها على إصدار أحدث، فيبقى فحص صحة الأعمدة صارماً (يكشف الملفات
  /// الفاسدة) بينما تُقبل النسخ من إصدارات أقدم بسلاسة.
  ///
  /// القيم تطابق تماماً ما تستخدمه جمل `ALTER TABLE … ADD COLUMN` في
  /// [migrations.dart] و [db_helper.dart]، بما فيها الأعمدة الاختيارية
  /// (NULL). لا تُضاف أعمدة الجداول المنشأة حديثاً هنا لأنها تكون فارغة
  /// أصلاً في النسخ القديمة أو غير موجودة (ويُرفض ملف ناقص الجداول).
  static const Map<String, Map<String, Object?>> _legacyColumnDefaults = {
    // invoices — أعمدة أُضيفت في v2 و v3 و v8 و v13.
    'invoices': {
      'paid_amount': 0.0,
      'vat_rate': 0.0,
      'discount': 0.0,
      'doc_status': '',
      'source_doc_id': null,
      'due_date_iso': null,
      'zatca_uuid': '',
      'zatca_qr': '',
      'zatca_hash': '',
      'zatca_signature': '',
      'zatca_public_key': '',
      'zatca_stamp': '',
      'zatca_xml': '',
      'zatca_stamped_at': '',
      'zatca_report_status': '',
      'zatca_report_at': '',
    },
    // invoice_items — أعمدة أُضيفت في v8.
    'invoice_items': {
      'unit': '',
      'page_no': 0,
      'wholesale_qty': null,
      'wholesale_unit': '',
      'wholesale_price': null,
      'pieces_per_pack': 0.0,
      'retail_price': null,
      'converted_qty': 0.0,
      'cost': null,
    },
    // purchases — أعمدة أُضيفت في v8.
    'purchases': {'doc_number': ''},
    // catalog_items — أعمدة أُضيفت في v7 و v8 و v15 و v16 و v17.
    'catalog_items': {
      'min_stock': 0.0,
      'lead_days': 0,
      'pack_size': 0.0,
      'last_cost': null,
      'barcode': '',
      'avg_cost': null,
      'sale_unit': '',
      'purchase_unit': '',
      'wholesale_price': null,
      'image_path': '',
      'category': '',
      'dozen_price': null,
      'model_number': '',
    },
    // customers — أعمدة أُضيفت في v8.
    'customers': {
      'tax_number': '',
      'preferred_currency': '',
      'credit_days': 0,
      'default_vat': 0.0,
    },
    // expenses — عمود أُضيف في v14.
    'expenses': {'cost_center_id': null},
    // journal — أعمدة أُضيفت في v9.
    'journal': {'entry_group': '', 'cost_center_id': null},
    // daily_reports — عمود أُضيف في v29؛ نسخ v28 تستخدم توقيت الجهاز.
    'daily_reports': {'timezone_id': 'system'},
  };

  /// تعبئة الأعمدة المفقودة في صفوف جدول ما بقيمها الافتراضية التراثية.
  /// لا تُمسّ أي عمود موجود؛ تضيف فقط ما ينقص ليتطابق الصف مع مخطط v17.
  static Map<String, Object?> _backfillRow(
    String table,
    Map<String, Object?> row,
  ) {
    final defaults = _legacyColumnDefaults[table];
    if (defaults == null || defaults.isEmpty) return row;
    final copy = Map<String, Object?>.from(row);
    for (final entry in defaults.entries) {
      if (!copy.containsKey(entry.key)) {
        copy[entry.key] = entry.value;
      }
    }
    return copy;
  }

  /// الجداول التي أُضيفت على مخطط النسخ الاحتياطي بعد إصدار معيّن. يُسمح
  /// بغيابها فقط في النسخ التي `database_version` لها أقل من إصدار الإضافة
  /// — فلا بيانات قديمة لها أصلاً. أي جدول أساسي (أقدم من إصدار النسخة)
  /// يجب أن يكون موجوداً وإلا رُفضت النسخة (تفادياً لمسح البيانات الحية
  /// عند استعادة نسخة مبتورة).
  static const Map<int, List<String>> _tablesIntroducedAt = {
    18: ['loyalty_accounts', 'loyalty_transactions', 'coupons', 'installments'],
    23: ['receipt_vouchers'],
    24: ['payment_vouchers'],
    26: ['scans'],
    27: ['debts', 'debt_payments'],
    28: ['daily_reports'],
  };

  /// الجداول المسموح بغيابها في نسخة بإصدار `dbVersion` (أُضيفت بعده).
  static Set<String> _tablesOptionalForVersion(int dbVersion) {
    final optional = <String>{};
    for (final entry in _tablesIntroducedAt.entries) {
      if (entry.key > dbVersion) {
        optional.addAll(entry.value);
      }
    }
    return optional;
  }

  static BackupData _parseFullBackup(Map<String, Object?> root) {
    // إصدار قاعدة البيانات إلزامي ورقمي — نرفض المفقود وغير الرقمي.
    final dbVersion = root['database_version'];
    if (dbVersion is! int) {
      throw const FormatException(
        'إصدار قاعدة البيانات مفقود أو غير رقمي في النسخة الاحتياطية.',
      );
    }
    if (dbVersion < 1) {
      throw const FormatException(
        'إصدار قاعدة بيانات غير صالح في النسخة الاحتياطية.',
      );
    }
    if (dbVersion > kDbVersion) {
      throw const FormatException(
        'نسخة احتياطية من إصدار أحدث من التطبيق — لا يمكن استعادتها هنا.',
      );
    }
    final rawTables = root['business_tables'];
    if (rawTables is! Map || rawTables.keys.any((key) => key is! String)) {
      throw const FormatException('جداول الأعمال غير موجودة أو غير صالحة.');
    }
    final rawTableMap = Map<String, Object?>.from(rawTables);
    // الجداول الزانية (غير المعروفة) تُرفض فتبقى صحة الملف صارمة.
    if (rawTableMap.keys.any(
      (key) => !DbHelper.backupTableNames.contains(key),
    )) {
      throw const FormatException('النسخة تحتوي جداول أعمال غير معروفة.');
    }
    // الجداول الأساسية (أقدم من إصدار النسخة) يجب أن تكون كلها موجودة؛
    // يُسمح بغياب الجداول التي أُضيفت بعد `dbVersion` فقط.
    final optional = _tablesOptionalForVersion(dbVersion);
    final missingRequired = DbHelper.backupTableNames.where(
      (t) => !rawTableMap.containsKey(t) && !optional.contains(t),
    );
    if (missingRequired.isNotEmpty) {
      throw FormatException(
        'النسخة تفتقد جداول أعمال إلزامية: ${missingRequired.join('، ')}.',
      );
    }
    final tableMap = <String, Object?>{
      for (final t in DbHelper.backupTableNames)
        t: rawTableMap[t] ?? const <Object?>[],
    };
    final tables = <String, List<Map<String, Object?>>>{};
    for (final table in DbHelper.backupTableNames) {
      final rawRows = tableMap[table];
      if (rawRows is! List) {
        throw FormatException('قائمة السجلات غير صالحة في جدول $table.');
      }
      tables[table] = [
        for (var i = 0; i < rawRows.length; i++)
          _backfillRow(
            table,
            _objectMap(rawRows[i], 'السجل رقم ${i + 1} في $table'),
          ),
      ];
    }

    final settingsRaw = root['settings'];
    if (settingsRaw is! Map) {
      throw const FormatException('إعدادات النسخة الكاملة غير موجودة.');
    }
    final settings = _objectMap(settingsRaw, 'الإعدادات');
    if (!settings.containsKey('default_currency') ||
        settings['default_currency'] is! String) {
      throw const FormatException('العملة الافتراضية غير صالحة في النسخة.');
    }
    final defaultCurrency = _optionalText(
      settings,
      'default_currency',
      'العملة الافتراضية',
    );
    final docs = <InvoiceDoc>[];
    final itemsByInvoice = <int, List<InvoiceItem>>{};
    final orderedItems = [...tables['invoice_items']!]
      ..sort((left, right) {
        final leftInvoice = (left['invoice_id'] as num?)?.toInt() ?? 0;
        final rightInvoice = (right['invoice_id'] as num?)?.toInt() ?? 0;
        final invoiceOrder = leftInvoice.compareTo(rightInvoice);
        if (invoiceOrder != 0) return invoiceOrder;
        final leftOrder = (left['order_index'] as num?)?.toInt() ?? 0;
        final rightOrder = (right['order_index'] as num?)?.toInt() ?? 0;
        return leftOrder.compareTo(rightOrder);
      });
    for (final row in orderedItems) {
      final invoiceId = row['invoice_id'];
      if (invoiceId is int) {
        itemsByInvoice
            .putIfAbsent(invoiceId, () => [])
            .add(InvoiceItem.fromMap(row));
      }
    }
    for (final row in tables['invoices']!) {
      final id = row['id'];
      if (id is! int) {
        throw const FormatException('معرّف مستند غير صالح في النسخة.');
      }
      final type = row['doc_type'];
      if (type is! String ||
          !const {
            'invoice',
            'inventory',
            'quotation',
            'creditNote',
            'debitNote',
          }.contains(type)) {
        throw const FormatException('نوع مستند غير معروف في النسخة.');
      }
      final date = row['date_iso'];
      if (date is! String || DateTime.tryParse(date) == null) {
        throw const FormatException('تاريخ مستند غير صالح في النسخة.');
      }
      final doc = InvoiceDoc.fromMap(
        row,
        itemsByInvoice[id] ?? const <InvoiceItem>[],
      );
      doc.payments.addAll(
        tables['payments']!
            .where((payment) => payment['invoice_id'] == id)
            .map(PaymentRecord.fromMap),
      );
      docs.add(doc);
    }
    final customers = tables['customers']!
        .map(CustomerRecord.fromMap)
        .toList(growable: false);
    final catalogItems = tables['catalog_items']!
        .map(CatalogItemRecord.fromMap)
        .toList(growable: false);
    // المرفقات اختيارية (نسخ قديمة بلا مفتاح) — غير صالح يُتجاهل بهدوء
    // بدل فشل استعادة بيانات سليمة بسبب ملفات صور.
    final attachments = <String, String>{};
    final rawAttachments = root['attachments'];
    if (rawAttachments is Map) {
      for (final entry in rawAttachments.entries) {
        if (entry.key is String &&
            entry.value is String &&
            BackupAttachmentsCollector.isValidKey(entry.key as String)) {
          attachments[entry.key as String] = entry.value as String;
        }
      }
    }
    return BackupData(
      docs: docs,
      customers: customers,
      catalogItems: catalogItems,
      defaultCurrency: defaultCurrency,
      hasDefaultCurrency: settings.containsKey('default_currency'),
      businessTables: tables,
      hasFullSnapshot: true,
      attachments: attachments,
      sourceDatabaseName: '${root['database_name'] ?? ''}',
      sourceStoreId: '${root['store_id'] ?? ''}',
    );
  }

  static Map<String, Object?> _objectMap(Object? value, String field) {
    if (value is! Map || value.keys.any((key) => key is! String)) {
      throw FormatException('$field غير صالح في ملف النسخة الاحتياطية.');
    }
    return Map<String, Object?>.from(value);
  }

  static String _requiredText(
    Map<String, Object?> map,
    String key,
    String label,
  ) {
    final value = map[key];
    if (value is! String || value.trim().isEmpty) {
      throw FormatException('$label مفقود أو غير صالح في النسخة الاحتياطية.');
    }
    return value;
  }

  static String _optionalText(
    Map<String, Object?> map,
    String key,
    String label,
  ) {
    final value = map[key];
    if (value == null) return '';
    if (value is! String) {
      throw FormatException('$label غير صالح في النسخة الاحتياطية.');
    }
    return value;
  }

  static String? _optionalDateText(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value == null) return null;
    if (value is! String || DateTime.tryParse(value) == null) {
      throw const FormatException('تاريخ الإنشاء أو التعديل غير صالح.');
    }
    return value;
  }

  static double _number(
    Map<String, Object?> map,
    String key,
    String label, {
    double fallback = 0,
  }) {
    final value = map[key];
    if (value == null) return fallback;
    if (value is! num || !value.toDouble().isFinite) {
      throw FormatException('$label غير صالح في النسخة الاحتياطية.');
    }
    return value.toDouble();
  }

  static double? _optionalNumber(
    Map<String, Object?> map,
    String key,
    String label,
  ) {
    if (map[key] == null) return null;
    return _number(map, key, label);
  }

  /// مرفقات تُركت في آخر تصدير (مفتاح ← سبب): تجاوز الحد أو ملف مفقود.
  /// تُعرض للمستخدم حتى لا يظن أن النسخة تحمل كل الصور.
  static Map<String, String> lastSkippedAttachments = const {};

  /// تصدير نسخة JSON كاملة من جداول قاعدة البيانات وإعداد العملة.
  static Future<String> exportJson({
    String defaultCurrency = '',
    DbHelper? db,
  }) async {
    final tables = await (db ?? DbHelper.instance).readBackupSnapshot();
    // جمع مرفقات الملفات (صور المنتجات وتوقيعات العملاء) ضمن حدود
    // الحجم — الجمع لا يفشل التصدير أبداً (أي خطأ = نسخة بلا مرفقات).
    Map<String, String> attachments = const {};
    try {
      final bundle = await BackupAttachmentsCollector.collect(tables);
      attachments = bundle.files;
      lastSkippedAttachments = Map.of(bundle.skipped);
    } catch (_) {
      attachments = const {};
      lastSkippedAttachments = const {};
    }
    final enc = const JsonEncoder.withIndent('  ').convert(
      buildFullBackupJson(
        tables,
        defaultCurrency: defaultCurrency,
        attachments: attachments,
      ),
    );
    final bytes = Uint8List.fromList(utf8.encode(enc));
    final name = 'fatoora_backup_${_stamp()}.json';
    return FileService.saveBytes(bytes, name, folder: 'Fatoora_Backup');
  }

  /// استعادة نسخة JSON. تُحلل وتُفحص كاملة قبل استبدال أي سجل.
  static Future<BackupRestoreResult> importFromJson(
    String path, {
    DbHelper? db,
    bool safetyCopy = false,
    String safetyCurrency = '',
  }) async {
    final raw = await File(path).readAsString();
    final data = parseBackup(raw);
    final target = db ?? DbHelper.instance;
    // الاستعادة تستبدل كل البيانات الحالية؛ نحفظ نسخة منها أولاً ليُمكن
    // الرجوع إن كان الملف المختار خاطئاً. فشل النسخة لا يمنع الاستعادة
    // (المستخدم أكّد الاستبدال) لكنه يُبلَّغ به عبر safetyCopyPath == null.
    String? safetyPath;
    if (safetyCopy) {
      try {
        safetyPath = await exportJson(
          defaultCurrency: safetyCurrency,
          db: target,
        );
      } catch (_) {
        safetyPath = null;
      }
    }
    final count = data.hasFullSnapshot
        ? await target.replaceAllBackupTables(data.businessTables)
        : await target.replaceAllInvoices(
            data.docs,
            customers: data.customers,
            catalogItems: data.catalogItems,
          );
    // استعادة مرفقات الملفات بعد اكتمال الجداول — فشل أي ملف لا يفشل
    // الاستعادة (البيانات أولاً)، والصور تُستكمل حيث أمكن.
    if (data.attachments.isNotEmpty) {
      try {
        await BackupAttachmentsRestorer.restore(data.attachments);
      } catch (_) {
        // أمان تام — ملفات الصور لا تُفشل استعادة البيانات.
      }
    }
    return BackupRestoreResult(
      documentCount: count,
      defaultCurrency: data.hasDefaultCurrency ? data.defaultCurrency : null,
      safetyCopyPath: safetyPath,
    );
  }

  // ---------- CSV ----------

  static const List<String> csvHeaders = [
    'رقم المستند',
    'النوع',
    'التاريخ',
    'اسم العميل / المورد',
    'العملة',
    'عدد الأصناف',
    'إجمالي القطع',
    'المجموع قبل الخصم',
    'الخصم',
    'الضريبة',
    'الإجمالي النهائي',
    'المدفوع',
    'المتبقي',
    'حالة السداد',
    'عدد الدفعات',
    'الملاحظات',
  ];

  /// بناء محتوى CSV (دالة نقية قابلة للاختبار).
  /// الحقول النصية مقتبسة للتوافق مع Excel، والأرقام خام بدون اقتباس
  /// ولا فواصل آلاف حتى يقرأها Excel كأرقام قابلة للجمع.
  static String buildCsv(List<InvoiceDoc> docs) {
    final sb = StringBuffer()..writeln(csvHeaders.map(_cell).join(','));
    for (final d in docs) {
      final cells = [
        _cell(d.docNumber),
        _cell(d.docType.label),
        _cell(fmtDate(d.dateIso)),
        _cell(d.clientName),
        _cell(d.currency),
        '${d.itemsCount}',
        plainNum(d.totalQuantity),
        plainNum(d.totalAmount),
        plainNum(d.discountAmount),
        plainNum(d.vatAmount),
        plainNum(d.grandTotal),
        plainNum(d.paidAmount),
        plainNum(d.remaining),
        _cell(d.paymentStatus.label),
        '${d.payments.length}',
        _cell(d.notes.replaceAll('\n', ' ').replaceAll('\r', ' ')),
      ];
      sb.writeln(cells.join(','));
    }
    return sb.toString();
  }

  static final RegExp _spreadsheetFormulaPrefix = RegExp(
    r'^[\s\uFEFF]*[=+\-@]',
  );

  static String _cell(String v) {
    // Quoting alone does not stop spreadsheet applications evaluating formulas.
    final safe = _spreadsheetFormulaPrefix.hasMatch(v) ? "'$v" : v;
    return '"${safe.replaceAll('"', '""')}"';
  }

  /// تصدير ملف CSV (بترميز UTF-8 مع BOM لدعم العربية في Excel)
  /// وإرجاع مسار الملف المحفوظ.
  static Future<String> exportCsv(List<InvoiceDoc> docs) async {
    final bytes = Uint8List.fromList(utf8.encode('\uFEFF${buildCsv(docs)}'));
    final name = 'fatoora_docs_${_stamp()}.csv';
    return FileService.saveBytes(bytes, name, folder: 'Fatoora_CSV');
  }

  /// تصدير نسخة احتياطية مشفرة AES-256-GCM (تحتاج كلمة مرور للاستعادة).
  ///
  /// الملف الناتج بصيغة FTRENC1 — لا يُفتح دون كلمة المرور، وحتى لو
  /// تسرب الملف تبقى البيانات غير قابلة للقراءة (شهادة سلامة مدمجة).
  static Future<String> exportEncrypted({
    required String password,
    String defaultCurrency = '',
    DbHelper? db,
  }) async {
    if (password.trim().length < 6) {
      throw ArgumentError('كلمة المرور يجب أن تكون 6 أحرف على الأقل');
    }
    final tables = await (db ?? DbHelper.instance).readBackupSnapshot();
    Map<String, String> attachments = const {};
    try {
      final bundle = await BackupAttachmentsCollector.collect(tables);
      attachments = bundle.files;
      lastSkippedAttachments = Map.of(bundle.skipped);
    } catch (_) {
      attachments = const {};
      lastSkippedAttachments = const {};
    }
    final enc = const JsonEncoder.withIndent('  ').convert(
      buildFullBackupJson(
        tables,
        defaultCurrency: defaultCurrency,
        attachments: attachments,
      ),
    );
    final encrypted = await CryptoService.encryptText(enc, password);
    final name = 'fatoora_backup_${_stamp()}.ftrenc';
    return FileService.saveBackupBytes(encrypted, name);
  }

  /// استعادة نسخة مشفرة (تفشل بأمان عند كلمة مرور خاطئة أو ملف تالف).
  static Future<BackupRestoreResult> importEncrypted(
    String path,
    String password, {
    DbHelper? db,
  }) async {
    final data = await File(path).readAsBytes();
    final plain = await CryptoService.decryptBytes(data, password);
    final raw = utf8.decode(plain);
    final parsed = parseBackup(raw);
    final target = db ?? DbHelper.instance;
    final count = parsed.hasFullSnapshot
        ? await target.replaceAllBackupTables(parsed.businessTables)
        : await target.replaceAllInvoices(
            parsed.docs,
            customers: parsed.customers,
            catalogItems: parsed.catalogItems,
          );
    // استعادة المرفقات (صور/توقيعات) — فشل أي ملف لا يفشل الاستعادة.
    if (parsed.attachments.isNotEmpty) {
      try {
        await BackupAttachmentsRestorer.restore(parsed.attachments);
      } catch (_) {
        // أمان تام.
      }
    }
    return BackupRestoreResult(
      documentCount: count,
      defaultCurrency: parsed.hasDefaultCurrency
          ? parsed.defaultCurrency
          : null,
    );
  }

  /// التحقق من كلمة مرور نسخة مشفرة دون استعادتها (للمعاينة).
  static Future<bool> verifyEncrypted(String path, String password) async {
    try {
      final data = await File(path).readAsBytes();
      final plain = await CryptoService.decryptBytes(data, password);
      if (plain.isEmpty) return false;
      parseBackup(utf8.decode(plain));
      return true;
    } catch (_) {
      return false;
    }
  }
}

/// منسّق النسخ الاحتياطي التلقائي (v0.3.5): يقرأ القرار من محرك الجدولة
/// النقي، ينفذ التصدير عبر [BackupService.exportJson] نفسه — لا مسار ثانٍ
/// للبناء — ثم يطبق سياسة الاحتفاظ (حذف الأقدم فوق حد [BackupScheduleEngine.keepCount])
/// ويعيد نتيجة للتسجيل في التفضيلات.
///
/// التشغيل صامت بلا واجهة؛ الفشل لا يوقف التطبيق أبداً ويعود نتيجة ok=false
/// مع رسالة عربية للعرض في الإعدادات.
class AutoBackupCoordinator {
  AutoBackupCoordinator._();

  /// محاولة تشغيل نسخة تلقائية إن كان التكرار مفعلاً وقد ولّى استحقاقه.
  ///
  /// يعيد null عندما: التكرار معطل، أو الاستحقاق لم يولِّ بعد — لا
  /// تصدير ولا مس ملفات في الحالتين.
  static Future<AutoBackupRunResult?> maybeRun({
    required AutoBackupFrequency frequency,
    required String? lastRunIso,
    required String defaultCurrency,
    DbHelper? db,
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    if (!BackupScheduleEngine.isDue(
      frequency: frequency,
      lastRunIso: lastRunIso,
      now: at,
    )) {
      return null;
    }
    return runNow(defaultCurrency: defaultCurrency, db: db, now: at);
  }

  /// تشغيل فوري بغضّ النظر عن الاستحقاق (زر «تشغيل الآن» في الإعدادات).
  static Future<AutoBackupRunResult> runNow({
    required String defaultCurrency,
    DbHelper? db,
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    try {
      final path = await BackupService.exportJson(
        defaultCurrency: defaultCurrency,
        db: db,
      );
      // إعادة تسمية الملف باسم النسخة التلقائية المميز (الختم الزمني محفوظ).
      final renamed = await _renameToAutoName(path, at);
      await _applyRetention();
      return AutoBackupRunResult(ok: true, startedAt: at, path: renamed);
    } catch (_) {
      return AutoBackupRunResult(
        ok: false,
        startedAt: at,
        message: 'تعذر إنشاء النسخة التلقائية',
      );
    }
  }

  /// تطبيق سياسة الاحتفاظ: حذف النسخ التلقائية الأقدم من الحد فقط.
  static Future<void> _applyRetention() async {
    final names = await FileService.listAutoBackupNames();
    final toDelete = BackupScheduleEngine.selectForDeletion(names);
    if (toDelete.isEmpty) return;
    final dir = await FileService.backupFolder();
    for (final name in toDelete) {
      await FileService.deleteFileIfPossible(
        '${dir.path}${Platform.pathSeparator}$name',
      );
    }
  }

  /// نقل ملف النسخة إلى الاسم التلقائي المميز داخل المجلد نفسه.
  static Future<String> _renameToAutoName(String path, DateTime at) async {
    try {
      final src = File(path);
      if (!await src.exists()) return path;
      final target =
          '${src.parent.path}${Platform.pathSeparator}'
          '${BackupScheduleEngine.autoFileName(at)}';
      // rename يعيد Future<File> ويرمي عند الفشل — لا قيمة منطقية له.
      await src.rename(target);
      return target;
    } catch (_) {
      return path; // بقاء الاسم اليدوي أفضل من فقدان النسخة.
    }
  }
}
