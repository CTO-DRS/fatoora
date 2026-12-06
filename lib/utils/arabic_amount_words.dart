/// تفقيط المبالغ بالعربية («فقط خمسة وثلاثون ريالاً سعودياً لا غير») لسندات
/// القبض. دالة نقية بلا اعتماد على Flutter، قابلة للاختبار.
library;

class _Unit {
  const _Unit(this.one, this.two, this.plural, this.acc);
  final String one; // المفرد المرفوع: ريال
  final String two; // المثنى: ريالان
  final String plural; // الجمع (3-10): ريالات
  final String acc; // التمييز المنصوب (11-99): ريالاً
}

class _Currency {
  const _Currency(this.main, this.sub, this.subFeminine, {this.adjective = ''});
  final _Unit main;
  final _Unit sub;
  final bool subFeminine;
  final String adjective;
}

const _sar = _Currency(
  _Unit('ريال', 'ريالان', 'ريالات', 'ريالاً'),
  _Unit('هللة', 'هللتان', 'هللات', 'هللة'),
  true,
  adjective: 'سعودي',
);
const _usd = _Currency(
  _Unit('دولار', 'دولاران', 'دولارات', 'دولاراً'),
  _Unit('سنت', 'سنتان', 'سنتات', 'سنتاً'),
  false,
  adjective: 'أمريكي',
);
const _aed = _Currency(
  _Unit('درهم', 'درهمان', 'دراهم', 'درهماً'),
  _Unit('فلس', 'فلسان', 'فلوس', 'فلساً'),
  false,
  adjective: 'إماراتي',
);

_Currency? _currencyFor(String c) {
  final k = c.trim().toLowerCase();
  if (k == 'ر.س' || k == 'sar' || k == 'ريال' || k == 'ر.س.') return _sar;
  if (k == r'$' || k == 'usd' || k == 'دولار') return _usd;
  if (k == 'د.إ' || k == 'aed' || k == 'درهم') return _aed;
  return null;
}

const _onesM = [
  '',
  'واحد',
  'اثنان',
  'ثلاثة',
  'أربعة',
  'خمسة',
  'ستة',
  'سبعة',
  'ثمانية',
  'تسعة',
];
const _onesF = [
  '',
  'واحدة',
  'اثنتان',
  'ثلاث',
  'أربع',
  'خمس',
  'ست',
  'سبع',
  'ثمان',
  'تسع',
];
const _teensM = [
  'عشرة',
  'أحد عشر',
  'اثنا عشر',
  'ثلاثة عشر',
  'أربعة عشر',
  'خمسة عشر',
  'ستة عشر',
  'سبعة عشر',
  'ثمانية عشر',
  'تسعة عشر',
];
const _teensF = [
  'عشر',
  'إحدى عشرة',
  'اثنتا عشرة',
  'ثلاث عشرة',
  'أربع عشرة',
  'خمس عشرة',
  'ست عشرة',
  'سبع عشرة',
  'ثماني عشرة',
  'تسع عشرة',
];
const _tens = [
  '',
  '',
  'عشرون',
  'ثلاثون',
  'أربعون',
  'خمسون',
  'ستون',
  'سبعون',
  'ثمانون',
  'تسعون',
];
const _hundreds = [
  '',
  'مائة',
  'مائتان',
  'ثلاثمائة',
  'أربعمائة',
  'خمسمائة',
  'ستمائة',
  'سبعمائة',
  'ثمانمائة',
  'تسعمائة',
];

const _scales = <_Unit>[
  _Unit('ألف', 'ألفان', 'آلاف', 'ألف'),
  _Unit('مليون', 'مليونان', 'ملايين', 'مليون'),
  _Unit('مليار', 'ملياران', 'مليارات', 'مليار'),
];

String _under100(int r, bool fem) {
  final ones = fem ? _onesF : _onesM;
  final teens = fem ? _teensF : _teensM;
  if (r < 10) return ones[r];
  if (r < 20) return teens[r - 10];
  final t = r ~/ 10;
  final o = r % 10;
  return o > 0 ? '${ones[o]} و${_tens[t]}' : _tens[t];
}

String _group(int n, bool fem) {
  final h = n ~/ 100;
  final r = n % 100;
  final parts = <String>[if (h > 0) _hundreds[h], if (r > 0) _under100(r, fem)];
  return parts.join(' و');
}

/// الاسم المضاف إلى عدد حسب قاعدة التمييز.
String _withUnit(int n, String words, _Unit u) {
  if (n == 1) return u.one;
  if (n == 2) return u.two;
  final r = n % 100;
  if (r >= 3 && r <= 10) return '$words ${u.plural}';
  if (r >= 11) return '$words ${u.acc}';
  return '$words ${u.one}';
}

/// يحوّل عدداً صحيحاً موجباً (حتى مئات المليارات) إلى كلمات بلا وحدة.
String _intWords(int n, {bool fem = false}) {
  if (n == 0) return 'صفر';
  final groups = <int>[];
  var x = n;
  while (x > 0) {
    groups.add(x % 1000);
    x ~/= 1000;
  }
  final parts = <String>[];
  for (var i = groups.length - 1; i >= 0; i--) {
    final g = groups[i];
    if (g == 0) continue;
    if (i == 0) {
      parts.add(_group(g, fem));
    } else {
      parts.add(_withUnit(g, _group(g, false), _scales[i - 1]));
    }
  }
  return parts.join(' و');
}

/// «فقط ... لا غير» لمبلغ بعملته. عملة غير معروفة تُكتب كما هي بعد الرقم.
String amountInArabicWords(double amount, String currency) {
  final cents = (amount.abs() * 100).round();
  final whole = cents ~/ 100;
  final frac = cents % 100;
  final cur = _currencyFor(currency);
  if (cents == 0)
    return 'فقط صفر ${cur?.main.one ?? currency.trim()} لا غير'.replaceAll(
      '  ',
      ' ',
    );
  final parts = <String>[];
  if (whole > 0) {
    if (cur == null) {
      parts.add('${_intWords(whole)} ${currency.trim()}'.trim());
    } else {
      final words = _intWords(whole);
      final adj = cur.adjective;
      final r = whole % 100;
      String s;
      if (whole == 1) {
        s = adj.isEmpty ? '${cur.main.one} واحد' : '${cur.main.one} $adj واحد';
      } else if (whole == 2) {
        s = adj.isEmpty ? cur.main.two : '${cur.main.two} ${adj}ان';
      } else if (r >= 3 && r <= 10) {
        s = '$words ${cur.main.plural}${adj.isEmpty ? '' : ' ${adj.replaceFirst(RegExp(r'ي$'), 'ية')}'}';
      } else if (r >= 11) {
        s = '$words ${cur.main.acc}${adj.isEmpty ? '' : ' ${adj}اً'}';
      } else {
        s = '$words ${cur.main.one}${adj.isEmpty ? '' : ' $adj'}';
      }
      parts.add(s);
    }
  }
  if (frac > 0) {
    if (cur == null) {
      parts.add('$frac من مائة');
    } else {
      final words = _intWords(frac, fem: cur.subFeminine);
      var s = _withUnit(frac, words, cur.sub);
      if (frac == 1) s = '${cur.sub.one} ${cur.subFeminine ? 'واحدة' : 'واحد'}';
      parts.add(s);
    }
  }
  return 'فقط ${parts.join(' و')} لا غير';
}
