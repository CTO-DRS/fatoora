/// محرك السجلات (نقي دون Flutter) — الإضافة 2.0.
///
/// يجمع إحصاءات سجل العملاء وكتالوج الأصناف من مستندات المستخدم
/// ويدمجها مع السجلات المحفوظة (هاتف، عنوان، سعر افتراضي...)،
/// فرغاء السجل أو عدم وجوده لا يكسر أي شيء.
library;

import '../models/catalog_item.dart';
import '../models/customer.dart';
import '../models/invoice.dart';
import 'text_utils.dart';

/// إحصاءات عميل كاملة (السجل + أرقامه من المستندات).
class CustomerSummary {
  const CustomerSummary({
    required this.name,
    required this.docsCount,
    required this.totalBilled,
    required this.totalPaid,
    required this.lastActivity,
    required this.currencies,
    this.record,
  });

  /// الاسم المعروض (من السجل إن وُجد وإلا من المستندات).
  final String name;
  final int docsCount;
  final double totalBilled;
  final double totalPaid;
  final DateTime lastActivity;

  /// العملات التي تعامل بها.
  final List<String> currencies;

  /// السجل المحفوظ (هاتف/عنوان/ملاحظة) إن وُجد.
  final CustomerRecord? record;

  double get outstanding =>
      totalBilled > totalPaid ? totalBilled - totalPaid : 0.0;

  double get paymentRate =>
      totalBilled <= 0 ? 1 : (totalPaid / totalBilled).clamp(0, 1);

  bool get hasContact =>
      record != null &&
      (record!.phone.trim().isNotEmpty || record!.address.trim().isNotEmpty);
}

/// إحصاءات صنف كاملة في الكتالوج.
class CatalogSummary {
  const CatalogSummary({
    required this.name,
    required this.code,
    required this.quantity,
    required this.revenue,
    required this.docsCount,
    required this.lastSold,
    this.record,
    this.lastPrice,
  });

  final String name;
  final String code;
  final double quantity;
  final double revenue;
  final int docsCount;
  final DateTime lastSold;
  final CatalogItemRecord? record;

  /// آخر سعر بيع معروف (من السجل أو من التحليل).
  final double? lastPrice;

  double get avgPrice => quantity > 0 ? revenue / quantity : 0;

  int get daysSinceLastSold => DateTime.now().difference(lastSold).inDays;

  /// مسار صورة الصنف إن وُجدت في سجل الكتالوج (نسبي لمجلد صور التطبيق).
  String get imagePath => record?.imagePath ?? '';

  /// تصنيف الصنف إن وُجد في سجل الكتالوج.
  String get category => record?.category ?? '';

  /// رقم الموديل إن وُجد في سجل الكتالوج (يجمع عدة أصناف تحت رقم واحد).
  String get modelNumber => record?.modelNumber ?? '';

  /// هل للصنف رقم موديل محفوظ؟
  bool get hasModelNumber => modelNumber.isNotEmpty;

  /// هل للصنف صورة محفوظة؟
  bool get hasImage => imagePath.isNotEmpty;

  /// سعر الدرزن (12 حبة) إن وُجد في سجل الكتالوج.
  double? get dozenPrice => record?.dozenPrice;

  /// هل للصنف سعر درزن؟
  bool get hasDozenPrice => dozenPrice != null && dozenPrice! > 0;
}

/// المحرك (دوال ثابتة بلا حالة).
class RegistryEngine {
  RegistryEngine._();

