/// أدوات معالجة النصوص العربية والمطابقة الضبابية — Dart خالص بلا أي
/// اعتماد خارجي (تستخدم أيضاً في اختبارات الوحدة دون Flutter).
library;

const Map<String, String> _arabicDigits = {
  '٠': '0',
  '١': '1',
  '٢': '2',
  '٣': '3',
  '٤': '4',
  '٥': '5',
  '٦': '6',
  '٧': '7',
  '٨': '8',
  '٩': '9',
  '۰': '0',
  '۱': '1',
  '۲': '2',
  '۳': '3',
  '۴': '4',
  '۵': '5',
  '۶': '6',
  '۷': '7',
  '۸': '8',
  '۹': '9',
};

/// يستبدل الأرقام العربية (٠-٩) والفارسية (۰-۹) بالأرقام اللاتينية.
String normalizeDigits(String input) {
  final buffer = StringBuffer();
  for (final ch in input.runes) {
    final c = String.fromCharCode(ch);
    buffer.write(_arabicDigits[c] ?? c);
  }
  return buffer.toString();
}

/// تطبيع النص العربي للمقارنة الذكية:
/// 1) توحيد الأرقام العربية/الفارسية.
/// 2) حذف التشكيل (الفتحة والضم والكسر والسكون والمد) والتطويل (ـ).
/// 3) توحيد الألف (أ إ آ ٱ -> ا) والياء (ى -> ي) والتاء المربوطة (ة -> ه)
///    والهمزات المتوسطة (ؤ -> و، ئ -> ي).
/// 4) تصغير الحروف اللاتينية ودمج المسافات المتكررة.
String normalizeArabic(String input) {
  var s = normalizeDigits(input).toLowerCase();
  final buffer = StringBuffer();
  for (final ch in s.runes) {
    // نطاق التشكيل 064B..0652 + المد 0670 + التطويل 0640.
    if (ch >= 0x064B && ch <= 0x0652) continue;
    if (ch == 0x0670 || ch == 0x0640) continue;
    buffer.writeCharCode(ch);
  }
  s = buffer.toString();
  s = s
      .replaceAll('أ', 'ا')
      .replaceAll('إ', 'ا')
      .replaceAll('آ', 'ا')
      .replaceAll('ٱ', 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ة', 'ه')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ء');
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return s;
}

/// المسافة التحريرية (Levenshtein) بين نصين مع قطع مبكر عند تجاوز
/// الحد الأقصى لتسريع المقارنات الكبيرة.
int levenshtein(String a, String b, {int maxDistance = 1 << 30}) {
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;
  if ((a.length - b.length).abs() > maxDistance) return maxDistance + 1;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  final cur = List<int>.filled(b.length + 1, 0);
  for (var i = 1; i <= a.length; i++) {
    cur[0] = i;
    var rowMin = cur[0];
    final ca = a.codeUnitAt(i - 1);
    for (var j = 1; j <= b.length; j++) {
      final cost = ca == b.codeUnitAt(j - 1) ? 0 : 1;
      var v = prev[j] + 1; // حذف
      final ins = cur[j - 1] + 1; // إدراج
      if (ins < v) v = ins;
      final sub = prev[j - 1] + cost; // استبدال
      if (sub < v) v = sub;
      cur[j] = v;
      if (v < rowMin) rowMin = v;
    }
    if (rowMin > maxDistance) return maxDistance + 1;
    // نقل قيم السطر الحالي إلى prev للدورة التالية.
    for (var j = 0; j <= b.length; j++) {
      prev[j] = cur[j];
    }
  }
  return prev[b.length];
}

/// نسبة التشابه بين نصين (0.0 إلى 1.0) بناء على المسافة التحريرية.
/// النصان يُطبَّعان أولاً بتطبيع العربية.
double stringSimilarity(String a, String b) {
  final na = normalizeArabic(a);
  final nb = normalizeArabic(b);
  final maxLen = na.length > nb.length ? na.length : nb.length;
  if (maxLen == 0) return 1.0;
  final dist = levenshtein(na, nb, maxDistance: maxLen);
  return (1.0 - dist / maxLen).clamp(0.0, 1.0).toDouble();
}

