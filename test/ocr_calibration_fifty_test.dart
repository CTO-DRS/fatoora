/// حزام معايرة OCR العربي — 50 عينة واقعية (المرحلة 3 — المخاطرة 4).
///
/// تعكس العينات مخرجات ML Kit الحقيقية على فواتير عربية متنوعة
/// (بقالة، بناء، ملابس، مطاعم، صيدليات، قطع غيار، إلكترونيات…) مع
/// التشويش المعتاد: أرقام هندية/فارسية، فاصل عشري عربي ٫، فواصل
/// آلاف، ى/ي وة/ه، أعمدة مقلوبة، صفوف مكررة، أسطر ناقصة، أوقات
/// وتذييلات وأرقام هواتف.
///
/// يطبع تقرير دقة مقيساً لكل حقل ويقفل الحدود الدنيا كي لا تتراجع
/// المعايرة مستقبلاً. المحرك نفسه (ML Kit) لا يمكن تشغيله في بيئة
/// الاختبارات — هذه المعايرة تقيس طبقة التحليل النقية المشتركة.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/text_utils.dart';
import 'package:fatoora/scanning/ocr_parser.dart';
import 'package:fatoora/scanning/ocr_provider.dart';

/// سطر متوقع من العينة.
class _ExpLine {
  const _ExpLine(
    this.model, {
    this.qty,
    this.price,
    this.suspectAllowed = false,
    this.expectSuspect = false,
  });

  final String model;
  final double? qty;
  final double? price;
  final bool suspectAllowed;
  final bool expectSuspect;
}

/// عينة معايرة.
class _Sample {
  const _Sample(
    this.name,
    this.text, {
    this.client,
    this.supplier,
    this.invoiceNo,
    this.dateIso,
    this.total,
    this.vat,
    this.vatRate,
    this.discount,
    this.lines = const [],
    this.minSuspects = 0,
  });

  final String name;
  final String text;
  final String? client;
  final String? supplier;
  final String? invoiceNo;
  final String? dateIso;
  final double? total;
  final double? vat;
  final double? vatRate;
  final double? discount;
  final List<_ExpLine> lines;
  final int minSuspects;
}

