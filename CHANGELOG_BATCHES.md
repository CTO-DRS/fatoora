# سجل تغييرات تطبيق فاتورة — دفعات التطوير

## الدفعة 1 — كتالوج منتجات بالصور (2026-12-01)

### الملخص
إضافة دعم الصور والتصنيف لكتالوج الأصناف، مع ربط الكتالوج بمحرر
الفاتورة (جلب السعر تلقائياً) وبالمخزون (عرض الرصيد المتاح).

### التغييرات
**قاعدة البيانات (v14 → v15):**
- `lib/database/migrations.dart`: رفع `kDbVersion` إلى 15، إضافة `migrateToV15`
  التي تضيف عمودي `image_path TEXT` و `category TEXT` إلى جدول `catalog_items`
  (فحص وجود قبل الإضافة = idempotent، قيم افتراضية فارغة، لا مساس بأي صف قائم).
- `lib/database/db_helper.dart`: ربط `migrateToV15` في `onCreate` و`onUpgrade`.

**النماذج:**
- `lib/models/catalog_item.dart`: إضافة حقلي `imagePath` و`category` إلى
  `CatalogItemRecord` مع تحديث `toMap`/`fromMap` (تسامح مع غياب العمودين
  في القواعد القديمة قبل الترحيل).
- `lib/intelligence/registry_engine.dart`: إضافة getters للصورة والتصنيف
  على `CatalogSummary` (`imagePath`, `category`, `hasImage`).

**خدمة جديدة:**
- `lib/services/product_image_service.dart`: اختيار صورة من المعرض/الكاميرا
  عبر `image_picker`، نسخها لمجلد `product_images/` داخل ذاكرة التطبيق،
  حفظ المسار النسبي فقط في القاعدة (يحفظ الصلاحية عند نقل القاعدة بين
  الأجهزة)، حل المسار النسبي إلى `File`، حذف الصورة.

**واجهة المستخدم:**
- `lib/screens/catalog_screen.dart`:
  - ورقة التعديل: معاينة صورة المنتج (132×132) مع أزرار (معرض/كاميرا/إزالة)،
    حقل التصنيف، حقل رقم الصنف.
  - بطاقة الصنف: عرض الصورة المصغّرة (56×56) بدل الأيقونة الثابتة، شارة
    التصنيف بألوان النعناعي #12B886 والتيل #0F766E، عرض رقم الصنف
    والباركود، عرض رصيد المخزون مع مؤشر نقص (أحمر) أو توفر (نعناعي).
  - شريط رقاقات التصنيف للتصفية السريعة (الكل + التصنيفات الموجودة).
  - البحث يشمل: الاسم، الكود، التصنيف، الباركود.
  - زر "استخدام في فاتورة" منفصل عن التعديل والحذف.
- `lib/widgets/item_card.dart`: زر "اختيار من الكتالوج" في كل سطر فاتورة
  يفتح ورقة بحث بأربع معايير، وعند اختيار صنف يجلب اسمه ورقمه وسعره
  تلقائياً إلى السطر الحالي (السعر يُنسحب من الكتالوج).

**الألوان:** كل الواجهة الجديدة تستخدم النعناعي #12B886 والتيل #0F766E
(لا ذهبي). لم تُلمس الألوان الذهبية القديمة في بقية التطبيق حفاظاً على
عدم تغيير التصميم القائم بلا داعٍ.

### الاختبارات (12 جديدة، المجموع 716)
- `test/db_migration_v15_test.dart` (4 اختبارات):
  - العمودان يُنشآن وتُحفظ البيانات القديمة.
  - دورة كتابة/قراءة كاملة عبر `fromMap` لمسار الصورة والتصنيف.
  - التشغيل المتكرر آمن (idempotent).
  - تحديث صف قديم بالصورة والتصنيف بعد الترحيل.
- `test/catalog_images_test.dart` (8 اختبارات):
  - القيم الافتراضية فارغة، `toMap` يكتب الأسماء الصحيحة، `fromMap`
    يقرأ ويحافظ على الفارغة، دورة كاملة، تسامح مع غياب العمودين.
  - `CatalogSummary.imagePath`/`category`/`hasImage` من السجل ومن الفراغ.
  - `catalogSummaries` ينقل الصورة والتصنيف من السجلات إلى الملخصات.

### التحقق
- `flutter analyze`: نظيف (0 مسألة).
- `flutter test`: 716 ناجح (704 الأساس + 12 جديدة).
- CI (.github/workflows/build_apk.yml): يطبّق `flutter analyze` ثم
  `flutter test` قبل بناء APK — يجب أن يبقى أخضر.

### ملاحظات ومؤجل
- **النسخ الاحتياطي للصور:** حالياً النسخة الاحتياطية JSON تشمل جدول
  `catalog_items` (مع `image_path` كمسار نسبي) لكنها لا تشمل ملفات الصور
  نفسها. الصور تُحفظ في مجلد `product_images/` ويُحل المسار النسبي عند
  العرض. إضافة ترميز الصور base64 ضمن النسخة الاحتياطية ستُنجز في
  الدفعة 8 (نسخ احتياطي من دفتر) لتجنب تضخيم صيغة النسخة الآن.
- **هشاشة اختبارات الترحيل v13/v14:** لاحظت أن اختبارات `db_migration_v13_test`
  و`db_migration_v14_test` تعتمد على نظافة مجلد `.dart_tool/sqflite_common_ffi`
  بين التشغيلات (لا تحذف ملف القاعدة أولاً). في CI هذا يعمل لأن كل تشغيل
  نظيف، لكن محلياً قد تفشل عند إعادة التشغيل. أصلحت هذا في اختبارات v15
  الجديدة بـ `deleteDatabase` قبل الفتح. إصلاح v13/v14 مماثل ممكن في دفعة
  لاحقة (تغيير طفيف بلا مساس بالمنطق).

### البنود التالية
الدفعة 2: بطاقة منتج قابلة للمشاركة (تركيب صورة بإطار وهوية المتجر +
إرسال واتساب).

---

## الدفعة 2 — بطاقة منتج قابلة للمشاركة (2026-12-01)

### الملخص
تركيب تلقائي لصورة المنتج بإطار وهوية المتجر (شعار + اسم + هاتف + ألوان)
مع الاسم والسعر، وتصديرها كصورة PNG جاهزة للإرسال عبر واتساب بضغطة.

