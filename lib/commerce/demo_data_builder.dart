/// باني البيانات التجريبية لوضع التدريب (البند 13 — إضافات).
///
/// نقي بلا Flutter ولا قاعدة بيانات: يبني مجموعة بيانات تدريبية
/// حتمية (نفس المدخلات تعطي نفس النتيجة) — أصناف وعملاء ومستندات
/// بواقعية كافية لتجربة كل الميزات (فواتير مدفوعة وجزئية وآجلة،
/// عرض سعر، إشعار دائن، ضريبة 15%)، كل المستندات بأرقام بادئة
/// T- والملاحظة تحمل «بيانات تدريبية» حتى لا تختلط بالحقيقية.
library;

import '../models/catalog_item.dart';
import '../models/customer.dart';
import '../models/invoice.dart';
import '../models/invoice_item.dart';
import '../models/payment.dart';

/// مواصفة صنف تجريبي.
class DemoItemSpec {
  const DemoItemSpec(
    this.name,
    this.code,
    this.unit,
    this.price, {
    this.category = '',
    this.barcode = '',
    this.minStock = 0,
  });
  final String name;
  final String code;
  final String unit;
  final double price;
  final String category;
  final String barcode;
  final int minStock;
}

/// مواصفة عميل تجريبي.
class DemoCustomerSpec {
  const DemoCustomerSpec(
    this.name, {
    this.phone = '',
    this.creditDays = 0,
    this.note = '',
  });
  final String name;
  final String phone;
  final int creditDays;
  final String note;
}

/// مواصفة مستند تجريبي.
class DemoDocSpec {
  const DemoDocSpec({
    required this.docNumber,
    required this.docType,
    required this.clientName,
    required this.itemIndexes,
    required this.quantities,
    required this.dayOffset,
    this.vatRate = 0,
    this.discount = 0,
    this.paidRatio = 0,
    this.refNumber = '',
  });

  /// فهرس صنف في قائمة المواصفات.
  final List<int> itemIndexes;
  final List<double> quantities;
  final String docNumber;
  final DocType docType;
  final String clientName;
  final int dayOffset;
  final double vatRate;
  final double discount;

  /// نسبة المدفوع من الإجمالي (0 = آجل كامل، 1 = مسدد).
  final double paidRatio;
  final String refNumber;
}

/// المجموعة المبنية جاهزة للبذر.
class DemoDataset {
  const DemoDataset({
    required this.items,
    required this.customers,
    required this.docs,
  });

  final List<CatalogItemRecord> items;
  final List<CustomerRecord> customers;
  final List<InvoiceDoc> docs;
}

/// باني البيانات — دوال ثابتة حتمية.
class DemoDataBuilder {
  DemoDataBuilder._();

  /// معرف المتجر التدريبي الثابت.
  static const String trainingStoreId = 'training';

  /// اسم المتجر التدريبي.
  static const String trainingStoreName = 'متجر التدريب (تجريبي)';

  /// علامة ملاحظات المستندات التجريبية.
  static const String demoNoteMark = 'بيانات تدريبية — تجريبية لا حقيقية';

  /// بادئة أرقام المستندات التجريبية.
  static const String demoDocPrefix = 'T-';

  /// مواصفات الأصناف الثمانية (بقالة وقرطاسية متنوعة بتصنيفات).
  static const List<DemoItemSpec> itemSpecs = [
    DemoItemSpec(
      'أرز بسمتي 5 كجم',
      'D-001',
      'كيس',
      42.50,
      category: 'بقالة',
      barcode: '6280000000001',
      minStock: 5,
    ),
    DemoItemSpec(
      'سكر أبيض 2 كجم',
      'D-002',
      'عبوة',
      12.75,
      category: 'بقالة',
      barcode: '6280000000002',
      minStock: 8,
    ),
    DemoItemSpec(
      'زيت طبخ 1.5 لتر',
      'D-003',
      'عبوة',
      18.00,
      category: 'بقالة',
      barcode: '6280000000003',
      minStock: 6,
    ),
    DemoItemSpec(
      'شاي أخضر 200 جم',
      'D-004',
      'علبة',
      9.50,
      category: 'مشروبات',
      barcode: '6280000000004',
      minStock: 10,
    ),
    DemoItemSpec(
      'مياه شرب 12×330 مل',
      'D-005',
      'كرتون',
      15.00,
      category: 'مشروبات',
      barcode: '6280000000005',
      minStock: 12,
    ),
    DemoItemSpec(
      'حليب طويل الأجل 1 لتر',
      'D-006',
      'علبة',
      6.25,
      category: 'مشروبات',
      barcode: '6280000000006',
      minStock: 15,
    ),
    DemoItemSpec(
      'أقلام جاف أسود',
      'D-007',
      'درزن',
      12.00,
      category: 'قرطاسية',
      barcode: '6280000000007',
      minStock: 4,
    ),
    DemoItemSpec(
      'دفتر 100 ورقة',
      'D-008',
      'حبة',
      4.75,
      category: 'قرطاسية',
      barcode: '6280000000008',
      minStock: 10,
    ),
  ];

