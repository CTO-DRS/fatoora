/// مصنف المصروفات التلقائي: قواعد عربية + تعلم من تصحيحات المستخدم.
///
/// التصنيف اليدوي دائماً متاح ويأخذ الأولوية؛ التعلم يسجل العنوان
/// المطبع ← التصنيف المصحح ويعيد اقتراحه لاحقاً بثقة أعلى.
library;

import '../intelligence/text_utils.dart';

/// نتيجة التصنيف مع الثقة (لا تُعتمد تلقائياً بثقة منخفضة).
class ExpenseClassification {
  const ExpenseClassification({
    required this.category,
    required this.confidence,
    required this.source,
  });

  final String category;
  final double confidence;
  final String source; // rule | learned | fallback
}

class ExpenseClassifier {
  ExpenseClassifier._();

  /// قواعد الكلمات المفتاحية العربية (الترتيب مهم: الأدق أولاً).
  static const Map<String, List<String>> _rules = {
    'رواتب وأجور': [
      'راتب',
      'رواتب',
      'أجور',
      'اجور',
      'مكافأة',
      'عامل',
      'موظف',
      'عاملات',
    ],
    'إيجارات': ['إيجار', 'ايجار', 'مستأجر', 'مغزا'],
    'كهرباء ومياه': [
      'كهرباء',
      'فاتورة الكهرباء',
      'مياه',
      'ماء',
      'أعصاب',
      'استثمار',
    ],
    'اتصالات وإنترنت': [
      'اتصالات',
      'موبايل',
      'جوال',
      'فاتورة الجوال',
      'إنترنت',
      'انترنت',
      'شبكة',
      'STC',
      'stc',
      'موبايلي',
      'زين',
    ],
    'نقل ومواصلات': [
      'مواصلات',
      'نقل',
      'أجرة',
      'أجير',
      'تاكسي',
      'عربية',
      'شحن داخلي',
    ],
    'وقود': ['وقود', 'بنزين', 'ديزل', 'محطة'],
    'صيانة': ['صيانة', 'إصلاح', 'اصلاح', 'ميكانيك', 'كهربائي', 'سباك'],
    'قرطاسية ومستلزمات': ['قرطاسية', 'ورق', 'طباعة', 'أقلام', 'حبر'],
    'تغليف وتعبئة': [
      'تغليف',
      'تعبئة',
      'أكياس',
      'اكياس',
      'نايلون',
      'كرتون تعبئة',
      'شرائط',
    ],
    'ضيافة': ['ضيافة', 'قهوة', 'شاي', 'ماء ضيافة', 'بوفيه'],
    'دعاية وإعلان': ['دعاية', 'إعلان', 'اعلان', 'تسويق', 'بنر', 'لوحة'],
    'رسوم حكومية': ['رسوم', 'بلدية', 'رخصة', 'سجل تجاري', 'جواز', 'تعاقد'],
    'ضرائب': ['ضريبة', 'زكاة', 'فاتورة ضريبية'],
    'شحن وتوصيل': ['شحن', 'توصيل', 'بريد', 'تدويل', 'حاوية'],
  };

  /// تصنيف بعنوان وملاحظة، مع التصنيف المتعلَّم أولاً.
  ///
  /// [learnedCategory] يُمرر من قاعدة البيانات (expense_learn).
  static ExpenseClassification classify(
    String title, {
    String note = '',
    String? learnedCategory,
  }) {
    final text = normalizeArabic('$title $note'.trim());
    if (text.isEmpty) {
      return const ExpenseClassification(
        category: 'أخرى',
        confidence: 0,
        source: 'fallback',
      );
    }
    if (learnedCategory != null && learnedCategory.isNotEmpty) {
      return ExpenseClassification(
        category: learnedCategory,
        confidence: 0.9,
        source: 'learned',
      );
    }
    // مطابقة القواعد على النص المطبع.
    var best = ('', 0.0);
    for (final entry in _rules.entries) {
      for (final kw in entry.value) {
        final k = normalizeArabic(kw);
        if (k.isEmpty) continue;
        if (text.contains(k)) {
          // الثقة تبدأ من 0.6 لوجود قاعدة صريحة وترتفع بطول الكلمة.
          final conf = (0.6 + 0.35 * (k.length / text.length)).clamp(0.6, 0.95);
          if (conf > best.$2) {
            best = (entry.key, conf);
          }
        }
      }
    }
    if (best.$2 > 0) {
      return ExpenseClassification(
        category: best.$1,
        confidence: best.$2,
        source: 'rule',
      );
    }
    return const ExpenseClassification(
      category: 'أخرى',
      confidence: 0.2,
      source: 'fallback',
    );
  }

  /// هل التصنيف الآلي موثوق بما يكفي للاعتماد المبدئي؟ (مع بقاء التعديل يدوياً)
  static bool isConfident(ExpenseClassification c) =>
      c.confidence >= 0.5 && c.category != 'أخرى';
}