### التغييرات
**ملفات جديدة (لا تعارض):**
- `lib/commerce/product_card_composer.dart` (نقي، قابل للاختبار): محرّك
  تركيب البطاقة عبر `Canvas`/`ui.PictureRecorder` — يرسم الخلفية البيضاء،
  إطاراً خارجياً بلون النعناعي #12B886، ترويسة المتجر (شعار + اسم + هاتف
  باتجاه RTL)، صورة المنتج في المنتصف مع اقتصاص cover fit، شارة التصنيف،
  اسم المنتج ورقم الصنف، كتلة السعر بأسفل البطاقة، وشريط "أُنشئ بواسطة فاتورة".
  الأبعاد الافتراضية 1080×1350 (نسبة 4:5 مناسبة لواتساب). يتسامح مع صورة
  منتج/شعار تالفة (بديل بصري) ولا يرمي. ألوان افتراضية: النعناعي والتيل.
- `lib/screens/product_share_sheet.dart`: ورقة سفلية تركّب البطاقة تلقائياً
  عند الفتح، تعرض معاينة PNG، ثم أزرار: "إرسال عبر واتساب" (يحفظ الصورة في
  `Fatoora_Cards/` ثم يفتح `share_plus` بـ `XFile`)، "مشاركة"، و"حفظ".
- `test/product_card_composer_test.dart` (11 اختبار).

**ملفات مشتركة عُدّلت (طفيف جداً):**
- `lib/screens/catalog_screen.dart`:
  - إضافة `onShare` كمعامل اختياري لـ `CatalogCard` (لا يظهر الزر إن لم
    يُمرَّر — توافق خلفي كامل).
  - إضافة زر "مشاركة بطاقة المنتج" (أيقونة `share_rounded`) في عمود أزرار
    البطاقة، بين "استخدام في فاتورة" و"حذف".
  - استيراد `product_share_sheet.dart` وتمرير `onShare: () => showProductShareSheet(...)`
    عند بناء كل بطاقة.
  - لا تغيير في تصميم البطاقة القائم — فقط زر جديد اختياري.

### الاعتمادات المُعاد استخدامها (بلا تعديل)
- `SettingsProvider.org` (اسم المتجر، الهاتف) و`SettingsProvider.logoBytes`
  (شعار المتجر المحفوظ عبر `BrandIdentityService`).
- `ProductImageService.resolveFile` (من الدفعة 1) لحل مسار صورة المنتج.
- `FileService.saveBytes` لحفظ ملف PNG في مجلد التطبيق.
- `share_plus` (`SharePlus.instance.share` مع `ShareParams(files: [XFile])`).

### الاختبارات (11 جديدة، المجموع 735)
- تنسيق السعر (فاصلة الآلاف + العشرية + العملة).
- منطق التغطية (cover fit): مصدر مربع/أعرض/أطول.
- تكامل `compose()`: بمنتج بلا صورة، بلا سعر، بلا اسم متجر، بصورة تالفة
  (يتسامح)، والتحقق من توقيع PNG.
