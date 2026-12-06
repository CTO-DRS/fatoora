/// منظف التكرار: اكتشاف العملاء والأصناف المكررين ودمجهم بأمان.
///
/// المقارنة تعتمد التطبيع العربي (توحيد الهمزات والتاء المربوطة)
/// والمقارنة الضبابية للأسماء، مع مطابقة الأرقام والأكواد. الدمج نفسه
/// يُنفذ في قاعدة البيانات داخل معاملة واحدة مع إمكانية التراجع.
library;

import '../intelligence/text_utils.dart';
import '../models/catalog_item.dart';
import '../models/customer.dart';

/// زوج مكرر مقترح للدمج.
class DuplicatePair<T> {
  const DuplicatePair({
    required this.primary,
    required this.secondary,
    required this.score,
    required this.reasons,
  });

  /// السجل المرجعي (يبقى بعد الدمج).
  final T primary;

  /// السجل المكرر (يُدمج في المرجعي ثم يُحذف).
  final T secondary;

  /// درجة التشابه 0..1.
  final double score;

  /// أسباب الاكتشاف (للعرض).
  final List<String> reasons;
}

/// محرك كشف التكرار (نقي قابلة للاختبار).
class DedupEngine {
  DedupEngine._();

  /// مسافة تحرير بسيطة (نسبة التشابه 0..1) لأسماء قصيرة.
  static double similarity(String a, String b) {
    final na = normalizeArabic(a.trim());
    final nb = normalizeArabic(b.trim());
    if (na.isEmpty || nb.isEmpty) return 0;
    if (na == nb) return 1;
    // تشابه رمز البداية والنهاية كمؤشر خفيف.
    final la = na.length;
    final lb = nb.length;
    final maxLen = la > lb ? la : lb;
    // Levenshtein بسيط بصفين.
    var prev = List<int>.generate(lb + 1, (i) => i);
    var cur = List<int>.filled(lb + 1, 0);
    for (var i = 1; i <= la; i++) {
      cur[0] = i;
      for (var j = 1; j <= lb; j++) {
        final cost = na.codeUnitAt(i - 1) == nb.codeUnitAt(j - 1) ? 0 : 1;
        var v = prev[j - 1] + cost;
        final d1 = prev[j] + 1;
        if (d1 < v) v = d1;
        final d2 = cur[j - 1] + 1;
        if (d2 < v) v = d2;
        cur[j] = v;
      }
      final t = prev;
      prev = cur;
      cur = t;
    }
    final dist = prev[lb];
    return 1 - (dist / maxLen);
  }

  /// أرقام الهواتف المطبّعة (للمقارنة): أرقام فقط دون الأصفار البادئة.
  static String phoneKey(String phone) {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    var d = digits;
    // بادئة الدولة السعودية ثم الأصفار البادئة.
    if (d.startsWith('966') && d.length >= 12) {
      d = d.substring(3);
    }
    while (d.startsWith('0') && d.length > 7) {
      d = d.substring(1);
    }
    return d;
  }

  /// العملاء المكررون المقترحون (عتبة افتراضية 0.85).
  static List<DuplicatePair<CustomerRecord>> duplicateCustomers(
    List<CustomerRecord> customers, {
    double threshold = 0.85,
  }) {
    final out = <DuplicatePair<CustomerRecord>>[];
    final used = <int>{};
    for (var i = 0; i < customers.length; i++) {
      if (used.contains(i)) continue;
      for (var j = i + 1; j < customers.length; j++) {
        if (used.contains(j)) continue;
        final a = customers[i];
        final b = customers[j];
        final reasons = <String>[];
        var score = 0.0;
        final nameSim = similarity(a.name, b.name);
        if (nameSim >= threshold) {
          reasons.add('تشابه الاسم (${(nameSim * 100).round()}%)');
          score = nameSim;
        }
        final phoneA = phoneKey(a.phone);
        final phoneB = phoneKey(b.phone);
        if (phoneA.isNotEmpty && phoneA == phoneB) {
          reasons.add('تطابق رقم الهاتف');
          score = score < 0.95 ? 0.95 : score;
        }
        if (reasons.isNotEmpty) {
          out.add(
            DuplicatePair(
              primary: a,
              secondary: b,
              score: score,
              reasons: reasons,
            ),
          );
          used.add(j);
          break;
        }
      }
    }
    return out;
  }

  /// الأصناف المكررة المقترحة (الاسم أو الكود أو الباركود).
  static List<DuplicatePair<CatalogItemRecord>> duplicateItems(
    List<CatalogItemRecord> items, {
    double threshold = 0.9,
  }) {
    final out = <DuplicatePair<CatalogItemRecord>>[];
    final used = <int>{};
    for (var i = 0; i < items.length; i++) {
      if (used.contains(i)) continue;
      for (var j = i + 1; j < items.length; j++) {
        if (used.contains(j)) continue;
        final a = items[i];
        final b = items[j];
        final reasons = <String>[];
        var score = 0.0;
        final nameSim = similarity(a.name, b.name);
        if (nameSim >= threshold) {
          reasons.add('تشابه الاسم (${(nameSim * 100).round()}%)');
          score = nameSim;
        }
        if (a.code.trim().isNotEmpty &&
            a.code.trim().toLowerCase() == b.code.trim().toLowerCase()) {
          reasons.add('تطابق الكود');
          score = score < 0.95 ? 0.95 : score;
        }
        if (a.barcode.trim().isNotEmpty &&
            a.barcode.trim() == b.barcode.trim()) {
          reasons.add('تطابق الباركود');
          score = 1;
        }
        if (reasons.isNotEmpty) {
          out.add(
            DuplicatePair(
              primary: a,
              secondary: b,
              score: score,
              reasons: reasons,
            ),
          );
          used.add(j);
          break;
        }
      }
    }
    return out;
  }
}

/// خطة دمج قبل التنفيذ (لعرض أثر الدمج على المستخدم).
class MergePlan {
  const MergePlan({
    required this.kind,
    required this.keepId,
    required this.dropId,
    required this.dropName,
    required this.keepName,
    required this.mergedDocs,
    required this.mergedPayments,
    required this.mergedItems,
  });

  /// نوع الكيان: customer أو item.
  final String kind;
  final int keepId;
  final int dropId;
  final String keepName;
  final String dropName;

  /// عدد المستندات التي ستنتقل للسجل المرجعي.
  final int mergedDocs;

  /// عدد الدفعات المنقولة.
  final int mergedPayments;

  /// عدد الأسطر/السجلات المرجعية الأخرى.
  final int mergedItems;

  String get summary =>
      'سيُحتفظ بـ«$keepName» وينتقل إليه ${mergedDocs > 0 ? '$mergedDocs مستند' : 'لا مستندات'}'
      '${mergedPayments > 0 ? ' و$mergedPayments دفعة' : ''} ثم يُحذف «$dropName».';
}