  /// ملخصات العملاء مرتبة: الأكبر تعاملاً أولاً.
  /// العملاء في السجل بلا مستندات يظهرون بأرقام صفرية.
  static List<CustomerSummary> customerSummaries(
    List<InvoiceDoc> docs, {
    List<CustomerRecord> records = const [],
    bool includeEmptyRecords = false,
  }) {
    // تجميع من المستندات (فواتير فقط في الأرقام؛ كل الأنواع في النشاط).
    final keyToName = <String, String>{};
    final billed = <String, double>{};
    final paid = <String, double>{};
    final counts = <String, int>{};
    final last = <String, DateTime>{};
    final currencies = <String, Set<String>>{};

    for (final d in docs) {
      final raw = d.clientName.trim();
      if (raw.isEmpty) continue;
      final key = normalizeArabic(raw);
      keyToName[key] ??= raw;
      if (d.docType == DocType.invoice) {
        billed[key] = (billed[key] ?? 0) + d.grandTotal;
        paid[key] = (paid[key] ?? 0) + d.paidAmount;
      }
      counts[key] = (counts[key] ?? 0) + 1;
      final dd = d.date;
      if (last[key] == null || dd.isAfter(last[key]!)) last[key] = dd;
      final cur = d.currency.trim();
      if (cur.isNotEmpty) {
        (currencies[key] ??= <String>{}).add(cur);
      }
    }

    final out = <CustomerSummary>[];
    billed.forEach((key, b) {
      out.add(
        CustomerSummary(
          name: keyToName[key] ?? key,
          docsCount: counts[key] ?? 0,
          totalBilled: b,
          totalPaid: paid[key] ?? 0,
          lastActivity: last[key] ?? DateTime(1970),
          currencies: (currencies[key] ?? <String>{}).toList()..sort(),
          record: _recordFor(records, key),
        ),
      );
    });

    // عملاء في السجل فقط (بيانات تواصل محفوظة بلا مستندات بعد).
    if (includeEmptyRecords) {
      for (final r in records) {
        final key = normalizeArabic(r.name.trim());
        if (billed.containsKey(key)) continue;
        out.add(
          CustomerSummary(
            name: r.name.trim(),
            docsCount: 0,
            totalBilled: 0,
            totalPaid: 0,
            lastActivity:
                DateTime.tryParse(r.updatedAtIso ?? '') ?? DateTime(1970),
            currencies: const [],
            record: r,
          ),
        );
      }
    }

    out.sort((a, b) {
      final byBilled = b.totalBilled.compareTo(a.totalBilled);
      if (byBilled != 0) return byBilled;
      return b.lastActivity.compareTo(a.lastActivity);
    });
    return out;
  }

  /// ملخصات أصناف الكتالوج مرتبة: الأكبر إيراداً أولاً.
  static List<CatalogSummary> catalogSummaries(
    List<InvoiceDoc> docs, {
    List<CatalogItemRecord> records = const [],
  }) {
    final keyToName = <String, String>{};
    final keyToCode = <String, String>{};
    final qty = <String, double>{};
    final revenue = <String, double>{};
    final docsCount = <String, int>{};
    final lastSold = <String, DateTime>{};

    for (final d in docs) {
      if (d.docType == DocType.quotation ||
          d.docType == DocType.creditNote ||
          d.docType == DocType.debitNote) {
        continue;
      }
      // كل صنف يُعد مرة واحدة في المستند الواحد.
      final seenKeys = <String>{};
      for (final e in d.items) {
        if (e.isEmpty) continue;
        final type = e.type.trim();
        final code = e.code.trim();
        if (type.isEmpty && code.isEmpty) continue;
        final key = type.isNotEmpty
            ? 't:${normalizeArabic(type)}'
            : 'c:${code.toLowerCase()}';
        keyToName[key] ??= type.isNotEmpty ? type : code;
        if (code.isNotEmpty) keyToCode[key] ??= code;
        qty[key] = (qty[key] ?? 0) + (e.quantity ?? 0);
        revenue[key] = (revenue[key] ?? 0) + e.lineTotal;
        if (seenKeys.add(key)) {
          docsCount[key] = (docsCount[key] ?? 0) + 1;
        }
        final dd = d.date;
        if (lastSold[key] == null || dd.isAfter(lastSold[key]!)) {
          lastSold[key] = dd;
        }
      }
    }

    final out = <CatalogSummary>[];
    keyToName.forEach((key, name) {
      final rec = _catalogFor(records, key);
      out.add(
        CatalogSummary(
          name: name,
          code: keyToCode[key] ?? rec?.code ?? '',
          quantity: qty[key] ?? 0,
          revenue: revenue[key] ?? 0,
          docsCount: docsCount[key] ?? 0,
          lastSold: lastSold[key] ?? DateTime(1970),
          record: rec,
          lastPrice: rec?.defaultPrice,
        ),
      );
    });
    // أصناف كتالوج محفوظة يدوياً بلا مبيعات بعد.
    for (final r in records) {
      if (keyToName.containsKey(r.key)) continue;
      out.add(
        CatalogSummary(
          name: r.name.trim(),
          code: r.code,
          quantity: 0,
          revenue: 0,
          docsCount: 0,
          lastSold: DateTime(1970),
          record: r,
          lastPrice: r.defaultPrice,
        ),
      );
    }
    out.sort((a, b) => b.revenue.compareTo(a.revenue));
    return out;
  }

  static CustomerRecord? _recordFor(List<CustomerRecord> records, String key) {
    for (final r in records) {
      if (normalizeArabic(r.name.trim()) == key) return r;
    }
    return null;
  }

  static CatalogItemRecord? _catalogFor(
    List<CatalogItemRecord> records,
    String key,
  ) {
    for (final r in records) {
      if (r.key == key) return r;
    }
    return null;
  }
}