- الألوان الافتراضية مطابقة (#12B886 و #0F766E).
- القيم الافتراضية للنماذج.

### التحقق
- `flutter analyze`: نظيف (0 مسألة).
- `flutter test`: 735 ناجح (724 الأساس + 11 جديدة).
- CI يجب أن يبقى أخضر (analyze + test قبل build APK).

### ملاحظات
- لم تُضف صلاحية `WRITE_EXTERNAL_STORAGE` ولا حزمة حفظ في المعرض —
  الحفظ يتم في مجلد التطبيق الخاص (`Fatoora_Cards/`) والمشاركة عبر
  `share_plus` (نفس نمط الموجود في التقارير). هذا أنظف ويتجنب طلب
  صلاحيات إضافية. إن أراد المالك الحفظ المباشر في معرض الصور يمكن إضافة
  حزمة `gal` لاحقاً (مؤجل — لا يؤثر على الوظيفة).
- البطاقة بُنيت بـ `dart:ui` Canvas (نفس نهج `BrandIdentityService` الموجود)،
  بلا اعتماد على حزم خارجية جديدة.

### البنود التالية
الدفعة 3: متعدد المتاجر (كل متجر بهويته وبياناته المنفصلة، عربي/إنجليزي،
عملات متعددة، يصلح لأي نشاط).

---

## الدفعة 3 — متعدد المتاجر بعزل بيانات كامل (2026-12-01)

### الملخص
نظام ملفات تعريف متاجر متعددة، كل متجر بهويته (اسم/شعار/ألوان/عملة/نشاط)
**وقاعدة بيانات SQLite منفصلة** (فواتير/عملاء/أصناف/مخزون معزولة تماماً).
المتجر الافتراضي يستخدم `fatoora.db` الموجودة بلا ترحيل (توافق خلفي كامل).

### التغييرات
**ملفات جديدة (لا تعارض):**
- `lib/commerce/store_profile.dart` (نقي، قابل للاختبار): نموذج `StoreProfile`
  (id, name, phone, address, vatNumber, email, website, logoPath,
  accentColorValue, darkColorValue, currency, activityId, locale,
  pdfTemplateIndex) + `StoreActivity` (6 أنشطة: عام/مجوهرات/ملابس/مطعم/جملة/
  بقالة) + `generateId()` + `copyWith`. الألوان الافتراضية: النعناعي #12B886
  والتيل #0F766E (لا ذهبي).
- `lib/services/store_profile_service.dart`: إدارة الملفات في
  SharedPreferences (JSON) — loadProfiles/saveProfiles/createProfile/
  updateProfile/deleteProfile (يرفض حذف الافتراضي/النشط)/switchTo (يبدّل
  قاعدة البيانات) + `init()` تُهيّأ المتجر النشط عند بدء التطبيق.
- `lib/screens/store_switcher_sheet.dart`: ورقة UI كاملة — قائمة المتاجر
  مع تمييز النشط، إنشاء متجر (اسم/عملة/نشاط/منتقي ألوان بـ10 لوحات لا
  ذهبي)، تبديل (يحفظ الإعدادات الحالية للمتجر الحالي ثم يكتب قيم الهدف
  ويعيد تحميل كل المزودين)، حذف (عدا الافتراضي/النشط).
- `test/store_profile_test.dart` (21 اختبار).

**ملفات مشتركة عُدّلت (طفيف ومحوري):**
- `lib/database/db_helper.dart`:
  - حوّل `_dbName` من const إلى getter ديناميكي: `'fatoora.db'` للمتجر
    الافتراضي، `'fatoora_<id>.db'` للمتاجر الإضافية.
  - أضاف `static String activeStoreId = 'default'` و `switchStore(storeId)`
    التي تغلق القاعدة الحالية وتُفرّغ المخبأ لإعادة الفتح باسم جديد.
  - لا تغيير في المخطط أو الترحيل — فقط اسم الملف ديناميكي.
- `lib/main.dart`: جعل `main()` async واستدعاء `StoreProfileService.init()`
  قبل `runApp` لضمان فتح قاعدة البيانات الصحيحة. (3 أسطر)
- `lib/screens/settings_screen.dart`: إضافة `import` + بطاقة `ListTile`
  واحدة "المتاجر المتعددة" في أعلى قسم "بيانات المؤسسة" تفتح الورقة.
  (لا تغيير في التصميم القائم — عنصر واحد مضاف).

### آلية العزل
- كل متجر = ملف SQLite مستقل. المتجر الافتراضي = `fatoora.db` (الموجودة).
- التبديل: `DbHelper.switchStore` يغلق `_database` ويضبط `activeStoreId`،
  فعند الوصول التالي يُفتح `fatoora_<id>.db` بترحيلاتها الكاملة (v1→v15).
- عند التبديل: تُحفظ قيم SettingsProvider الحالية في ملف المتجر الحالي
  (حفظ التعديلات)، ثم تُكتب قيم المتجر الهدف في الإعدادات، ثم تُعاد
  تحميل كل المزودين (InvoicesProvider/InventoryProvider/SettingsProvider/
  IntelligenceProvider).
- اختبار العزل يؤكد: إدخال في متجر لا يظهر في الآخر.

### الاختبارات (21 جديدة، المجموع 756)
- StoreProfile: القيم الافتراضية (نعناعي/تيل)، دورة toMap/fromMap، التسامح
  مع الحقول المفقودة، copyWith، generateId فريد، StoreActivity.byId.
- StoreProfileService: init، loadProfiles يضمّن الافتراضي، createProfile،
  updateProfile، deleteProfile (يرفض الافتراضي/النشط، يحذف غيرهما)،
  activeProfile، الاستمرارية.
- DbHelper.switchStore: التبديل يغير اسم الملف ويعيد الفتح، نفس المعرّف
  لا يفعل شيئاً، **عزل البيانات بين متجرين**.
- switchTo المتكامل: يحدّث المعرّف ويوجه DbHelper، لا تغيير لنفس المتجر.

### التحقق
- `flutter analyze`: نظيف (0 مسألة).
- `flutter test`: 756 ناجح (735 الأساس + 21 جديدة).

### ملاحظات ومؤجل
- **عربية/إنجليزية:** StoreProfile يحمل حقل `locale` ('ar'/'en') لكن
  الترجمة الكاملة للواجهة (RTL/LTR + نصوص EN) مؤجلة للدفعة 11 (لغات
  إضافية). حالياً الواجهة عربية والحقل جاهز للاستخدام المستقبلي.
- **عملات متعددة:** كل متجر يحمل `currency` افتراضية تُكتب في الإعدادات
  عند التبديل. التطبيق يدعم أصلاً 21 عملة.
- **قوالب الأنشطة:** `business_templates.dart` الموجود يوفّر أصنافاً
  نموذجية لكل نشاط. عند إنشاء متجر جديد يُخزّن `activityId`، ويمكن
  للمستخدم استيراد القالب من شاشة الأصناف (ميزة موجودة). الربط التلقائي
  (زر "استيراد قالب النشاط" في مبدّل المتاجر) مؤجل.
- **شعار كل متجر:** `BrandIdentityService` يخزّن الشعارات في مجلد واحد
  بأسماء فريدة (timestamp). كل ملف متجر يحمل `logoPath` الخاص به، ويُكتب
  في إعدادات الشعار عند التبديل. يعمل بلا تغيير على BrandIdentityService.

### البنود التالية
الدفعة 4: عروض الدرزن (سعر للحبة وللدرزن وحساب الفاتورة تلقائياً).

---

## الدفعة 4 — عروض الدرزن (سعر للحبة وللدرزن) (2026-12-01)

### الملخص
تسعير المنتج بسعرين: للحبة وللدرزن (12 حبة)، مع حاسبة فاتورة تلقائية
تقبل عدد الدرازن + الحبات الإضافية أو إجمالي الحبات (تقسيم تلقائي)،
وتعرض الإجمالي ونسبة التوفير، وتطبّق النتيجة على سطر الفاتورة بضغطة.

### التغييرات
**ملفات جديدة (لا تعارض):**
- `lib/commerce/dozen_pricing_engine.dart` (نقي، قابل للاختبار): محرّك
  تسعير الدرزن — `compute(dozens, extraPieces, piecePrice, dozenPrice)`،
  `fromTotalPieces` (تقسيم تلقائي)، `suggestDozenPrice` (12×سعرالحبة×
  (1−خصم))، `effectivePiecePrice` (dozenPrice/12)، `savingsPercent`،
  `parseMixed` (تحليل "2 درزن و 5" / "3د+4").
- `lib/screens/dozen_pricing_sheet.dart`: ورقة حاسبة كاملة — إدخال سعر
  الحبة وسعر الدرزن (مع اقتراح تلقائي)، عدد الدرازن + حبات إضافية،
  إجمالي الحبات (مزامنة ثنائية)، عرض تفصيلي للإجمالي ونسبة التوفير،
  زر "تطبيق كدرزن" (الكمية=درازن، السعر=سعرالدرزن)، زر "تطبيق كحبات".
- `test/dozen_pricing_test.dart` (21 اختبار).

**ملفات مشتركة عُدّلت:**
- `lib/database/migrations.dart`: رفع `kDbVersion` إلى 16، إضافة
  `migrateToV16` (عمود `dozen_price REAL` على `catalog_items`، idempotent).
- `lib/database/db_helper.dart`: ربط `migrateToV16` في onCreate وonUpgrade.
- `lib/models/catalog_item.dart`: إضافة `dozenPrice` (double?) لـ
  `CatalogItemRecord` + toMap/fromMap (متسامح مع الغياب).
- `lib/intelligence/registry_engine.dart`: إضافة `dozenPrice`/`hasDozenPrice`
  لـ `CatalogSummary`.
- `lib/screens/catalog_screen.dart`: حقل "سعر الدرزن (12 حبة)" في ورقة
  التعديل + اقتراح ذكي قابل للنقر + نسبة توفير/زيادة حية.
- `lib/widgets/item_card.dart`: زر "تسعير الدرزن" (أيقونة inventory)
  بجانب زر الكتالوج، يفتح ورقة الحاسبة ويبحث عن سعر الدرزن في الكتالوج.
- `test/db_migration_v15_test.dart`: إضافة `migrateToV16` بعد `migrateToV15`
  (لأن toMap يضمّن الآن dozen_price).
- `lib/commerce/store_profile.dart`: تقوية `generateId` (ميكروثانية + 8
  أحرف عشوائية بدل ميلي ثانية + 4) لمنع التصادم.
- `CHANGELOG_BATCHES.md`.

### الاختبارات (21 جديدة + إصلاح، المجموع 777)
- DozenPricingEngine.compute: درزن واحد، درزنان+إضافية، قيم سالبة.
- fromTotalPieces: 29→2د+5، 12→1د+0، 13→1د+1.
- effectivePiecePrice، suggestDozenPrice (بلا/بخصم/صفر)، savingsPercent
  (توفير/تساوٍ/أغلى).
- parseMixed: "2 درزن و 5"، "3 درزن"، "2د + 4"، نص بلا أرقام.
- CatalogItemRecord.dozenPrice: افتراضي null، دورة toMap/fromMap، تسامح.
- ترحيل v16: إنشاء العمود وحفظ السعر.

### التحقق
- `flutter analyze`: نظيف (0 مسألة).
- `flutter test`: 777 ناجح (756 الأساس + 21 جديدة).

### البنود التالية
الدفعة 5: فاتورة واتساب بصور المنتجات + بحث سريع برقم الصنف أو الباركود.

---

## الدفعة 5 — فاتورة واتساب بصور المنتجات + بحث بالباركود (2026-12-01)

### الملخص
1) مشاركة فاتورة واتساب: نص ملخص + صور بطاقات المنتجات (للأصناف ذات
الصور) مركّبة بهوية المتجر، تُرسل بضغطة عبر share_plus.
2) بحث سريع برقم الصنف/الباركود: ماسح الباركود في بطاقة السطر يبحث في
الكتالوج ويملأ الاسم والكود والسعر تلقائياً.

