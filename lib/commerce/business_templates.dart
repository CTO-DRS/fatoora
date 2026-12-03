/// قوالب أنشطة جاهزة: أصناف نموذجية بوحداتها تُضاف للكتالوج دفعة واحدة
/// (بلا أسعار؛ يضبطها المستخدم). نقي دون Flutter وقابل للاختبار.
library;

class TemplateItem {
  const TemplateItem(this.name, this.unit);
  final String name;
  final String unit;
}

class BusinessTemplate {
  const BusinessTemplate({
    required this.id,
    required this.title,
    required this.items,
  });
  final String id;
  final String title;
  final List<TemplateItem> items;
}

const List<BusinessTemplate> kBusinessTemplates = <BusinessTemplate>[
  BusinessTemplate(
    id: 'grocery',
    title: 'بقالة وتموينات',
    items: [
      TemplateItem('أرز', 'كيس'),
      TemplateItem('سكر', 'كيس'),
      TemplateItem('زيت طبخ', 'عبوة'),
      TemplateItem('شاي', 'علبة'),
      TemplateItem('مياه شرب', 'كرتون'),
      TemplateItem('حليب', 'علبة'),
    ],
  ),
  BusinessTemplate(
    id: 'accessories',
    title: 'هدايا وإكسسوارات',
    items: [
      TemplateItem('أساور', 'حبة'),
      TemplateItem('خواتم', 'حبة'),
      TemplateItem('مرايا', 'درزن'),
      TemplateItem('مباخر', 'حبة'),
      TemplateItem('ترامس', 'حبة'),
    ],
  ),
  BusinessTemplate(
    id: 'services',
    title: 'خدمات وصيانة',
    items: [
      TemplateItem('أجرة يد', 'ساعة'),
      TemplateItem('زيارة فنية', 'زيارة'),
      TemplateItem('فحص وتشخيص', 'مرة'),
      TemplateItem('قطع غيار', 'قطعة'),
    ],
  ),
  BusinessTemplate(
    id: 'restaurant',
    title: 'مطعم وكافيه',
    items: [
      TemplateItem('قهوة', 'كوب'),
      TemplateItem('شاي', 'كوب'),
      TemplateItem('وجبة رئيسية', 'وجبة'),
      TemplateItem('عصير', 'كوب'),
      TemplateItem('حلى', 'حبة'),
    ],
  ),
  BusinessTemplate(
    id: 'construction',
    title: 'مقاولات ومواد بناء',
    items: [
      TemplateItem('أسمنت', 'كيس'),
      TemplateItem('حديد تسليح', 'طن'),
      TemplateItem('رمل', 'متر مكعب'),
      TemplateItem('بلاط', 'متر مربع'),
      TemplateItem('دهان', 'جالون'),
    ],
  ),
  BusinessTemplate(
    id: 'pharmacy',
    title: 'صيدلية ومستلزمات طبية',
    items: [
      TemplateItem('مسكن ألم', 'علبة'),
      TemplateItem('مضاد حيوي', 'علبة'),
      TemplateItem('فيتامينات', 'علبة'),
      TemplateItem('معدات ضغط', 'جهاز'),
      TemplateItem('كمامات طبية', 'علبة'),
      TemplateItem('معقم يدين', 'عبوة'),
      TemplateItem('ضمادات', 'علبة'),
    ],
  ),
  BusinessTemplate(
    id: 'electronics',
    title: 'إلكترونيات وقطع',
    items: [
      TemplateItem('هاتف ذكي', 'جهاز'),
      TemplateItem('شاحن', 'قطعة'),
      TemplateItem('سماعة بلوتوث', 'قطعة'),
      TemplateItem('كابل USB', 'قطعة'),
      TemplateItem('باور بانك', 'جهاز'),
      TemplateItem('ذاكرة فلاش', 'قطعة'),
      TemplateItem('حافظة هاتف', 'قطعة'),
    ],
  ),
  BusinessTemplate(
    id: 'clothing',
    title: 'ملابس وأقمشة',
    items: [
      TemplateItem('قميص رجالي', 'حبة'),
      TemplateItem('ثوب نسائي', 'حبة'),
      TemplateItem('بنطال', 'حبة'),
      TemplateItem('طقم أطفال', 'طقم'),
      TemplateItem('شال', 'حبة'),
      TemplateItem('حذاء', 'زوج'),
      TemplateItem('حجاب', 'حبة'),
    ],
  ),
  BusinessTemplate(
    id: 'bakery',
    title: 'مخبز وحلويات',
    items: [
      TemplateItem('خبر فرنسي', 'رغيف'),
      TemplateItem('كعك', 'حبة'),
      TemplateItem('كيك', 'قالب'),
      TemplateItem('معمول', 'علبة'),
      TemplateItem('بقسماط', 'علبة'),
      TemplateItem('فطائر', 'حبة'),
    ],
  ),
  BusinessTemplate(
    id: 'stationery',
    title: 'قرطاسية ومكتبة',
    items: [
      TemplateItem('دفتر', 'دفتر'),
      TemplateItem('قلم جاف', 'علبة'),
      TemplateItem('ورق A4', 'رزمة'),
      TemplateItem('مجلد', 'حبة'),
      TemplateItem('حبر طابعة', 'عبوة'),
      TemplateItem('مسطرة', 'حبة'),
      TemplateItem('مقص', 'حبة'),
    ],
  ),
];

/// أسماء القالب غير الموجودة في الكتالوج (مقارنة بلا حساسية للحالة).
List<TemplateItem> missingFromCatalog(
  BusinessTemplate t,
  Iterable<String> existingNames,
) {
  final have = existingNames.map((e) => e.trim().toLowerCase()).toSet();
  return t.items
      .where((i) => !have.contains(i.name.trim().toLowerCase()))
      .toList();
}