  /// مواصفات العملاء الخمسة (آجلون ونقدي بمزيج).
  static const List<DemoCustomerSpec> customerSpecs = [
    DemoCustomerSpec(
      'مؤسسة النخيل التجارية',
      phone: '0551000001',
      creditDays: 30,
      note: 'عميل آجل شهري',
    ),
    DemoCustomerSpec(
      'متجر الصفا',
      phone: '0551000002',
      creditDays: 15,
      note: '',
    ),
    DemoCustomerSpec('عبدالله المطيري', phone: '0551000003'),
    DemoCustomerSpec('فاطمة الزهراني', phone: '0551000004'),
    DemoCustomerSpec(
      'شركة الأفق للتجارة',
      phone: '0551000005',
      creditDays: 45,
      note: 'عرض سعر قيد التفاوض',
    ),
  ];

  /// مواصفات المستندات الستة (مدفوعة وجزئية وآجلة وعرض سعر وإشعار).
  static const List<DemoDocSpec> docSpecs = [
    DemoDocSpec(
      docNumber: 'T-0001',
      docType: DocType.invoice,
      clientName: 'مؤسسة النخيل التجارية',
      itemIndexes: [0, 1, 2],
      quantities: [4, 10, 6],
      dayOffset: -20,
      vatRate: 15,
      paidRatio: 1,
    ),
    DemoDocSpec(
      docNumber: 'T-0002',
      docType: DocType.invoice,
      clientName: 'متجر الصفا',
      itemIndexes: [3, 4, 5],
      quantities: [12, 8, 24],
      dayOffset: -12,
      vatRate: 15,
      paidRatio: 0.5,
    ),
    DemoDocSpec(
      docNumber: 'T-0003',
      docType: DocType.quotation,
      clientName: 'شركة الأفق للتجارة',
      itemIndexes: [6, 7],
      quantities: [20, 50],
      dayOffset: -6,
    ),
    DemoDocSpec(
      docNumber: 'T-0004',
      docType: DocType.invoice,
      clientName: 'عبدالله المطيري',
      itemIndexes: [5, 2],
      quantities: [3, 2],
      dayOffset: -4,
      vatRate: 15,
      paidRatio: 1,
    ),
    DemoDocSpec(
      docNumber: 'T-0005',
      docType: DocType.invoice,
      clientName: 'فاطمة الزهراني',
      itemIndexes: [0, 3],
      quantities: [2, 5],
      dayOffset: -2,
      vatRate: 15,
    ),
    DemoDocSpec(
      docNumber: 'T-0006',
      docType: DocType.creditNote,
      clientName: 'مؤسسة النخيل التجارية',
      itemIndexes: [0],
      quantities: [1],
      dayOffset: -1,
      vatRate: 15,
      refNumber: 'T-0001',
    ),
  ];

  /// بناء المجموعة الحتمية كاملة حول لحظة معينة.
  static DemoDataset build({
    DateTime? now,
    String currency = 'ر.س',
  }) {
    final at = now ?? DateTime.now();

    final items = <CatalogItemRecord>[
      for (final spec in itemSpecs)
        CatalogItemRecord(
          key: spec.code,
          name: spec.name,
          code: spec.code,
          unit: spec.unit,
          saleUnit: spec.unit,
          defaultPrice: spec.price,
          lastCost: _round2(spec.price * 0.75),
          category: spec.category,
          barcode: spec.barcode,
          minStock: spec.minStock.toDouble(),
        ),
    ];

    final customers = <CustomerRecord>[
      for (final spec in customerSpecs)
        CustomerRecord(
          name: spec.name,
          phone: spec.phone,
          note: spec.note,
          creditDays: spec.creditDays,
          preferredCurrency: currency,
        ),
    ];

    final docs = <InvoiceDoc>[];
    for (final spec in docSpecs) {
      final date = at.add(Duration(days: spec.dayOffset));
      final doc = InvoiceDoc(
        docNumber: spec.docNumber,
        docType: spec.docType,
        dateIso: date.toIso8601String(),
        clientName: spec.clientName,
        currency: currency,
        notes: demoNoteMark,
        vatRate: spec.vatRate,
        discount: spec.discount,
        refNumber: spec.refNumber,
      );
      var index = 0;
      for (final i in spec.itemIndexes) {
        final itemSpec = itemSpecs[i];
        doc.items.add(
          InvoiceItem(
            id: InvoiceItem.newId(),
            code: itemSpec.code,
            type: itemSpec.name,
            quantity: spec.quantities[index],
            unitPrice: itemSpec.price,
            unit: itemSpec.unit,
            cost: _round2(itemSpec.price * 0.75),
          ),
        );
        index++;
      }
      final paid = spec.paidRatio <= 0
          ? 0.0
          : _round2(doc.grandTotal * spec.paidRatio.clamp(0, 1));
      doc.paidAmount = paid;
      if (paid > 0) {
        doc.payments.add(
          PaymentRecord(
            amount: paid,
            dateIso: date.add(const Duration(days: 1)).toIso8601String(),
            method: PaymentMethod.cash,
            note: demoNoteMark,
          ),
        );
      }
      docs.add(doc);
    }

    return DemoDataset(items: items, customers: customers, docs: docs);
  }

  /// تقريب لمركزين — نفس اصطلاح المستندات المالية.
  static double _round2(double v) => (v * 100).roundToDouble() / 100;
}