### التغييرات
**ملفات جديدة (لا تعارض):**
- `lib/commerce/quick_item_search.dart` (نقي): `findByCodeOrBarcode`
  (تطابق تام باركود → تام كود → بادئة باركود → بادئة كود) + `search`
  (مرتّب بالصلة: اسم/كود/باركود/تصنيف) + `looksLikeBarcode`.
- `lib/services/whatsapp_invoice_service.dart`: `compose` يبني نص ملخص
  (هوية المتجر/رقم/تاريخ/عميل/أصناف/خصم/ضريبة/إجمالي/مدفوع/متبقي) +
  يركّب صور بطاقات المنتجات ذات الصور (حتى maxImages) عبر
  ProductCardComposer.
- `lib/screens/whatsapp_invoice_sheet.dart`: ورقة UI — تركّب الفاتورة،
  تعرض ملخصاً + معاينة النص، زر "إرسال عبر واتساب" (نص + صور) وزر حفظ النص.
- `test/whatsapp_and_search_test.dart` (19 اختبار).

**ملفات مشتركة عُدّلت:**
- `lib/screens/editor_screen.dart`: زر "واتساب" (أيقونة chat) في شريط
  المحرر يفتح ورقة المشاركة. (إضافة سطر import + IconButton واحد).
- `lib/widgets/item_card.dart`: زر "مسح باركود" (أيقونة qr_code_scanner)
  يفتح BarcodeScanPage ثم يبحث بـ QuickItemSearch ويملأ السطر. (import +
  IconButton + طريقة _scanBarcode).

### الاختبارات (19 جديدة، المجموع 796)
- QuickItemSearch.findByCodeOrBarcode: تام باركود، تام كود، بادئة، لا
  تطابق، فارغ، حالة الأحرف.
- search: "خاتم" يطابق الاسمين، الباركود ي outranks الاسم، حد النتائج،
  فارغ.
- looksLikeBarcode: أرقام، لاتيني، عربي false، قصير false.
- WhatsAppInvoiceService.compose: نص بهوية المتجر والأصناف، بلا أصناف،
  السداد الجزئي (مدفوع/متبقي)، السداد الكامل.

### التحقق
- `flutter analyze`: نظيف (0 مسألة).
- `flutter test`: 796 ناجح (777 الأساس + 19 جديدة).

### البنود التالية
الدفعة 6: المخزون — أكثر المنتجات مبيعاً، تنبيه النقص، وتوقع إعادة الطلب
بحسب رقم الموديل.

---

## إصلاحات ما بعد الدفعة 5 — متعدد المتاجر والدرزن وCI (2026-12-01)

خمس إصلاحات مطلوبة بعد مراجعة الدفعات 1–5، كل واحدة مختبرة ومرفوعة.

### الإصلاح 1: عزل إعدادات كل متجر في SharedPreferences
- **المشكلة:** إعدادات المتجر (اسم المنشأة/الرقم الضريبي/الشعار/الألوان/
  القوالب/عنوان ZATCA) كانت محفوظة في مفاتيح SharedPreferences مشتركة،
  فتختلط بين المتاجر رغم عزل قواعد البيانات.
- **الحل:** `SettingsProvider` يُسمّي المفاتيح الخاصة بالمتجر ببادئة
  `<storeId>__` (مثل `branchA__orgName`). المفاتيح العامة (قفل التطبيق/
  الأوامر الصوتية/النسخ التلقائي) تبقى مشتركة على مستوى الجهاز.
- **توافق خلفي:** المتجر الافتراضي يقرأ المفاتيح القديمة غير المُسمّاة
  عند غياب المُسمّاة (ترحيل كسلي آمن).
- الملفات: `lib/services/settings_provider.dart` (activeStoreId + _ps/_psStr/
  _psInt/_psBool/_psDbl + _perStoreBases + توجيه load()/_set/readAutoBackupStartupState).
  `lib/services/store_profile_service.dart` (init/switchTo تضبط
  SettingsProvider.activeStoreId).

### الإصلاح 2: deleteProfile يحذف ملف قاعدة المتجر
- **المشكلة:** حذف متجر يزيله من القائمة لكن يترك `fatoora_<id>.db`
  (و WAL/SHM) على الجهاز — بيانات خاصة تبقى.
- **الحل:** `StoreProfileService.deleteProfile` يستدعي `_deleteStoreDatabase`
  التي تحذف `fatoora_<id>.db` وملفات `-wal`/`-shm` المرافقة (اجتهادي).
- الملفات: `lib/services/store_profile_service.dart`.

### الإصلاح 3: منع تبديل المتجر أثناء عملية كتابة جارية
- **المشكلة:** التبديل أثناء كتابة غير مكتملة قد يغلق القاعدة وتُفقد
  البيانات أو تُكتب على قاعدة مغلقة.