const List<_Sample> kCalibrationSamples = [
  // ===== البقالة (1-5) =====
  _Sample(
    'بقالة قياسية بأرقام لاتينية',
    '''
فاتورة رقم: 1234
التاريخ: 2026/05/01
اسم العميل: مؤسسة النور
المورد: شركة التوريدات
الصنف  الكمية  السعر  الاجمالي
سكر أبيض 10 كيس 5 50
أرز بسمتي 5 12 60
الخصم: 5
ضريبة القيمة المضافة 15%: 15.75
الإجمالي النهائي: 120.75
''',
    client: 'مؤسسة النور',
    supplier: 'التوريدات',
    invoiceNo: '1234',
    dateIso: '2026-05-01',
    total: 120.75,
    vat: 15.75,
    vatRate: 15,
    discount: 5,
    lines: [
      _ExpLine('سكر أبيض', qty: 10, price: 5),
      _ExpLine('أرز بسمتي', qty: 5, price: 12),
    ],
  ),
  _Sample(
    'بقالة بأرقام هندية',
    '''
فاتورة رقم ٥٦٧٨
التاريخ ٠١/٠٥/٢٠٢٦ هـ
اسم العميل: أحمد عبدالله
دقيق ٢٠ كيس ١٢ ٢٤٠
سمن ٣ ٤٥ ١٣٥
الإجمالي ٣٧٥
''',
    client: 'أحمد عبدالله',
    invoiceNo: '5678',
    dateIso: '2026-05-01',
    total: 375,
    lines: [
      _ExpLine('دقيق', qty: 20, price: 12),
      _ExpLine('سمن', qty: 3, price: 45),
    ],
  ),
  _Sample(
    'بقالة بفواصل آلاف في الإجمالي',
    '''
رقم الفاتورة: F-2026-77
التاريخ: 01.05.2026
اسم العميل: شركة الواحة
دفاية 10 1,250.5 12,505
الإجمالي: 12,505
''',
    client: 'شركة الواحة',
    invoiceNo: 'F-2026-77',
    dateIso: '2026-05-01',
    total: 12505,
    lines: [_ExpLine('دفاية', qty: 10, price: 1250.5)],
  ),
  _Sample(
    'بقالة كبيرة بخمسة أصناف',
    '''
فاتورة رقم: 20260501-01
التاريخ: 2026/05/01
اسم العميل: بقالة الهدى
سكر 20 كيس 4.75 95
أرز 15 كيس 11 165
زيت 12 كرتون 28 336
شاي 8 باكت 9.5 76
ملح 10 باكت 1.5 15
الخصم: 12
ضريبة القيمة المضافة 15%: 101.25
الإجمالي النهائي: 776.25
''',
    client: 'بقالة الهدى',
    invoiceNo: '20260501-01',
    dateIso: '2026-05-01',
    total: 776.25,
    vat: 101.25,
    vatRate: 15,
    discount: 12,
    lines: [
      _ExpLine('سكر', qty: 20, price: 4.75),
      _ExpLine('أرز', qty: 15, price: 11),
      _ExpLine('زيت', qty: 12, price: 28),
      _ExpLine('شاي', qty: 8, price: 9.5),
      _ExpLine('ملح', qty: 10, price: 1.5),
    ],
  ),
  _Sample(
    'بقالة برأس جدول مكرر بين الصفوف',
    '''
فاتورة رقم: 1010
التاريخ: 2026/05/13
اسم العميل: بقالة السعادة
الصنف الكمية السعر الاجمالي
سكر 10 كيس 5 50
الصنف الكمية السعر الاجمالي
أرز 5 كيس 12 60
المجموع 110
''',
    client: 'بقالة السعادة',
    invoiceNo: '1010',
    dateIso: '2026-05-13',
    total: 110,
    lines: [
      _ExpLine('سكر', qty: 10, price: 5),
      _ExpLine('أرز', qty: 5, price: 12),
    ],
  ),
  // ===== مواد البناء (6-10) =====
  _Sample(
    'مواد بناء بقيم عشرية',
    '''
فاتورة ضريبية رقم 2026-1001
التاريخ: 2026/03/15
اسم العميل: مؤسسة البناء الحديث
إسمنت 50 كيس 12.5 625
حديد 2 طن 1250.5 2501
الضريبة 15%: 468.9
الإجمالي: 3594.9
''',
    client: 'البناء الحديث',
    invoiceNo: '2026-1001',
    dateIso: '2026-03-15',
    total: 3594.9,
    vat: 468.9,
    vatRate: 15,
    lines: [
      _ExpLine('إسمنت', qty: 50, price: 12.5),
      _ExpLine('حديد', qty: 2, price: 1250.5),
    ],
  ),
  _Sample(
    'مواد بناء بفاصل آلاف في الأسطر والإجمالي',
    '''
فاتورة رقم: 6622
التاريخ: 2026/02/25
اسم العميل: شركة الإنشاء
مضخة ماء 1 حبة 1,850 1,850
خلاط 2 قطعة 450 900
الضريبة 15%: 412.5
الإجمالي: 3,162.5
''',
    client: 'الإنشاء',
    invoiceNo: '6622',
    dateIso: '2026-02-25',
    total: 3162.5,
    vat: 412.5,
    vatRate: 15,
    lines: [
      _ExpLine('مضخة ماء', qty: 1, price: 1850),
      _ExpLine('خلاط', qty: 2, price: 450),
    ],
  ),
  _Sample(
    'مواد بناء بإجمالي قبل الضريبة',
    '''
فاتورة رقم: 3141
التاريخ: 2026/04/05
اسم العميل: شركة الخليج
طلاء 4 عبوة 60 240
فرشاة 6 قطعة 10 60
المجموع قبل الضريبة: 300
ضريبة القيمة المضافة 15%: 45
الإجمالي: 345
''',
    client: 'الخليج',
    invoiceNo: '3141',
    dateIso: '2026-04-05',
    total: 345,
    vat: 45,
    vatRate: 15,
    lines: [
      _ExpLine('طلاء', qty: 4, price: 60),
      _ExpLine('فرشاة', qty: 6, price: 10),
    ],
  ),
  _Sample(
    'مواد بناء بأسطر ناقصة',
    '''
اسم العميل: مؤسسة الريان
لبنة 5 كجم
جبس 10 كيس 3 30
الإجمالي 30
''',
    client: 'الريان',
    total: 30,
    lines: [
      _ExpLine('لبنة', qty: 5, suspectAllowed: true),
      _ExpLine('جبس', qty: 10, price: 3),
    ],
    minSuspects: 1,
  ),
  _Sample(
    'مواد بناء بصيغة أصفار صفحة',
    '''
فاتورة رقم: 8888
التاريخ: 2026/02/18
اسم العميل: شركة الأفق
--- صفحة 2 ---
إسمنت 30 كيس 11 330
بلوك 100 حبة 2 200
الإجمالي 530
''',
    client: 'الأفق',
    invoiceNo: '8888',
    dateIso: '2026-02-18',
    total: 530,
    lines: [
      _ExpLine('إسمنت', qty: 30, price: 11),
      _ExpLine('بلوك', qty: 100, price: 2),
    ],
  ),
  // ===== الملابس (11-14) =====
  _Sample(
    'ملابس بأرقام فارسية',
    '''
فاتورة رقم: ٤٥٠
التاريخ: 2026/04/02
اسم العميل: سارة أحمد
قميص ۱۲ قطعة ۲۵ ۳۰۰
بنطال ۸ حبة ۴۰ ۳۲۰
المجموع ۶۲۰
''',
    client: 'سارة أحمد',
    invoiceNo: '450',
    dateIso: '2026-04-02',
    total: 620,
    lines: [
      _ExpLine('قميص', qty: 12, price: 25),
      _ExpLine('بنطال', qty: 8, price: 40),
    ],
  ),
  _Sample(
    'ملابس بسعر قبل الكمية (اتفاق الأعمدة)',
    '''
فاتورة رقم: 5150
التاريخ: 2026/02/14
اسم العميل: محل الأناقة
ساعة 25 2 50
حزام 40 1 40
المجموع 90
''',
    client: 'محل الأناقة',
    invoiceNo: '5150',
    dateIso: '2026-02-14',
    total: 90,
    lines: [
      _ExpLine('ساعة', qty: 25, price: 2),
      _ExpLine('حزام', qty: 40, price: 1),
    ],
  ),
  _Sample(
    'ملابس باسم عميل يتضمن رقم هاتف',
    '''
فاتورة رقم: 7777
التاريخ: 2026/04/28
اسم العميل: أحمد الهاتف 0501234567
سكر 5 كيس 4 20
الإجمالي 20
''',
    client: 'أحمد الهاتف 0501234567',
    invoiceNo: '7777',
    dateIso: '2026-04-28',
    total: 20,
    lines: [_ExpLine('سكر', qty: 5, price: 4)],
  ),
  _Sample(
    'ملابس بخصم نسبة مئوية',
    '''
فاتورة رقم: 2299
التاريخ: 2026/05/10
اسم العميل: سعيد مبارك
ثلج 10 باكت 2 20
ماء 20 باكت 1.5 30
خصم 5٪
المجموع: 45
''',
    client: 'سعيد مبارك',
    invoiceNo: '2299',
    dateIso: '2026-05-10',
    total: 45,
    discount: 5,
    lines: [
      _ExpLine('ثلج', qty: 10, price: 2),
      _ExpLine('ماء', qty: 20, price: 1.5),
    ],
  ),
  // ===== المطاعم (15-18) =====
  _Sample(
    'مطعم بخصم نسبة',
    '''
فاتورة: 88
التاريخ 2026/05/12
العميل: أحمد
شاورما 3 25 75
عصير 6 10 60
الخصم 10%
المجموع: 125
''',
    client: 'أحمد',
    invoiceNo: '88',
    dateIso: '2026-05-12',
    total: 125,
    discount: 10,
    lines: [
      _ExpLine('شاورما', qty: 3, price: 25),
      _ExpLine('عصير', qty: 6, price: 10),
    ],
  ),
  _Sample(
    'مطعم كاشير نقدي بلا عميل',
    '''
فاتورة: 12
التاريخ: 2026/05/04
ماء 2 1.5 3
خبز 1 2 2
المجموع 5
''',
    invoiceNo: '12',
    dateIso: '2026-05-04',
    total: 5,
    lines: [
      _ExpLine('ماء', qty: 2, price: 1.5),
      _ExpLine('خبز', qty: 1, price: 2),
    ],
  ),
  _Sample(
    'مطعم بسطر وقت لا يتحول صنفاً',
    '''
فاتورة رقم: 1001
التاريخ: 2026/05/07
اسم العميل: كافيه الرفع
قهوة 5 عبوة 14 70
شاي 3 عبوة 8 24
الوقت: 14:30
الإجمالي 94
''',
    client: 'كافيه الرفع',
    invoiceNo: '1001',
    dateIso: '2026-05-07',
    total: 94,
    lines: [
      _ExpLine('قهوة', qty: 5, price: 14),
      _ExpLine('شاي', qty: 3, price: 8),
    ],
  ),
  _Sample(
    'مطعم بفاتورة ضريبية مبسطة',
    '''
فاتورة ضريبية مبسطة
رقم: 2026-3344
التاريخ: 2026/05/08
اسم العميل: مستهلك
كبسة 1 45 45
مشروب 2 10 20
الإجمالي: 65
''',
    client: 'مستهلك',
    invoiceNo: '2026-3344',
    dateIso: '2026-05-08',
    total: 65,
    lines: [
      _ExpLine('كبسة', qty: 1, price: 45),
      _ExpLine('مشروب', qty: 2, price: 10),
    ],
  ),
  // ===== الصيدليات (19-21) =====
  _Sample(
    'صيدلية بفاصل عشري عربي ٫',
    '''
فاتورة رقم 2231
التاريخ: ٠٢/٠٥/٢٠٢٦
اسم العميل: صيدلية الشفاء
بانادول ٤ شريط ١٢٫٥٠ ٥٠
فيتامين ٢ عبوة ٢٨٫٧٥ ٥٧٫٥
الإجمالي ١٠٧٫٥
''',
    client: 'صيدلية الشفاء',
    invoiceNo: '2231',
    dateIso: '2026-05-02',
    total: 107.5,
    lines: [
      _ExpLine('بانادول', qty: 4, price: 12.5),
      _ExpLine('فيتامين', qty: 2, price: 28.75),
    ],
  ),
  _Sample(
    'صيدلية بأسماء بريطانية مختلطة',
    '''
فاتورة رقم: EN-5566
التاريخ: 2026/03/12
اسم العميل: شركة GULF TRADING
Cables 5 قطعة 40 200
سوكت 8 قطعة 12 96
المجموع: 296
''',
    client: 'GULF TRADING',
    invoiceNo: 'EN-5566',
    dateIso: '2026-03-12',
    total: 296,
    lines: [
      _ExpLine('Cables', qty: 5, price: 40),
      _ExpLine('سوكت', qty: 8, price: 12),
    ],
  ),
  _Sample(
    'صيدلية بضريبة صفرية',
    '''
فاتورة رقم: 6969
التاريخ: 2026/03/19
اسم العميل: شركة معفاة
خدمة استشارة 1 500 500
الضريبة: 0
المجموع: 500
''',
    client: 'شركة معفاة',
    invoiceNo: '6969',
    dateIso: '2026-03-19',
    total: 500,
    vat: 0,
    lines: [_ExpLine('خدمة استشارة', qty: 1, price: 500)],
  ),
  // ===== قطع الغيار (22-25) =====
  _Sample(
    'قطع غيار بضريبة بلا نسبة',
    '''
فاتورة رقم: 778899
التاريخ: 2026/02/20
اسم العميل: ورشة الفهد
فلتر زيت 6 قطعة 15 90
بطارية 2 حبة 220 440
الضريبة: 79.5
المجموع النهائي: 609.5
''',
    client: 'ورشة الفهد',
    invoiceNo: '778899',
    dateIso: '2026-02-20',
    total: 609.5,
    vat: 79.5,
    lines: [
      _ExpLine('فلتر زيت', qty: 6, price: 15),
      _ExpLine('بطارية', qty: 2, price: 220),
    ],
  ),
  _Sample(
    'قطع غيار بأسماء موديلات رقمية ملتصقة',
    '''
فاتورة رقم: 4747
التاريخ: 2026/02/02
اسم العميل:مؤسسة سلام
سكر10 كيس 5 50
أرز5 كيس 12 60
الإجمالي110
''',
    client: 'مؤسسة سلام',
    invoiceNo: '4747',
    dateIso: '2026-02-02',
    total: 110,
    lines: [
      _ExpLine('سكر', qty: 10, price: 5),
      _ExpLine('أرز', qty: 5, price: 12),
    ],
  ),
  _Sample(
    'قطع غيار بموديل رقمي يحتاج مراجعة',
    '''
فاتورة رقم: POS-101
التاريخ: 2026/05/06
اسم العميل: عميل نقدي
كوكاكولا 330 مل 6 حبة 2.5 15
ماء 4 كيس 1 4
المجموع 19
''',
    client: 'عميل نقدي',
    invoiceNo: 'POS-101',
    dateIso: '2026-05-06',
    total: 19,
    lines: [
      _ExpLine('كوكاكولا', suspectAllowed: true, expectSuspect: true),
      _ExpLine('ماء', qty: 4, price: 1),
    ],
    minSuspects: 1,
  ),
  _Sample(
    'قطع غيار بعامل وساعات',
    '''
فاتورة رقم: 5858
التاريخ: 2026/04/15
اسم العميل: مؤسسة البناء
عامل يوم 3 أيام 150 450
ساعة إضافية 10 ساعة 25 250
الإجمالي 700
''',
    client: 'مؤسسة البناء',
    invoiceNo: '5858',
    dateIso: '2026-04-15',
    total: 700,
    lines: [
      _ExpLine('عامل يوم', qty: 3, price: 150),
      _ExpLine('ساعة إضافية', qty: 10, price: 25),
    ],
  ),
];

