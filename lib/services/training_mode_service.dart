/// خدمة وضع التدريب (البند 13 — إضافات).
///
/// تُنشئ متجراً تدريبياً معزولاً بمعرف ثابت `training` (قاعدة بيانات
/// مستقلة fatoora_training.db تماماً عن متاجر المستخدم)، وتبذر فيه
/// البيانات التجريبية الحتمية من `DemoDataBuilder`، وتوفر الدخول
/// والخروج. البيانات الحقيقية لا تُلمس إطلاقاً: البذر يكتب في
/// المتجر التدريبي فقط بعد التبديل إليه، ويسرّد السجلات الموجودة
/// لتفادي التكرار عند إعادة الدخول (عملية idempotent).
library;

import '../commerce/demo_data_builder.dart';
import '../commerce/store_profile.dart';
import '../database/db_helper.dart';
import 'store_profile_service.dart';

/// نتيجة البذر — أعداد ما أُضيف فعلاً وما وُجد مسبقاً.
class TrainingSeedResult {
  const TrainingSeedResult({
    required this.addedItems,
    required this.addedCustomers,
    required this.addedDocs,
    required this.existingItems,
    required this.existingCustomers,
    required this.existingDocs,
  });

  final int addedItems;
  final int addedCustomers;
  final int addedDocs;
  final int existingItems;
  final int existingCustomers;
  final int existingDocs;

  bool get addedAnything => addedItems + addedCustomers + addedDocs > 0;

  String get summaryText {
    if (!addedAnything) {
      return 'البيانات التدريبية موجودة أصلاً — لم يُضف شيء جديد '
          '(${existingItems} صنفاً و${existingCustomers} عميلاً '
          'و${existingDocs} مستنداً).';
    }
    return 'أُضيف: ${addedItems} صنفاً، ${addedCustomers} عميلاً، '
        '${addedDocs} مستنداً.';
  }
}

/// هل المتجر النشط هو المتجر التدريبي؟
bool isTrainingStoreActive() =>
    StoreProfileService.activeStoreId == DemoDataBuilder.trainingStoreId;

/// التأكد من وجود المتجر التدريبي في قائمة الملفات (بلا تبديل).
/// يعيد true إن أُنشئ الآن وfalse إن كان موجوداً.
Future<bool> ensureTrainingStoreProfile() async {
  final profiles = await StoreProfileService.loadProfiles();
  final exists = profiles.any(
    (p) => p.id == DemoDataBuilder.trainingStoreId,
  );
  if (exists) return false;
  profiles.add(
    StoreProfile(
      id: DemoDataBuilder.trainingStoreId,
      name: DemoDataBuilder.trainingStoreName,
      currency: 'SAR',
      activityId: 'general',
      locale: 'ar',
      accentColorValue: 0xFF12B886,
      darkColorValue: 0xFF0F766E,
      createdAtIso: DateTime.now().toIso8601String(),
    ),
  );
  await StoreProfileService.saveProfiles(profiles);
  return true;
}

/// تبديل إلى المتجر التدريبي وتهيئته ثم بذر البيانات التجريبية.
/// يجب استدعاؤه فقط من شاشة الإعدادات أو مسار مشابه؛ إعادة التحميل
/// للمزودين تبقى مسؤولية المستدعي (نفس نمط مبدّل المتاجر).
Future<TrainingSeedResult> enterTrainingMode() async {
  await ensureTrainingStoreProfile();
  await StoreProfileService.switchTo(DemoDataBuilder.trainingStoreId);
  return seedDemoData();
}

/// البذر داخل المتجر النشط (يفترض أن المتجر التدريبي نشط).
/// يتخطى كل سجل موجود بالمفتاح/الاسم/الرقم — لا تكرار أبداً.
/// المعامل `db` قابل للحقن للاختبارات (الافتراضي DbHelper.instance).
Future<TrainingSeedResult> seedDemoData({DbHelper? db}) async {
  final store = db ?? DbHelper.instance;
  final dataset = DemoDataBuilder.build(now: DateTime.now());

  final existingItems = await store.getCatalogItems();
  final existingKeys = existingItems.map((e) => e.key.trim()).toSet();
  final existingCustomers = await store.getCustomers();
  final existingNames = existingCustomers.map((e) => e.name.trim()).toSet();
  // R6 (المرحلة 1): أرقام المستندات فقط (عمود واحد) بدل تحميل المستندات
  // الكاملة بأصنافها ودفعاتها لمجرد فحص التكرار.
  final existingNumbers = (await store.getInvoiceDocNumbers())
      .map((e) => e.trim())
      .toSet();

  var addedItems = 0;
  for (final item in dataset.items) {
    if (existingKeys.contains(item.key.trim())) continue;
    // saveCatalogItem يبتلع الأخطاء ويعود false عند الفشل — لا نعدّ
    // الفاشل ضمن «أُضيف» حتى لا يكون الملخص كاذباً.
    final ok = await store.guardWrite(() => store.saveCatalogItem(item));
    if (ok) addedItems++;
  }

  var addedCustomers = 0;
  for (final customer in dataset.customers) {
    if (existingNames.contains(customer.name.trim())) continue;
    final ok = await store.guardWrite(() => store.saveCustomer(customer));
    if (ok) addedCustomers++;
  }

  var addedDocs = 0;
  for (final doc in dataset.docs) {
    if (existingNumbers.contains(doc.docNumber.trim())) continue;
    await store.guardWrite(() => store.saveInvoice(doc));
    addedDocs++;
  }

  return TrainingSeedResult(
    addedItems: addedItems,
    addedCustomers: addedCustomers,
    addedDocs: addedDocs,
    existingItems: existingItems.length,
    existingCustomers: existingCustomers.length,
    existingDocs: existingNumbers.length,
  );
}

/// الخروج من وضع التدريب: التبديل لأول متجر حقيقي غير تدريبي
/// (المتجر الافتراضي أولاً إن وُجد). يعيد معرف المتجر المُبدَّل إليه.
/// لا يحذف المتجر التدريبي ولا بياناته — عودة لاحقة تعيد الاستخدام
/// نفسها بدون تكرار البذر.
Future<String?> exitTrainingMode() async {
  final profiles = await StoreProfileService.loadProfiles();
  final realStores = profiles
      .where(
        (p) =>
            p.id != DemoDataBuilder.trainingStoreId &&
            p.id != 'sync_none',
      )
      .toList();
  if (realStores.isEmpty) return null;
  // المتجر الافتراضي أولاً إن وُجد، وإلا أول متجر حقيقي.
  realStores.sort(
    (a, b) => (a.id == 'default' ? 0 : 1).compareTo(b.id == 'default' ? 0 : 1),
  );
  final target = realStores.first;
  await StoreProfileService.switchTo(target.id);
  return target.id;
}