- **الحل:** `DbHelper.guardWrite(op)` يرفع عدّاد `_activeWrites` أثناء
  الكتابة. `switchStore` يرمي `StateError` إن `_activeWrites > 0`.
  `StoreProfileService.switchTo` يرمي `StoreSwitchBusyException`.
  الورقة `StoreSwitcherSheet` تلتقطه وتُظهر رسالة "انتظر ثم أعد المحاولة".
- غُلّفت كل نقاط الكتابة الرئيسية في `InvoicesProvider` (saveInvoice/
  deleteInvoice/saveCatalogItem/deleteCatalogItem/saveCustomer/
  deleteCustomer/...) و`InventoryProvider` (savePurchase/deletePurchase/
  adjustTo/addOpeningStock/saveStockSettings) بـ `guardWrite`.
- الملفات: `lib/database/db_helper.dart`، `lib/services/invoices_provider.dart`،
  `lib/services/inventory_provider.dart`، `lib/services/store_profile_service.dart`،
  `lib/screens/store_switcher_sheet.dart`.

### الإصلاح 4: النسخ الاحتياطي يحمل اسم قاعدة المتجر النشط
- **المشكلة:** النسخة الاحتياطية لا توثّق مصدرها، فلا تُعرف أي متجر جاءت
  منه عند الاستعادة — خطر خلط البيانات بين المتاجر.
- **الحل:** `buildFullBackupJson` يضمّن `database_name` و `store_id`.
  `BackupData` يحمل `sourceDatabaseName`/`sourceStoreId` و getter
  `isFromDifferentStore` لتنبيه المستخدم عند الاستعادة في متجر مختلف.
  النسخ القديمة بلا store_id: `isFromDifferentStore` خاطئ (لا نعرف المصدر).
- الملفات: `lib/services/backup_service.dart`، `lib/database/db_helper.dart`
  (getter عام `activeStoreDatabaseName`).

### الإصلاح 5: خلل الدرزن fromTotalPieces بمجموع كسري
- **المشكلة:** `fromTotalPieces(11.6)` كان يعطي 0 درزن + 12 حبة (round(11.6)=12
  دون ترحيل) بدل درزن واحد.
- **الحل:** تطبيع الترحيل: إذا بلغت الحبات الإضافية 12 (بسبب التقريب)
  تُرحّل إلى درزن كامل. 11.6 → 1 درزن + 0. 23.6 → 2 درزن + 0.
- الملفات: `lib/commerce/dozen_pricing_engine.dart`.

### الإصلاح 6: CI Build release APK — إعادة المحاولة للفشل العابر
- **المشكلة:** خطوة "Build release APK" في commit eb156c3 فشلت بـ
  `Error reading Zip content` أثناء تنزيل NDK (فشل بنية تحتية عابر على
  runner GitHub) — ليس خطأ في الكود.
- **الحل:** خطوة البناء تُعيد المحاولة حتى 3 مرات مع `flutter clean`+
  `pub get` بين المحاولات لمعالجة فساد تنزيل NDK/SDK.
- الملفات: `.github/workflows/build_apk.yml`.

### الاختبارات (25 جديدة، المجموع 821)
- `test/store_settings_isolation_test.dart` (9): عزل المفاتيح المُسمّاة،
  توافق خلفي للمتجر الافتراضي، المفاتيح العامة مشتركة، العملة/القالب/ZATCA
  خاصة، activeStoreDatabaseName.
- `test/store_write_lock_and_delete_test.dart` (8): guardWrite يرفع/ينقص
  العدّاد، ينقص عند الفشل، switchStore يرفض أثناء كتابة، switchTo يرمي
  StoreSwitchBusyException، deleteProfile يحذف fatoora_<id>.db وWAL/SHM،
  يرفض حذف الافتراضي/النشط.
- `test/backup_store_name_test.dart` (4): buildFullBackupJson يضمّن
  database_name/store_id، parseBackup يستخرجهما، isFromDifferentStore،
  نسخة قديمة بلا store_id.
- `test/dozen_pricing_test.dart` (+4): 11.6→1درزن، 23.6→2درزن، 11.4→11حبة،
  24.5→2درزن+1حبة.

### التحقق
- `flutter analyze`: نظيف (0 مسألة).
- `flutter test`: 821 ناجح (796 الأساس + 25 جديدة).

---

## إتمام إصلاح حماية تبديل المتجر (2026-12-02)

إكمال الإصلاح 3 (منع تبديل المتجر أثناء كتابة جارية) بلفّ نقاط الكتابة
الثلاث المتبقية التي كانت تستدعي قاعدة البيانات مباشرةً دون `guardWrite`.

### المواضع الملفوفة
- **`EditorProvider.save`** (`lib/services/editor_provider.dart`): حفظ الفاتورة
  الرئيسي `_db.saveInvoice(_doc)` → `_db.guardWrite(() => _db.saveInvoice(_doc))`.
- **إتمام البيع في نقاط البيع** (`lib/screens/pos_screen.dart`):
  `DbHelper.instance.saveInvoice(doc)` → `guardSaveInvoice(doc)` عبر الخدمم الجديد.
- **حفظ المصروف** (`lib/screens/expenses_screen.dart`): استدعاءا `saveExpense`
  المتكرران (جديد/تعديل) → استدعاء واحد `guardSaveExpense(record)`.

### خدمم جديد قابل للاختبار
- `lib/services/store_write_guard.dart`: دالتان `guardSaveInvoice` و`guardSaveExpense`
  تلفّان الكتابة بـ `DbHelper.guardWrite`، مع معامل `db` اختياري لحقن فئة وهمية
  في الاختبارات (الافتراضي `DbHelper.instance`). تُجمّع نقاط الكتابة المباشرة
  المتبقية خارج `InvoicesProvider`/`EditorProvider` في مكان واحد قابل للاختبار.

### قابلية الاختبار
- `lib/database/db_helper.dart`: منشئ `@visibleForTesting DbHelper.forStub()`
  ينشئ DbHelper بلا قاعدة مفتوحة، يتيح للاختبارات أن تفرّع فئة ترث DbHelper
  وتُعيد كتابة `saveInvoice`/`saveExpense` لمراقبة `guardWrite` دون قاعدة فعلية.

### الاختبارات (6 جديدة، المجموع 827)
- `test/editor_provider_save_guard_test.dart` (2): save يرفع العدّاد ويمنع
  switchStore أثناء الحفظ، ويُنقص العدّاد حتى عند الفشل.