/// الجزء الثاني من العينات (26-50) — انظر الأسفل.
List<_Sample> get calibrationSamplesPart2 => [
  // ===== الإلكترونيات (26-29) =====
  _Sample(
    'إلكترونيات بمورد وعميل',
    '''
فاتورة رقم: INV-2026-42
التاريخ: 2026/04/18
المورد: شركة التقنية الرقمية
اسم العميل: مدرسة المستقبل
لابتوب 3 قطعة 2500 7500
ماوس 10 قطعة 25 250
ضريبة القيمة المضافة 15%: 1162.5
الإجمالي الكلي: 8912.5
''',
    client: 'مدرسة المستقبل',
    supplier: 'التقنية الرقمية',
    invoiceNo: 'INV-2026-42',
    dateIso: '2026-04-18',
    total: 8912.5,
    vat: 1162.5,
    vatRate: 15,
    lines: [
      _ExpLine('لابتوب', qty: 3, price: 2500),
      _ExpLine('ماوس', qty: 10, price: 25),
    ],
  ),
  _Sample(
    'إلكترونيات متجر إلكتروني بتوصيل',
    '''
فاتورة رقم: WEB-2026-0912
التاريخ: 2026/04/25
اسم العميل: نورة القحطاني
كرسي مكتب دوارة 1 قطعة 750 750
مكتب خشبي 1 قطعة 1,200 1,200
توصيل 1 50 50
الإجمالي: 2,000
''',
    client: 'نورة القحطاني',
    invoiceNo: 'WEB-2026-0912',
    dateIso: '2026-04-25',
    total: 2000,
    lines: [
      _ExpLine('كرسي مكتب دوارة', qty: 1, price: 750),
      _ExpLine('مكتب خشبي', qty: 1, price: 1200),
      _ExpLine('توصيل', qty: 1, price: 50),
    ],
  ),
  _Sample(
    'إلكترونيات بفواصل آلاف هندية ٬',
    '''
فاتورة رقم ٤٤٣٢
التاريخ: ٠١/٠٦/٢٠٢٦
اسم العميل: شركة الربع الخالي
مكيف ٤ وحدة ١٬٢٥٠ ٥٬٠٠٠
ثلاجة ٢ وحدة ٢٬٣٠٠ ٤٬٦٠٠
الإجمالي ٩٬٦٠٠
''',
    client: 'الربع الخالي',
    invoiceNo: '4432',
    dateIso: '2026-06-01',
    total: 9600,
    lines: [
      _ExpLine('مكيف', qty: 4, price: 1250),
      _ExpLine('ثلاجة', qty: 2, price: 2300),
    ],
  ),
  _Sample(
    'إلكترونيات بمبلغ إجمالي بصيغة أخرى',
    '''
فاتورة رقم: 6161
التاريخ: 2026/01/25
اسم العميل: خالد العتيبي
دفتر 10 قطعة 3 30
قلم 20 قطعة 1 20
المبلغ الإجمالي: 50
''',
    client: 'خالد العتيبي',
    invoiceNo: '6161',
    dateIso: '2026-01-25',
    total: 50,
    lines: [
      _ExpLine('دفتر', qty: 10, price: 3),
      _ExpLine('قلم', qty: 20, price: 1),
    ],
  ),
  // ===== الأثاث والقرطاسية (30-33) =====
  _Sample(
    'أثاث بضريبة بين قوسين',
    '''
فاتورة رقم: 1212
التاريخ: 2026/03/25
اسم العميل: شركة النخيل
خشب 5 لوح 200 1000
مسامير 10 علبة 8 80
ضريبة القيمة المضافة (15%): 162
الإجمالي النهائي: 1242
''',
    client: 'شركة النخيل',
    invoiceNo: '1212',
    dateIso: '2026-03-25',
    total: 1242,
    vat: 162,
    vatRate: 15,
    lines: [
      _ExpLine('خشب', qty: 5, price: 200),
      _ExpLine('مسامير', qty: 10, price: 8),
    ],
  ),
  _Sample(
    'قرطاسية بعمود إجمالي مفقود',
    '''
فاتورة رقم: 9191
التاريخ: 2026/02/26
اسم العميل: عادل الحربي
أقلام 12 3
دفاتر 6 9
المجموع 90
''',
    client: 'عادل الحربي',
    invoiceNo: '9191',
    dateIso: '2026-02-26',
    total: 90,
    lines: [
      _ExpLine('أقلام', qty: 12, price: 3),
      _ExpLine('دفاتر', qty: 6, price: 9),
    ],
  ),
  _Sample(
    'قرطاسية بعنصر واحد فقط',
    '''
فاتورة رقم: 1313
التاريخ: 2026/05/14
اسم العميل: أحمد
خدمة تنظيف 2 300 600
الإجمالي 600
''',
    client: 'أحمد',
    invoiceNo: '1313',
    dateIso: '2026-05-14',
    total: 600,
    lines: [_ExpLine('خدمة تنظيف', qty: 2, price: 300)],
  ),
  _Sample(
    'قرطاسية بأسطر عددين فقط بلا إجمالي',
    '''
اسم العميل: نواف
ملف 20 5
ورق 10 3
''',
    client: 'نواف',
    lines: [
      _ExpLine('ملف', qty: 20, price: 5),
      _ExpLine('ورق', qty: 10, price: 3),
    ],
  ),
  // ===== الخضار والمواشي (34-36) =====
  _Sample(
    'خضار بكميات عشرية',
    '''
التاريخ: 2026/05/03
اسم العميل: مطعم الأصيل
طماطم 12.5 كجم 3 37.5
بطاطس 20 كجم 2.5 50
الإجمالي 87.5
''',
    client: 'مطعم الأصيل',
    dateIso: '2026-05-03',
    total: 87.5,
    lines: [
      _ExpLine('طماطم', qty: 12.5, price: 3),
      _ExpLine('بطاطس', qty: 20, price: 2.5),
    ],
  ),
  _Sample(
    'مواشي بترقيم صفوف هندي',
    '''
فاتورة رقم: 4545
التاريخ: 2026/03/30
اسم العميل: محمد بن سالم
١. سكر ٥ كيس ٤ ٢٠
٢. أرز ٣ كيس ١١ ٣٣
الإجمالي ٥٣
''',
    client: 'محمد بن سالم',
    invoiceNo: '4545',
    dateIso: '2026-03-30',
    total: 53,
    lines: [
      _ExpLine('سكر', qty: 5, price: 4),
      _ExpLine('أرز', qty: 3, price: 11),
    ],
  ),
  _Sample(
    'خضار بمورد فقط بلا عميل',
    '''
فاتورة رقم: 7070
التاريخ: 2026/05/11
المورد: مؤسسة التجهيزات
كرتون ماء 20 درزن 12 240
المجموع 240
''',
    supplier: 'التجهيزات',
    invoiceNo: '7070',
    dateIso: '2026-05-11',
    total: 240,
    lines: [_ExpLine('كرتون ماء', qty: 20, price: 12)],
  ),
  // ===== ضوضاء التذييل والتكرار (37-40) =====
  _Sample(
    'تذييل بأعداد لا تتحول أصنافاً',
    '''
فاتورة رقم: 1616
التاريخ: 2026/05/15
اسم العميل: شركة التميز
شاي 4 علبة 8 32
سكر 2 كيس 6 12
عدد الأصناف: 2
البنود: 6
شكراً لزيارتكم
المجموع: 44
''',
    client: 'شركة التميز',
    invoiceNo: '1616',
    dateIso: '2026-05-15',
    total: 44,
    lines: [
      _ExpLine('شاي', qty: 4, price: 8),
      _ExpLine('سكر', qty: 2, price: 6),
    ],
  ),
  _Sample(
    'صفوف مكررة تُعلَّم للمراجعة',
    '''
اسم العميل: أحمد
سكر 10 5 50
سكر 10 5 50
الإجمالي 50
''',
    client: 'أحمد',
    total: 50,
    lines: [
      _ExpLine('سكر', qty: 10, price: 5),
      _ExpLine(
        'سكر',
        qty: 10,
        price: 5,
        suspectAllowed: true,
        expectSuspect: true,
      ),
    ],
    minSuspects: 1,
  ),
  _Sample(
    'صفوف متشابهة غير مكررة',
    '''
اسم العميل: أحمد
سكر 10 كيس 5 50
سكر 12 كيس 5 60
المجموع 110
''',
    client: 'أحمد',
    total: 110,
    lines: [
      _ExpLine('سكر', qty: 10, price: 5),
      _ExpLine('سكر', qty: 12, price: 5),
    ],
  ),
  _Sample(
    'فواصل مبلطة بين الأعمدة',
    '''
فاتورة رقم: 3434
التاريخ: 2026/03/22
اسم العميل: مؤسسة المزين
سكر | 10 | كيس | 5 | 50
أرز | 5 | كيس | 12 | 60
المجموع: 110
''',
    client: 'مؤسسة المزين',
    invoiceNo: '3434',
    dateIso: '2026-03-22',
    total: 110,
    lines: [
      _ExpLine('سكر', qty: 10, price: 5),
      _ExpLine('أرز', qty: 5, price: 12),
    ],
  ),
  // ===== حالات خاصة (41-50) =====
  _Sample(
    'إجمالي قبل الخصم لا يُقرأ خصماً',
    '''
فاتورة رقم: 901
التاريخ: 2026/04/09
اسم العميل: أحمد الشمري
مروحة 3 قطعة 100 300
الإجمالي قبل الخصم: 300
الخصم: 30
الإجمالي النهائي: 270
''',
    client: 'أحمد الشمري',
    invoiceNo: '901',
    dateIso: '2026-04-09',
    total: 270,
    discount: 30,
    lines: [_ExpLine('مروحة', qty: 3, price: 100)],
  ),
  _Sample(
    'فاتورة إنجليزية الترويسة',
    '''
Invoice No: 9012
Date: 2026/05/05
اسم العميل: خالد
شاي 4 علبة 8 32
سكر 2 كيس 6 12
Total: 44
''',
    client: 'خالد',
    invoiceNo: '9012',
    dateIso: '2026-05-05',
    total: 44,
    lines: [
      _ExpLine('شاي', qty: 4, price: 8),
      _ExpLine('سكر', qty: 2, price: 6),
    ],
  ),
  _Sample(
    'مصاريف بلا أصناف',
    '''
فاتورة رقم: 908
التاريخ: 2026/05/02
إيجار المحل
المجموع: 2000
''',
    invoiceNo: '908',
    dateIso: '2026-05-02',
    total: 2000,
    lines: [],
  ),
  _Sample(
    'أسعار عشرية مقيسة',
    '''
فاتورة رقم: 8080
التاريخ: 2026/04/22
اسم العميل: صالون الجمال
شامبو 5 عبوة 18.50 92.50
صابون 10 قطعة 3.25 32.50
الإجمالي: 125
''',
    client: 'صالون الجمال',
    invoiceNo: '8080',
    dateIso: '2026-04-22',
    total: 125,
    lines: [
      _ExpLine('شامبو', qty: 5, price: 18.5),
      _ExpLine('صابون', qty: 10, price: 3.25),
    ],
  ),
  _Sample(
    'فاتورة نقدي سريع بضريبة',
    '''
فاتورة رقم: 4747
التاريخ: 2026/04/20
اسم العميل: عميل نقدي
ماء 2 1.5 3
خبز 1 2 2
ضريبة القيمة المضافة 15%: 0.75
الإجمالي: 5.75
''',
    client: 'عميل نقدي',
    invoiceNo: '4747',
    dateIso: '2026-04-20',
    total: 5.75,
    vat: 0.75,
    vatRate: 15,
    lines: [
      _ExpLine('ماء', qty: 2, price: 1.5),
      _ExpLine('خبز', qty: 1, price: 2),
    ],
  ),
  _Sample(
    'فاتورة آجل بملاحظة سداد',
    '''
فاتورة رقم: 6200
التاريخ: 2026/05/09
اسم العميل: مؤسسة الوفاء
أرز 10 كيس 12 120
سكر 5 كيس 5 25
آجل 15 يوماً
الإجمالي 145
''',
    client: 'مؤسسة الوفاء',
    invoiceNo: '6200',
    dateIso: '2026-05-09',
    total: 145,
    lines: [
      _ExpLine('أرز', qty: 10, price: 12),
      _ExpLine('سكر', qty: 5, price: 5),
    ],
  ),
  _Sample(
    'فاتورة برقم صف هندي مع فواصل',
    '''
فاتورة رقم: 3434
التاريخ: 2026/03/22
اسم العميل: مؤسسة المزين
٣- طماطم ١٠ كجم ٢٫٥ ٢٥
٤- بصل ٨ كجم ٣ ٢٤
الإجمالي ٤٩
''',
    client: 'مؤسسة المزين',
    invoiceNo: '3434',
    dateIso: '2026-03-22',
    total: 49,
    lines: [
      _ExpLine('طماطم', qty: 10, price: 2.5),
      _ExpLine('بصل', qty: 8, price: 3),
    ],
  ),
  _Sample(
    'فاتورة بأسطر مزدوجة المسافات',
    '''
فاتورة رقم:   5566
التاريخ:   2026/01/11
اسم العميل:   شركة الصفوة
كابل نحاسي 3 لفة 180 540
قاطع 10 قطعة 25 250
ملاحظات: تسليم يوم الخميس
الإجمالي 790
''',
    client: 'شركة الصفوة',
    invoiceNo: '5566',
    dateIso: '2026-01-11',
    total: 790,
    lines: [
      _ExpLine('كابل نحاسي', qty: 3, price: 180),
      _ExpLine('قاطع', qty: 10, price: 25),
    ],
  ),
  _Sample(
    'فاتورة بفارسي مختلط لاتيني',
    '''
فاتورة رقم: 1515
التاريخ: 2026/04/01
اسم العميل: تركي الدوسري
سجاد ۳ متر 85 255
ستارة 5 قطعة 120 600
المجموع 855
''',
    client: 'تركي الدوسري',
    invoiceNo: '1515',
    dateIso: '2026-04-01',
    total: 855,
    lines: [
      _ExpLine('سجاد', qty: 3, price: 85),
      _ExpLine('ستارة', qty: 5, price: 120),
    ],
  ),
  _Sample(
    'فاتورة ضريبية كاملة مثالية',
    '''
فاتورة ضريبية
رقم الفاتورة: FTR-2026-0001
التاريخ: 2026/05/16
اسم العميل: شركة الرياض للتوريدات
المورد: مؤسسة الإمداد
الصنف الكمية الوحدة السعر الإجمالي
سكر أبيض 25 كيس 4.5 112.5
أرز بسمتي 10 كيس 13.5 135
زيت ذرة 6 كرتون 32 192
الخصم: 11.5
ضريبة القيمة المضافة 15%: 64.2
الإجمالي النهائي: 492.2
شكراً لتعاملكم معنا
''',
    client: 'الرياض للتوريدات',
    supplier: 'الإمداد',
    invoiceNo: 'FTR-2026-0001',
    dateIso: '2026-05-16',
    total: 492.2,
    vat: 64.2,
    vatRate: 15,
    discount: 11.5,
    lines: [
      _ExpLine('سكر أبيض', qty: 25, price: 4.5),
      _ExpLine('أرز بسمتي', qty: 10, price: 13.5),
      _ExpLine('زيت ذرة', qty: 6, price: 32),
    ],
  ),
];

