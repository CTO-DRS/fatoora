import 'package:intl/intl.dart';

import '../models/invoice.dart';

/// تحويل الأرقام العربية/الفارسية إلى لاتينية.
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

/// يقرأ رقمًا من نص حر: يقبل الأرقام العربية والفواصل العشرية والآلاف.
/// يعيد null إذا لم يكن النص رقمًا صالحًا أو كان فارغًا.
double? parseFlexible(String input) {
  var s = normalizeDigits(
    input,
  ).replaceAll(',', '').replaceAll('٫', '.').trim();
  if (s.isEmpty) return null;
  final value = double.tryParse(s);
  return value != null && value.isFinite ? value : null;
}

/// نص رقمي خالٍ من الفواصل والأصفار الزائدة (لعرض القيمة داخل حقل إدخال).
String plainNum(double value) {
  if (value == value.roundToDouble() && value.abs() < 1e15) {
    return value.toInt().toString();
  }
  var s = value.toStringAsFixed(4);
  while (s.endsWith('0')) {
    s = s.substring(0, s.length - 1);
  }
  if (s.endsWith('.')) {
    s = s.substring(0, s.length - 1);
  }
  return s;
}

/// تنسيق الكميات (العدد) مع فواصل الآلاف وبدون أصفار زائدة.
String fmtQty(double? value) =>
    value == null ? '0' : NumberFormat('#,##0.###', 'en').format(value);

/// تنسيق المبالغ بخانتين عشريتين دائماً.
String fmtMoney(double? value) =>
    NumberFormat('#,##0.00', 'en').format(value ?? 0);

/// تنسيق الأعداد الصحيحة.
String fmtInt(int value) => NumberFormat('#,##0', 'en').format(value);

/// تنسيق تاريخ ISO إلى yyyy/MM/dd.
String fmtDate(String iso) =>
    DateFormat('yyyy/MM/dd').format(DateTime.tryParse(iso) ?? DateTime.now());

String todayIso() => DateTime.now().toIso8601String();

String nowIso() => DateTime.now().toIso8601String();

/// تاريخ محدد بصيغة ISO (للفواتير المتكررة).
String isoOf(DateTime d) => d.toIso8601String();

bool _isDigit(String ch) {
  final code = ch.codeUnitAt(0);
  return code >= 0x30 && code <= 0x39;
}

/// مقارنة طبيعية تراعي الأرقام داخل النص (C-2 قبل C-10).
int compareNatural(String a, String b) {
  var i = 0;
  var j = 0;
  while (i < a.length && j < b.length) {
    final da = _isDigit(a[i]);
    final db = _isDigit(b[j]);
    if (da && db) {
      var i2 = i;
      var j2 = j;
      while (i2 < a.length && _isDigit(a[i2])) {
        i2++;
      }
      while (j2 < b.length && _isDigit(b[j2])) {
        j2++;
      }
      final na = int.tryParse(a.substring(i, i2));
      final nb = int.tryParse(b.substring(j, j2));
      if (na != null && nb != null && na != nb) {
        return na.compareTo(nb);
      }
      final sc = a.substring(i, i2).compareTo(b.substring(j, j2));
      if (sc != 0) {
        return sc;
      }
      i = i2;
      j = j2;
    } else {
      final ca = a[i].toLowerCase();
      final cb = b[j].toLowerCase();
      if (ca != cb) {
        return ca.compareTo(cb);
      }
      i++;
      j++;
    }
  }
  return (a.length - i).compareTo(b.length - j);
}

/// تنظيف اسم الملف من الرموز غير المسموح بها.
String sanitizeFileName(String input) {
  final cleaned = input.replaceAll(RegExp(r'[\\/:*?"<>|]'), '-').trim();
  return cleaned.isEmpty ? 'file' : cleaned;
}

/// توليد رقم المستند بصيغة PREFIX-0000 (FTR-0001 / JRD-0001).
class DocNumber {
  DocNumber._();

  static String format(DocType type, int sequence) =>
      '${type.prefix}-${sequence.toString().padLeft(4, '0')}';
}