- `test/pos_checkout_guard_test.dart` (2): guardSaveInvoice يرفع العدّاد ويمنع
  switchStore، ويُنقصه عند الفشل.
- `test/expense_save_guard_test.dart` (2): guardSaveExpense يرفع العدّاد ويمنع
  switchStore، ويُنقصه عند الفشل.
- `test/smart_workflows_test.dart`: إضافة stub لـ `guardWrite` على الفئة الوهمية
  `_FakeDbHelper` (تمرّر العملية مباشرةً) ليتماشى مع مسار الحفظ الملفوف.

### التحقق
- `flutter analyze`: نظيف (0 مسألة).
- `flutter test`: 827 ناجح (821 الأساس + 6 جديدة).

---

## الدفعة 6 — تحليلات المخزون (2026-12-02)

أكثر المنتجات مبيعاً، تنبيهات النقص، وتوقع إعادة الطلب على مستوى رقم
الموديل. كل المنطق نقي وقابل للاختبار في `StockEngine`؛ الواجهة تبويب
جديد إضافي لا يمسّ التصاميم القائمة، بألوان النعناعي #12B886 والتيل
#0F766E (لا ذهبي).

### قاعدة البيانات (v16 → v17)
- `lib/database/migrations.dart`: رفع `kDbVersion` إلى 17، إضافة `migrateToV17`
  التي تضيف عمود `model_number TEXT NOT NULL DEFAULT ''` إلى جدول
  `catalog_items` (فحص وجود قبل الإضافة = idempotent، قيمة افتراضية آمنة،
  لا مساس بأي صف قائم).
- `lib/database/db_helper.dart`: ربط `migrateToV17` في `onCreate` و`onUpgrade`.

### النماذج
- `lib/models/catalog_item.dart`: حقل `modelNumber` على `CatalogItemRecord`
  مع تحديث `toMap`/`fromMap` (تسامح مع غياب العمود في القواعد القديمة).
- `lib/inventory/inventory_models.dart`: نموذجان جديدان — `BestSeller`
  (أكثر المنتجات مبيعاً) و`ModelReorderSuggestion` (اقتراح طلب على مستوى
  الموديل: رصيد مجمع، مبيعات النافذة، معدل اليوم، التغطية، حد الطلب،
  مدة التوريد، العبوة، كمية الطلب، عدد الأصناف، المفاتيح).
- `lib/intelligence/registry_engine.dart`: getters `modelNumber`/
  `hasModelNumber` على `CatalogSummary` (من السجل إن وُجد).

### المحرك (دوال ثابتة بلا حالة)
- `lib/inventory/stock_engine.dart`:
  - `bestSellers({docs, records, now, windowDays, limit})`: أكثر الأصناف
    مبيعاً في النافذة (آخر 30 يوماً)، مرتباً تنازلياً حسب الكمية. المسودات
    والملغاة لا تُحسب؛ الإشعارات الدائنة تطرح؛ المبيعات خارج النافذة لا
    تدخل؛ يأخذ رقم الموديل والكود من سجل الكتالوج.
  - `lowStockAlerts({movements, docs, records, now, windowDays})`: الأصناف
    المنخفضة أو النافدة أو قليلة التغطية، مرتباً الأحرج أولاً (من `compute`).
  - `reorderByModel({movements, docs, records, now, windowDays})`: يجمع
    أرصدة ومبيعات كل أصناف الموديل الواحد، ويقترح كمية طلب إجمالية للموديل
    (مجموع الأرصدة، مجموع حد الطلب، أقصى مدة توريد، أصغر عبوة موجبة). الأصناف
    بلا رقم موديل تُستثنى (لها اقتراحها على مستوى الصنف).
  - `bestSellersListText` و`modelReorderListText`: نصوص مشاركة (واتساب).

### المزوّد
- `lib/services/inventory_provider.dart`: `bestSellers`/`lowStockAlerts`/
  `reorderByModel` تُفوّض إلى `StockEngine` مع الحركات المحمّلة والفواتير
  وسجلات الكتالوج.

### الواجهة
- `lib/screens/inventory_screen.dart`: تبويب رابع «تحليلات» (الطول 3→4،
  التبويبات الثلاثة القائمة وتصاميمها كما هي بلا تغيير). يعرض:
  - الأكثر مبيعاً (أعلى 10) برقم الصنف والموديل والكمية والإيراد.
  - تنبيهات النقص مع الرصيد والتغطية ومقترح الطلب (النافد بالخطأ اللوني،
    المنخفض بالتيل).
  - إعادة الطلب حسب الموديل مع رقم الموديل والرصيد المجمع وعدد الأصناف
    واقتراح الطلب.
  - أزرار مشاركة لكل قائمة. كل العناصر بألوان #12B886 و#0F766E (لا ذهبي).
- `lib/screens/catalog_screen.dart`: حقل «رقم الموديل» في ورقة التعديل
  (بنفس نمط الحقول القائمة — إضافة وظيفية لا تغيير تصميم)، يُمرّر إلى
  `CatalogItemRecord` عند الحفظ.

### الاختبارات (27 جديدة، المجموع 854)
- `test/db_migration_v17_test.dart` (4): العمود يُنشأ وتُحفظ البيانات القديمة،
  دورة كتابة/قراءة عبر fromMap، التشغيل المتكرر آمن، تحديث صف قديم بالموديل.
- `test/catalog_model_number_test.dart` (7): القيمة الافتراضية، دورة toMap/fromMap،
  التسامح مع غياب العمود، الكتابة الفارغة، getters على CatalogSummary.
- `test/stock_analytics_test.dart` (16): bestSellers (ترتيب، مسودات/ملغاة،
  إشعارات دائنة، خارج النافذة، الموديل من السجل، صافي ≤0، نص المشاركة)؛
  lowStockAlerts (المنخفضة فقط، الفارغة، النافد)؛ reorderByModel (تجميع
  الموديل، استثناء بلا موديل، موديلان منفصلان، تقريب العبوة، بلا مبيعات،
  نص المشاركة).
- `test/db_migration_v15_test.dart`: إضافة `migrateToV17` في دورة toMap
  (toMap يُصدر الآن model_number).
- `test/backup_store_name_test.dart`: `database_version` تتبع `kDbVersion`
  (رفع الإصدار إلى 17).

### التحقق
- `flutter analyze`: نظيف (0 مسألة).
- `flutter test`: 854 ناجح (827 الأساس + 27 جديدة).
---

## الدفعة 7 — تتبع الأعطال المحلي بتقرير قابل للنسخ (2026-12-02)