List<_Sample> get _allSamples => [
  ...kCalibrationSamples,
  ...calibrationSamplesPart2,
];

bool _matchLine(OcrLine a, _ExpLine e) {
  final an = normalizeArabic(a.model);
  final en = normalizeArabic(e.model);
  final nameOk = an.contains(en) || en.contains(an);
  final qtyOk =
      e.qty == null ||
      (a.quantity != null && (a.quantity! - e.qty!).abs() < 0.011);
  final priceOk =
      e.price == null ||
      (a.price != null && (a.price! - e.price!).abs() < 0.011);
  final suspectOk = e.expectSuspect
      ? a.suspect
      : (e.suspectAllowed || !a.suspect);
  return nameOk && qtyOk && priceOk && suspectOk;
}

void main() {
  final samples = _allSamples;

  test('حجم حزام المعايرة 50 عينة', () {
    expect(samples.length, 50, reason: 'حزام المعايرة يجب أن يبقى 50 عينة');
  });

  test('تقرير المعايرة المقيس — الحقول والأسطر', () {
    final fieldHits = <String, int>{};
    final fieldTries = <String, int>{};
    var lineExpected = 0;
    var lineMatched = 0;
    var suspectTotal = 0;
    final failures = <String>[];

    void hit(String field, bool ok, String sampleName) {
      fieldTries[field] = (fieldTries[field] ?? 0) + 1;
      if (ok) {
        fieldHits[field] = (fieldHits[field] ?? 0) + 1;
      } else {
        failures.add('$sampleName — فشل حقل: $field');
      }
    }

    for (final s in samples) {
      final d = OcrInvoiceParser.parse(s.text);
      suspectTotal += d.lines.where((l) => l.suspect).length;

      if (s.client != null) {
        // الاسم الملتقط قد يشمل البادئة التجارية («مؤسسة»/«شركة») — نطابق بالاحتواء.
        hit(
          'اسم العميل',
          normalizeArabic(d.clientName).contains(normalizeArabic(s.client!)),
          s.name,
        );
      }
      if (s.supplier != null) {
        hit(
          'المورد',
          normalizeArabic(
            d.supplierName,
          ).contains(normalizeArabic(s.supplier!)),
          s.name,
        );
      }
      if (s.invoiceNo != null) {
        hit('رقم الفاتورة', d.invoiceNumber == s.invoiceNo, s.name);
      }
      if (s.dateIso != null) {
        hit('التاريخ', d.dateIso == s.dateIso, s.name);
      }
      if (s.total != null) {
        hit(
          'الإجمالي',
          d.total != null && (d.total! - s.total!).abs() < 0.011,
          s.name,
        );
      }
      if (s.vat != null) {
        hit(
          'الضريبة',
          d.vatAmount != null && (d.vatAmount! - s.vat!).abs() < 0.011,
          s.name,
        );
      }
      if (s.vatRate != null) {
        hit(
          'نسبة الضريبة',
          d.vatRate != null && (d.vatRate! - s.vatRate!).abs() < 0.011,
          s.name,
        );
      }
      if (s.discount != null) {
        hit(
          'الخصم',
          d.discount != null && (d.discount! - s.discount!).abs() < 0.011,
          s.name,
        );
      }

      final pool = List<OcrLine>.of(d.lines);
      for (final e in s.lines) {
        lineExpected++;
        final idx = pool.indexWhere((a) => _matchLine(a, e));
        if (idx >= 0) {
          lineMatched++;
          pool.removeAt(idx);
        } else {
          failures.add(
            '${s.name} — سطر غير مُطابَق: "${e.model}" '
            '(qty=${e.qty}, price=${e.price}, suspect=${e.expectSuspect})',
          );
        }
      }
      if (d.lines.where((l) => l.suspect).length < s.minSuspects) {
        failures.add('${s.name} — صفوف مشبوهة أقل من المتوقع');
      }
    }

    // تقرير مقيس يظهر في مخرجات flutter test.
    final report = StringBuffer()
      ..writeln('============ تقرير معايرة OCR (50 عينة) ============');
    for (final f in fieldTries.keys) {
      final h = fieldHits[f] ?? 0;
      final t = fieldTries[f] ?? 0;
      report.writeln('$f: $h/$t (${(h / t * 100).toStringAsFixed(0)}%)');
    }
    report
      ..writeln(
        'أسطر الأصناف: $lineMatched/$lineExpected '
        '${(lineMatched / lineExpected * 100).toStringAsFixed(0)}%',
      )
      ..writeln('صفوف علّمها المحلل للمراجعة: $suspectTotal')
      ..writeln('====================================================');
    // ignore: avoid_print
    print(report);

    // حدود دنيا مقيسة — لا يجوز تراجع المعايرة.
    double acc(String f) => (fieldHits[f] ?? 0) / (fieldTries[f] ?? 1);
    expect(acc('الإجمالي'), greaterThanOrEqualTo(0.92), reason: 'دقة الإجمالي');
    expect(acc('التاريخ'), greaterThanOrEqualTo(0.90), reason: 'دقة التاريخ');
    expect(
      acc('رقم الفاتورة'),
      greaterThanOrEqualTo(0.85),
      reason: 'دقة رقم الفاتورة',
    );
    expect(
      acc('اسم العميل'),
      greaterThanOrEqualTo(0.85),
      reason: 'دقة اسم العميل',
    );
    expect(acc('الضريبة'), greaterThanOrEqualTo(0.90), reason: 'دقة الضريبة');
    expect(
      lineMatched / lineExpected,
      greaterThanOrEqualTo(0.85),
      reason: 'دقة أسطر الأصناف',
    );

    // أي عينة فشلت تُطبع لتحديد موضع الخلل بسرعة.
    expect(failures, isEmpty, reason: failures.join('\n'));
  });

  test('جودة القراءة عالية للعينات المثالية', () {
    final ideal = samples.where(
      (s) => s.minSuspects == 0 && s.lines.length >= 2,
    );
    for (final s in ideal.take(10)) {
      final d = OcrInvoiceParser.parse(s.text);
      final q = OcrQuality.score(d);
      expect(q, greaterThan(0.5), reason: '${s.name}: جودة $q');
    }
  });
}
