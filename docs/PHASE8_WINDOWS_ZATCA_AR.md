# تقرير المرحلة الثامنة — Windows وتوقيع Android ومتطلبات ZATCA

## الخلاصة

أُضيف هيكل Windows الأولي إلى مصدر «فاتورة»، وعولجت نقطة SQLite الأساسية لهذا الهدف عبر FFI مشروط بالمنصة؛ يظل Android على مسار `sqflite` الحالي. هذا **ليس إثباتًا لبناء Windows أو جاهزية إنتاجية**: أدوات Windows المطلوبة غير متاحة على مضيف Linux، كما أن OCR والكاميرا والصوت لا تملك دعمًا مكتملًا على Windows.

أُزيل اعتماد Android Release على مفتاح Debug. لا يُنشأ مفتاح توزيع نيابةً عن المالك؛ أصبحت حزمة Release مشروطة بإعداد keystore يملكه المالك. ولم يُنفذ تكامل ZATCA: ما في المصدر ما زال QR من نوع TLV، وليس تكامل المرحلة الثانية.

## Windows: ما أُضيف وما بقي

وُلّد مجلد `windows/` القياسي باستخدام Flutter 3.50.1، وهو الإصدار المسجل أصلًا في `.metadata` للمصدر، مع `--no-pub`؛ لم تُشغّل عملية حل اعتماديات. أُضيف `sqflite_common_ffi 2.4.7` كاعتماد تشغيل موجود أصلًا في ملف القفل، مع تفعيله عند استهداف Windows فقط، واستخدام مجلد دعم التطبيق الدائم لتخزين قاعدة البيانات. Android يواصل استخدام `sqflite` و`getDatabasesPath()`؛ لم تُغيّر إصدارات الحزم، بل عُدّل تصنيف FFI في `pubspec.lock` من اعتماد اختبار إلى اعتماد تشغيل.

توافق الحزم ليس متساويًا:

- قاعدة البيانات لها مسار Windows عبر FFI. كما تعلن حزم `path_provider`, `shared_preferences`, `printing`, `share_plus`, `file_picker` و`local_auth` دعم Windows، لكن سلوك الطباعة والمشاركة والملفات وWindows Hello يحتاج اختبارًا على النظام نفسه.
- `google_mlkit_text_recognition` و`mobile_scanner` لا يعلنان دعم Windows. `image_picker` دعم جزئي ولا يوفر التقاط الكاميرا الافتراضي على Windows، و`speech_to_text 7.5.0` دعم تجريبي/جزئي. لذلك لا تُعد ميزات المسح بالكاميرا وOCR والصوت جاهزة على Windows.
- الإصدارات المذكورة هي الإصدارات المقفلة في هذا المصدر؛ راجع صفحات [sqflite](https://pub.dev/packages/sqflite)، [sqflite_common_ffi](https://pub.dev/packages/sqflite_common_ffi)، [image_picker](https://pub.dev/packages/image_picker)، [speech_to_text](https://pub.dev/packages/speech_to_text)، [google_mlkit_text_recognition](https://pub.dev/packages/google_mlkit_text_recognition) و[mobile_scanner](https://pub.dev/packages/mobile_scanner) لتفاصيل المنصات والقيود.

لم يُجرَ بناء Windows. بيئة التنفيذ Ubuntu وليست Windows، ولا تحتوي Visual Studio أو Windows SDK أو `cmake`/`ninja`. توثيق [إعداد Flutter على Windows](https://docs.flutter.dev/platform-integration/windows/setup) يشترط Visual Studio مع حمل **Desktop development with C++**. يلزم بناء الهدف واختبار واجهاته على جهاز Windows قبل وصفه بأنه مدعوم.

## توقيع Android Release

كان إعداد `android/app/build.gradle.kts` يوقّع Release بمفتاح Debug. أُزيل هذا المسار: يقرأ الإعداد الآن `android/key.properties` ومفتاح keystore يقدمه مالك التطبيق، ولا ينشئ مفتاحًا أو يضع أسرارًا في المصدر. مجلد Android يستثني أصلًا `key.properties` وملفات `.jks` و`.keystore` من Git.

عند غياب الإعداد الكامل أو ملف المفتاح، ترفض مهام تغليف Release المتابعة بدل إنتاج حزمة تبدو كأنها موقعة للتوزيع. يظل ملف CI المحلي يطلب `flutter build apk --release`؛ لذلك يلزم إعداد أسرار التوقيع في بيئة CI من المالك قبل أن ينجح هذا المسار. لم أُشغّل CI أو أغيّر خدمة بعيدة. راجع إرشادات [Flutter لتوقيع Android](https://docs.flutter.dev/deployment/android) و[توقيع التطبيقات في Android](https://developer.android.com/studio/publish/app-signing).

## متطلبات ZATCA وحدود المصدر

تعرض صفحة ZATCA الرسمية [لمواصفات الفاتورة الإلكترونية](https://zatca.gov.sa/en/E-Invoicing/SystemsDevelopers/Pages/E-Invoice-specifications.aspx) معيار XML وقاموس البيانات بتاريخ 19 مايو 2023، وتعرض صفحة [متطلبات الأمن](https://zatca.gov.sa/en/E-Invoicing/SystemsDevelopers/Pages/Security-Requirements.aspx) معيار خصائص الأمان بالتاريخ نفسه. يشرح [الدليل الفني التفصيلي](https://zatca.gov.sa/en/E-Invoicing/Introduction/Guidelines/Documents/E-invoicing-Detailed-Technical-Guideline.pdf) اختلاف المسارين: تخليص الفاتورة الضريبية القياسية قبل تسليمها، وتبليغ الفاتورة المبسطة خلال 24 ساعة.

يصف [دليل بوابة المطورين](https://zatca.gov.sa/en/E-Invoicing/Introduction/Guidelines/Documents/DEVELOPER-PORTAL-MANUAL.pdf) Sandbox كبيئة اختبار، لا كاعتماد أو قبول رسمي؛ وشهادات/CSID الاختبار لا تستخدم في النظام الأساسي. وتعرض [صفحة SDK الرسمية](https://sandbox.zatca.gov.sa/downloadSDK) أداة التحقق المحلية، وتذكر النسخة 3.4.8. اجتياز SDK أو Sandbox وحده لا يثبت اعتمادًا من ZATCA أو امتثالًا قانونيًا كاملًا.

لم يُعثر في المصدر على مولّد XML، أو توقيع XAdES، أو CSR/CSID/CCSID، أو واجهات Clearance وReporting. لم يُشغّل SDK ولم يُتصل ببوابة Sandbox أو أي خدمة ZATCA؛ لا يُنسب للمشروع تكامل أو اعتماد رسمي.

## التحقق والقيود

استخدمت الاختبارات Flutter 3.47.7 وDart 3.13.5، المطابقين لمسار إعداد الحزم المحلي:

- `flutter test --no-pub test/windows_database_setup_test.dart --reporter compact` — نجح الاختبار المستهدف؛ وهو يختبر فرع Windows وفتح SQLite عبر FFI على مضيف الاختبار، لا بناء Windows حقيقيًا.
- `flutter analyze --no-pub` — **No issues found**.
- `flutter test --no-pub --reporter compact` — **378 اختبارًا ناجحًا**، بما فيها الاختبارات السابقة والاختبار الجديد.

محاولة أولى باستخدام Flutter 3.50.1 لم تتوافق مع Flutter SDK المشار إليه في إعداد الحزم المحلي وأوقفت تحميل الاختبار داخل مصدر Flutter؛ أُعيد التحقق باستخدام Flutter 3.47.7 المطابق، ونجح التحليل ومجموع الاختبارات. ظهرت أثناء اختبارات PDF تحذيرات قائمة بأن خط Courier الافتراضي لا يدعم Unicode، ولم تفشل الاختبارات.

لم يُبن APK ولم يُختبر Android على جهاز فعلي؛ لا يوجد جهاز Android متصل، وكانت المساحة الحرة أقل من 1 GB، لذا تُرك البناء لتجنب استهلاك المساحة المتبقية. كذلك لم يُبن Windows ولم تُختبر الإضافات المكتبية على جهاز Windows. لذلك لا تعني نتائج التحليل والاختبارات المكتبية نجاح إصدار Android أو تشغيل Windows.

## الخطوات التالية

1. على جهاز Windows مجهز بـVisual Studio وWindows SDK، ابنِ التطبيق واختبر بدء التشغيل والبيانات والطباعة والملفات. قبل إعلان دعم Windows، عالج واجهات OCR والكاميرا والصوت غير المدعومة أو أخفها برسالة واضحة.
2. على المالك إعداد keystore آمن و`android/key.properties` محليًا أو أسرار CI المناسبة، ثم اختبار إصدار Release والتأكد من توقيعه الفعلي قبل التوزيع.
3. إذا كان المطلوب تكامل ZATCA للمرحلة الثانية، فليُنفّذ وفق المعايير الرسمية واختبارات SDK/Sandbox تحت حساب المالك، مع إبقاء نتيجة الاختبار منفصلة عن أي موافقة أو اعتماد رسمي.

انظر أيضًا إلى [خارطة التطوير](DEVELOPMENT_ROADMAP_AR.md) وسجل مصدر هذه الدفعة: أرشيف المرحلة السابعة المرفق SHA-256 `e3d9deeffe0f1e8b916cb808e560dcfd36b75e6f761d1ffc055200f7443baf6e`.