البند الأول غير المنجز فعلياً من بند «إضافات» (13): التقاط أعطال الواجهة
والأخطاء غير المعالجة في سجل JSON على الجهاز، مع تقرير عربي قابل للنسخ
والمشاركة — بلا إنترنت ولا إرسال خارجي، وتتبع الأعطال نفسه لا يمكن أن
يصبح مصدر عطل.

### محرك نقي (ملف جديد)
- `lib/diagnostics/crash_log_engine.dart`:
  - `CrashEntry` (معرف فريد، وقت، مصدر flutterError/platformError/
    zoneError، عنوان، تفاصيل، إصدار، متجر) مع `toMap`/`fromMap` متسامح.
  - `create`: تطبيع نهايات الأسطر وإزالة المحارف غير المرئية وضوابط
    الاتجاه (U+200B–200F، U+202A–202E، U+2066–2069)، عنوان = أول سطر
    غير فارغ (حد 160)، تفاصيل = رسالة + مكدس (حد 8000) مع علامة القص.
  - `sortAndCap`: الأحدث أولاً، حد افتراضي 50، سح تفس التعادل بالمعرف
    نصاً — حتمية كاملة.
  - `serialize`/`parse`: صيغة `crash_log_v1`؛ القراءة المتسامحة تعود
    فارغة للملف التالف كاملاً، وتسقط السجل التالف وحده (حقل بنوع خاطئ)
    ولا تُسقط بقية السجلات السليمة.
  - `buildReportText`: تقرير عربي مرقم بالتفاصيل لكل عطل، فارغ يعلن
    «لا توجد أعطال محفوظة» صراحةً — لا إيجابية زائفة.

### خدمة التخزين والتثبيت (ملف جديد)
- `lib/services/crash_log_service.dart`:
  - `CrashLogPersistence` واجهة قابلة للحقن؛ الافتراضي ملف
    `crash_reports/crash_log.json` في مجلد دعم التطبيق.
  - `record` يبني السجل بالإصدار الحالي ومعرف المتجر النشط وعدّاد
    تسلسلي داخلي يضمن تفرد المعرف حتى في اللحظة نفسها.
  - `install` يلف `FlutterError.onError` و`PlatformDispatcher.onError`
    مع حفظ المعالج السابق واستدعائه بعد التسجيل، ومضاد تكرار التثبيت.
  - كل المسارات تلتهم أخطاءها — لا استثناء يخرج من متتبع الأعطال.
  - ملاحظة موثقة: سباق قراءة-كتابة نادر بين عطلين متزامنين مقبول
    («أفضل جهد») — موثق على الدالة.

### الواجهة (ملف جديد + سطران في الإعدادات)
- `lib/screens/crash_reports_screen.dart`: قائمة الأعطال بالأحدث أولاً
  ببطاقات (رقم، عنوان، مصدر، وقت)، حوار تفاصيل بنص قابل للتحديد ونسخ
  سجل مفرد، نسخ التقرير الكامل إلى الحافظة، مشاركة عبر Share، مسح
  بحوار تأكيد، وحالة «لا توجد أعطال» بأيقونة تحقق — النعناعي
  #12B886 والتيل #0F766E فقط، بلا ذهبي، ولا تلمس أي بيانات تجارية.
- `lib/screens/settings_screen.dart`: بلاط «تقرير الأعطال المحلي» في
  قسم النسخ الاحتياطي والبيانات يفتح الشاشة (سطر واحد داخل القائمة).
- `lib/main.dart`: `CrashLogService.instance.install()` بعد
  `ensureInitialized` وقبل `runApp` مباشرة — قبل أي شيء آخر.

### الإصدار
- `pubspec.yaml`: 0.3.23+25 → **0.3.24+26**، و`AppMeta.version` ← 0.3.24.

### الاختبارات (28 جديدة، المجموع 1070)
- `test/crash_log_engine_test.dart` (19): بناء السجل (العنوان أول سطر،
  المكدس، التطبيع، العطل بلا رسالة، القص، تفرد المعرف بالعدّاد)،
  الترتيب والحد (الأحدث، القص، التعادل)، التسلسل والقراءة (دورة كاملة،
  علامة الصيغة، ملف تالف، حقول ناقصة، عناصر غير خرائطية، حقل بنوع
  خاطئ يسقط سجله فقط)، نص التقرير (فارغ صريح، الترويسة، الحتمية، قص
  التفاصيل).
- `test/crash_log_service_test.dart` (9): التخزين (add/الحد/clear/تالف/
  reportText/عطلان متزامنان بمعرفين مختلفين)، تثبيت الخطافات
  (الالتقاط عبر FlutterError، منع التضاعف، استدعاء المعالج السابق).

### التحقق
- `flutter analyze`: نظيف (0 مسألة).
- `flutter test`: 1070 ناجح (1042 الأساس + 28 جديدة).
- مراجعة وكيل تطوير (قراءة فقط) قبل القبول: عيبا التسامح وتفرد
  المعرف أُصلحا مع اختبارهما — APPROVED.
- ملاحظة بيئية معروفة: اختبارات ترحيل v13/v14/v18 قد تفشل محلياً عند
  إعادة التشغيل بلا تنظيف `.dart_tool/sqflite_common_ffi` (موثقة من
  الدفعة 1) — المجموعة الكاملة تنجح بعد التنظيف وفي CI.
---

## الدفعة 8 — وضع التدريب ببيانات تجريبية (2026-12-02)

البند الثاني غير المنجز من «إضافات»: متجر تدريبي معزول ببيانات تجريبية
حتمية واقعية — تجربة كل الميزات بلا أي خطر على بيانات المستخدم.

### محرك نقي (ملف جديد)
- `lib/commerce/demo_data_builder.dart`: بناء حتمي كامل (نفس اللحظة
  تعطي نفس البيانات بايتاً بايتاً): 8 أصناف (بقالة/مشروبات/قرطاسية)
  بالتصنيف والباركود والوحدة والسعر والتكلفة وحد النقص، و5 عملاء
  (آجلون 30/15/45 ونقديون)، و6 مستندات بأرقام `T-` وملاحظة «بيانات
  تدريبية — تجريبية لا حقيقية»: فاتورة مدفوعة كاملة، جزئية 50%، عرض
  سعر بلا ضريبة، فاتورة نقدية، فاتورة آجلة، وإشعار دائن مرجعي —
  ضريبة 15% ودفعات نقدية. ثوابت معلنة: `trainingStoreId='training'`.