/// درجة المطابقة الضبابية بين كلمة بحث ومرشح (0.0 إلى 1.0).
/// تجمع بين: تشابه السلسلة كاملة، بادئة/احتواء، وتداخل الكلمات (Jaccard).
double fuzzyScore(String query, String candidate) {
  final q = normalizeArabic(query);
  final c = normalizeArabic(candidate);
  if (q.isEmpty || c.isEmpty) return 0.0;
  if (q == c) return 1.0;
  var score = stringSimilarity(q, c);
  if (c.startsWith(q)) {
    final prefix = 0.82 + 0.15 * (q.length / c.length);
    if (prefix > score) score = prefix;
  } else if (c.contains(q)) {
    if (0.72 > score) score = 0.72;
  }
  final qt = q.split(' ').where((t) => t.isNotEmpty).toSet();
  final ct = c.split(' ').where((t) => t.isNotEmpty).toSet();
  if (qt.isNotEmpty && ct.isNotEmpty) {
    final inter = qt.intersection(ct).length;
    final union = qt.union(ct).length;
    final jac = inter / union;
    if (jac * 0.95 > score) score = jac * 0.95;
  }
  return score.clamp(0.0, 1.0).toDouble();
}

/// نتيجة مطابقة ضبابية مع درجتها.
class FuzzyMatch<T> {
  const FuzzyMatch(this.value, this.score);

  final T value;
  final double score;
}

/// ترتيب قائمة مرشحين حسب قوة مطابقتها لكلمة البحث.
/// [keyOf] تستخرج النص الذي تتم المقارنة عليه من كل مرشح.
List<FuzzyMatch<T>> fuzzyRank<T>(
  String query,
  Iterable<T> items,
  String Function(T) keyOf, {
  int limit = 5,
  double minScore = 0.42,
}) {
  final out = <FuzzyMatch<T>>[];
  for (final item in items) {
    final score = fuzzyScore(query, keyOf(item));
    if (score >= minScore) out.add(FuzzyMatch(item, score));
  }
  out.sort((a, b) {
    final c = b.score.compareTo(a.score);
    if (c != 0) return c;
    return keyOf(a.value).compareTo(keyOf(b.value));
  });
  if (out.length > limit) {
    return out.sublist(0, limit);
  }
  return out;
}

/// تنسيق مبلغ بخانتين عشريتين وفواصل آلاف (بديل خفيف داخل المحرك).
String fmtMoneyEngine(double? value) {
  final v = value ?? 0;
  final negative = v < 0;
  var s = v.abs().toStringAsFixed(2);
  final dot = s.indexOf('.');
  var intPart = dot < 0 ? s : s.substring(0, dot);
  final frac = dot < 0 ? '' : s.substring(dot + 1);
  final buf = StringBuffer();
  final chars = intPart.split('');
  for (var i = 0; i < chars.length; i++) {
    buf.write(chars[i]);
    final remaining = chars.length - 1 - i;
    if (remaining > 0 && remaining % 3 == 0) buf.write(',');
  }
  intPart = buf.toString();
  final signed = negative ? '-$intPart' : intPart;
  return frac.isEmpty ? signed : '$signed.$frac';
}

/// تنسيق مختصر للمبالغ في الرسوم البيانية (ألف/مليون).
String fmtCompactEngine(double value) {
  final abs = value.abs();
  if (abs >= 1000000) {
    final m = value / 1000000;
    return '${_trimZeros(m.toStringAsFixed(m.abs() >= 10 ? 0 : 1))} مليون';
  }
  if (abs >= 1000) {
    final k = value / 1000;
    return '${_trimZeros(k.toStringAsFixed(k.abs() >= 10 ? 0 : 1))} ألف';
  }
  return _trimZeros(value.toStringAsFixed(value.abs() >= 10 ? 0 : 1));
}

String _trimZeros(String s) {
  if (!s.contains('.')) return s;
  var out = s;
  while (out.endsWith('0')) {
    out = out.substring(0, out.length - 1);
  }
  if (out.endsWith('.')) out = out.substring(0, out.length - 1);
  return out;
}
