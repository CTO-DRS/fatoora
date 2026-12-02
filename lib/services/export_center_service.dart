/// مركز التصدير الشامل (البند 13 — إضافات).
///
/// بناة نقيّة تحوّل بيانات الأعمال (الأصناف والعملاء والمستندات)
/// إلى CSV متوافق مع Excel وJSON — بلا Flutter ولا ملفات: تعيد
/// نصوصاً حتمية، والكتابة والمشاركة في الشاشة. كل القيم عبر
/// `CsvGuard` (حماية من حقن الصيغ)، والـ BOM يُضاف عند التحويل
/// بايتات ليعرض Excel العربية مباشرة.
library;

import 'dart:convert';

import '../models/catalog_item.dart';
import '../models/customer.dart';
import '../models/invoice.dart';
import 'file_service.dart';

/// مجموعة التصديرات المتاحة لمركز التصدير.
enum ExportKind { catalog, customers, documents }

extension ExportKindX on ExportKind {
  /// الاسم العربي للعرض.
  String get label => switch (this) {
    ExportKind.catalog => 'الأصناف',
    ExportKind.customers => 'العملاء',
    ExportKind.documents => 'المستندات',
  };

  /// امتدادات الصيغ المدعومة لهذا التصدير.
  List<String> get formats => const ['csv', 'json'];
}

/// BOM الترميز UTF-8 — يضاف لبداية ملفات CSV ليعرض Excel العربية.
const List<int> kUtf8Bom = [0xEF, 0xBB, 0xBF];

/// مركز التصدير — دوال ثابتة بلا حالة، حتمية.
class ExportCenterService {
  ExportCenterService._();

  /// ترويسة أعمدة الأصناف (نفس ترتيب صفوف البيانات).
  static const List<String> catalogHeader = [
    'الاسم',
    'الكود',
    'التصنيف',
    'رقم الموديل',
    'الوحدة',
    'وحدة البيع',
    'السعر',
    'آخر تكلفة',
    'الباركود',
    'حد النقص',
    'ملاحظة',
  ];

  /// ترويسة أعمدة العملاء.
  static const List<String> customersHeader = [
    'الاسم',
    'الهاتف',
    'العنوان',
    'الرقم الضريبي',
    'العملة المفضلة',
    'أيام السماح',
    'الضريبة الافتراضية',
    'ملاحظة',
  ];

  /// بناء CSV أصناف الكتالوج (حتمي بايتاً بايتاً لنفس المدخلات).
  static String catalogCsv(List<CatalogItemRecord> items) {
    final sb = StringBuffer();
    sb.writeln(CsvGuard.row(catalogHeader));
    for (final it in items) {
      sb.writeln(
        CsvGuard.row([
          it.name,
          it.code,
          it.category,
          it.modelNumber,
          it.unit,
          it.saleUnit,
          it.defaultPrice?.toString() ?? '',
          it.lastCost?.toString() ?? '',
          it.barcode,
          it.minStock == 0 ? '' : it.minStock.toString(),
          it.note,
        ]),
      );
    }
    return sb.toString().trimRight();
  }

  /// بناء CSV العملاء.
  static String customersCsv(List<CustomerRecord> customers) {
    final sb = StringBuffer();
    sb.writeln(CsvGuard.row(customersHeader));
    for (final c in customers) {
      sb.writeln(
        CsvGuard.row([
          c.name,
          c.phone,
          c.address,
          c.taxNumber,
          c.preferredCurrency,
          c.creditDays == 0 ? '' : c.creditDays.toString(),
          c.defaultVat == 0 ? '' : c.defaultVat.toString(),
          c.note,
        ]),
      );
    }
    return sb.toString().trimRight();
  }

  /// بناء JSON أصناف — دورة كاملة مع النموذج (قابل لإعادة الاستيراد).
  static String catalogJson(List<CatalogItemRecord> items) =>
      const JsonEncoder.withIndent('  ').convert({
        'schema': 'fatoora_catalog_export_v1',
        'count': items.length,
        'items': [for (final it in items) it.toMap(nowIso: it.updatedAtIso ?? '')],
      });

  /// بناء JSON عملاء.
  static String customersJson(List<CustomerRecord> customers) =>
      const JsonEncoder.withIndent('  ').convert({
        'schema': 'fatoora_customers_export_v1',
        'count': customers.length,
        'customers': [for (final c in customers) c.toMap(nowIso: c.updatedAtIso ?? '')],
      });

  /// بناء JSON مستندات كامل (رأس + أصناف + دفعات).
  static String documentsJson(List<InvoiceDoc> docs) =>
      const JsonEncoder.withIndent('  ').convert({
        'schema': 'fatoora_documents_export_v1',
        'count': docs.length,
        'documents': [
          for (final d in docs)
            {
              ...d.toMap(nowIso: d.updatedAtIso ?? ''),
              'items': [
                for (var i = 0; i < d.items.length; i++)
                  d.items[i].toMap(invoiceId: d.id ?? 0, orderIndex: i),
              ],
              'payments': [
                for (final p in d.payments) p.toMap(invoiceId: d.id ?? 0),
              ],
            },
        ],
      });

  /// اسم ملف مقترح: fatoora_<النوع>_<التاريخ>_<الساعة واللحظة>.<الصيغة> —
  /// اللحظة (دقيقة + ميلي ثانية) تمنع تصادم أسماء تصديرات اليوم نفسه
  /// فلا يُستبدل ملف سابق بالخطأ.
  static String fileName(ExportKind kind, String format, DateTime now) {
    final date =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    final time =
        '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}'
        '${now.millisecond.toString().padLeft(3, '0')}';
    return 'fatoora_${kind.name}_${date}_$time.$format';
  }

  /// تحويل نص التصدير إلى بايتات جاهزة للحفظ: UTF-8 + BOM للـ CSV
  /// (ليعرض Excel العربية مباشرة)، وUTF-8 خالص للـ JSON.
  static List<int> toBytes(String content, String format) {
    final bytes = utf8.encode(content);
    if (format == 'csv') {
      return [...kUtf8Bom, ...bytes];
    }
    return bytes;
  }

  /// قراءة متسامحة: هل النص JSON أصناف لدينا؟ (أساس إعادة الاستيراد).
  static bool isCatalogExportJson(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return false;
      return decoded['schema'] == 'fatoora_catalog_export_v1';
    } catch (_) {
      return false;
    }
  }

  /// استخراج عناصر الأصناف من JSON التصدير — تالف يعود فارغاً.
  static List<CatalogItemRecord> catalogFromJson(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return const [];
      final list = decoded['items'];
      if (list is! List) return const [];
      final out = <CatalogItemRecord>[];
      for (final item in list) {
        if (item is Map<String, dynamic>) {
          try {
            out.add(CatalogItemRecord.fromMap(item));
          } catch (_) {
            // سجل تالف منفرداً — يُتخطى.
          }
        }
      }
      return out;
    } catch (_) {
      return const [];
    }
  }
}