### الخدمة (ملف جديد)
- `lib/services/training_mode_service.dart`: `ensureTrainingStoreProfile`
  (idempotent)، `enterTrainingMode` (تبديل + بذر)، `seedDemoData({db})`
  بتخطي الموجود بالمفتاح/الاسم/الرقم — لا تكرار عند إعادة الدخول ولا
  إزاحة لسجلات المستخدم، وكل الكتابة عبر `guardWrite`، والمعامل `db`
  قابل للحقن. `exitTrainingMode` لأول متجر حقيقي (الافتراضي أولاً).

### الواجهة (ملف جديد + قسم في الإعدادات)
- `lib/screens/training_mode_screen.dart`: شرح الميزات وبطاقة
  «مفعّل الآن» وزر دخول/خروج برسائل عربية واضحة وإعادة تحميل
  المزودين الثلاثة — النعناعي #12B886 والتيل #0F766E فقط.
- `lib/screens/settings_screen.dart`: قسم «وضع التدريب» في إدارة
  النشاط يفتح الشاشة.

### الإصدار
- `pubspec.yaml`: 0.3.24+26 → **0.3.25+27**، و`AppMeta.version` ← 0.3.25.

### الاختبارات (17 جديدة، المجموع 1087)
- `test/demo_data_builder_test.dart` (11): الحتمية، الإزاحات، الأعداد،
  فريدية الأرقام، علامة التدريب، سلامة المجاميع، الضريبة، نسب السداد،
  الإشعار المرجعي، الربط، الثوابت.
- `test/training_mode_service_test.dart` (6): البذر الكامل عبر
  guardWrite، إعادة البذر بلا تكرار، تقاطع المفاتيح يبقي سجلات
  المستخدم، وثوابت المعرف.

### التحقق
- `flutter analyze`: نظيف (0 مسألة).
- `flutter test`: 1087 ناجح (1070 الأساس + 17 جديدة).
---

## الدفعة 9 — توقيع العميل على الفاتورة (2026-12-02)

البند الثالث غير المنجز من «إضافات»: لوحة توقيع بالإصبع تُحفظ وتُرسم
في PDF فوق سطر «توقيع المشتري» — محلية بالكامل وبلا إنترنت.

### قاعدة البيانات (v18 → v19)
- `lib/database/migrations.dart`: `migrateToV19` يضيف عمود
  `customer_signature TEXT NOT NULL DEFAULT ''` على `invoices`
  (فحص وجود قبل الإضافة = idempotent، لا مساس بأي صف قائم).
- `lib/database/db_helper.dart`: الربط في `onCreate` بعد v18 وفي
  `onUpgrade` بكتلة مستقلة `if (oldVersion < 19)` — مسار ترقية
  18→19 (الأكثر شيوعاً) يأخذ العمود حتماً (أُصلح بعد مراجعة الوكيل).

### النموذج
- `lib/models/invoice.dart`: حقل `customerSignature` مع `fromMap`
  متسامح، و`toMap` يكتب الحقل **فقط عند وجود قيمة** — خرائط الجداول
  القديمة (نسخ احتياطية/اختبارات ترحيل) تقبل الخريطة كما هي، والفارغ
  يعود لافتراضي العمود ''.

### الخدمة (ملف جديد)
- `lib/services/signature_service.dart`: نفس نمط صور المنتجات —
  `savePng` يعيد اسم ملف نسبي (فحص ترويسة PNG الثابتة + حد 300KB
  + رفض الفارغ)، `resolveFile`/`loadBytes`/`deleteIfPossible` بلا
  استثناءات أبداً، ودليل جذري قابل للحقن للاختبارات.

### الواجهة (ملفان جديدان + تكامل المعاينة)
- `lib/screens/customer_signature_sheet.dart`: ورقة رسم بالإصبع
  (CustomPainter + خط أساس)، مسح وإعادة، والحفظ يرمّز المسار إلى
  PNG بخلفية بيضاء عبر PictureRecorder بمقاس منطقة الرسم الفعلي
  (GlobalKey) ومضاعف دقة 3x.
- `lib/screens/pdf_preview_screen.dart`: زر «توقيع العميل» في
  شريط المعاينة للفواتير المحفوظة فقط؛ التدفق: حفظ PNG → تحديث
  المستند عبر `guardWrite` → إعادة توليد الملف. المسار الجديد لا
  يدخل الذاكرة إلا بعد نجاح الحفظ، وفشل الحفظ ينظف الملف اليتيم
  فوراً (أُصلح بعد مراجعة الوكيل)، والتوقيع السابق يُحذف عند
  الاستبدال.

### خدمة PDF
- `lib/services/pdf_service.dart`: `_cleanCopy` ينقل الحقل،
  `buildPdf` يحمل الصورة عبر `SignatureService.loadBytes` ويفك
  الترميز داخل `_tryDecodeSignature` (أي صورة تالفة تعود null بلا
  استثناء ولا تكسر التوليد)، و`_signatureBlock` يرسم الصورة فوق
  سطر «توقيع المشتري» بمساحة السطر نفسها (contain بارتفاع 26).

### الإصدار
- `pubspec.yaml`: 0.3.25+27 → **0.3.26+28**، و`AppMeta.version` ← 0.3.26.

### الاختبارات (17 جديدة، المجموع 1104)
- `test/db_migration_v19_test.dart` (3): العمود يُنشأ والبيانات
  القديمة سليمة، idempotent، دورة كتابة/قراءة مع تحديث مسار، على
  SQLite حقيقي FFI بجداول v18.
- `test/signature_service_test.dart` (9): دورة الحفظ/القراءة، المسار
  المطلق، المسارات الفارغة/المفقودة، رفض JPEG والفارغ والتجاوز،
  الحذف المزدوج، ودورة النموذج مع الكتابة الشرطية والقراءة المتسامحة.
- `test/customer_signature_pdf_test.dart` (5): PNG حقيقي بترميز
  دارت نقي (IHDR/IDAT zlib/CRC32 بلا محرك رسم) مضمّن فعلاً في PDF
  (الحجم يزيد)، مسار مفقود وصورة تالفة تعودان للسطر اليدوي بلا كسر.

### التحقق
- `flutter analyze`: نظيف (0 مسألة).
- `flutter test`: 1104 ناجح (1087 الأساس + 17 جديدة).
- مراجعة وكيل تطوير (قراءة فقط): عيب حرج في ربط onUpgrade (v19 داخل
  كتلة v18) + فشل حفظ يبقي الذاكرة منحرفة وملف يتيم + عدّادات بذر
  تتجاهل false — كلها أُصلحت وأعيدت المجموعة الكاملة.

