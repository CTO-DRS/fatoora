import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/commerce/demo_data_builder.dart';
import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/models/catalog_item.dart';
import 'package:fatoora/models/customer.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/services/training_mode_service.dart';

/// نسخة وهمية من DbHelper تحفظ في الذاكرة — تتحقق من منطق التسطير
/// (التخطي عند الوجود، العدّادات، guardWrite يلف الكتابة) بلا قاعدة فعلية.
class _MemoryDbHelper extends DbHelper {
  _MemoryDbHelper() : super.forStub();

  final List<CatalogItemRecord> items = [];
  final List<CustomerRecord> customers = [];
  final List<InvoiceDoc> docs = [];
  int guardWriteCalls = 0;

  @override
  Future<List<CatalogItemRecord>> getCatalogItems() async => items;

  @override
  Future<List<CustomerRecord>> getCustomers() async => customers;

  @override
  Future<List<InvoiceDoc>> getAllInvoices() async => docs;

  @override
  Future<List<String>> getInvoiceDocNumbers() async =>
      docs.map((e) => e.docNumber).toList();

  @override
  Future<T> guardWrite<T>(Future<T> Function() op) async {
    guardWriteCalls++;
    return op();
  }

  @override
  Future<bool> saveCatalogItem(CatalogItemRecord item) async {
    items.add(item);
    return true;
  }

  @override
  Future<bool> saveCustomer(CustomerRecord customer) async {
    customers.add(customer);
    return true;
  }

  @override
  Future<int> saveInvoice(InvoiceDoc doc) async {
    docs.add(doc);
    return docs.length;
  }
}

void main() {
  group('seedDemoData — منطق البذر على قاعدة وهمية', () {
    test(
      'البذر الأول يضيف كل المجموعة (8 أصناف و5 عملاء و6 مستندات)',
      () async {
        final db = _MemoryDbHelper();
        final result = await seedDemoData(db: db);
        expect(result.addedItems, 8);
        expect(result.addedCustomers, 5);
        expect(result.addedDocs, 6);
        expect(result.addedAnything, isTrue);
        expect(db.items.length, 8);
        expect(db.customers.length, 5);
        expect(db.docs.length, 6);
        // كل كتابة مرت عبر guardWrite.
        expect(db.guardWriteCalls, 19);
        expect(result.summaryText, contains('أُضيف'));
      },
    );

    test('إعادة البذر على بيانات موجودة تتخطى كل شيء (idempotent)', () async {
      final db = _MemoryDbHelper();
      await seedDemoData(db: db);
      final second = await seedDemoData(db: db);
      expect(second.addedItems, 0);
      expect(second.addedCustomers, 0);
      expect(second.addedDocs, 0);
      expect(second.addedAnything, isFalse);
      // لا تكرار في القاعدة الوهمية.
      expect(db.items.length, 8);
      expect(db.customers.length, 5);
      expect(db.docs.length, 6);
      expect(second.summaryText, contains('موجودة أصلاً'));
    });

    test('سجلات المستخدم الحقيقية تبقى ولا تُزاح — التخطي بالمفتاح', () async {
      final db = _MemoryDbHelper();
      // متجر مستخدم فيه صنف يحمل مفتاح صنف تدريبي.
      db.items.add(CatalogItemRecord(key: 'D-001', name: 'أرز العميل الخاص'));
      db.customers.add(CustomerRecord(name: 'مؤسسة النخيل التجارية'));
      db.docs.add(
        InvoiceDoc(docNumber: 'T-0001', dateIso: '2026-01-01T00:00:00.000'),
      );
      final result = await seedDemoData(db: db);
      // الموجود يُتخطى والباقي يُضاف.
      expect(result.addedItems, 7);
      expect(result.addedCustomers, 4);
      expect(result.addedDocs, 5);
      // سجل المستخدم كما هو بلا مساس.
      expect(db.items.first.name, 'أرز العميل الخاص');
      expect(db.docs.first.dateIso, '2026-01-01T00:00:00.000');
    });
  });

  group('isTrainingStoreActive — حالة المتجر النشط', () {
    test('المعرف التدريبي مطابق فقط للثابت المعلن', () {
      // فحص منطقي نقي: الثابت لا يساوي المتجر الافتراضي.
      expect(DemoDataBuilder.trainingStoreId == 'default', isFalse);
      expect(DemoDataBuilder.trainingStoreId, 'training');
    });
  });
}
