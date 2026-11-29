/// ميزان المراجعة: تجميع حركات دفتر الأستاذ إلى صفوف مدين/دائن/صافي.
///
/// المحرك نقّي وقابل للاختبار: لا يلمس قاعدة البيانات ولا الواجهات.
/// القاعدة الذهبية المحفوظة: **العملات لا تُخلط** — كل صف مرتبط بعملة،
/// والتوازن يُفحص لكل عملة على حدة (لأن الجمع عبر العملات بلا تحويل
/// سعر صرف هو خطأ محاسبي، كما في كشوف الحساب).
///
/// التوازن: كل حركة دفتر تُسجل في التطبيق مقترنة بطرف مدين وطرف دائن
/// (بيع: ذمم/صندوق مدين مقابل مبيعات دائن — شراء: مخزون مدين مقابل
/// ذمم/صندوق دائن — مصروف: مصروفات مدين مقابل صندوق دائن)، لذا يجب
/// أن يتساوى مجموع المدين مع الدائن لكل عملة؛ أي اختلاف يعني حركة
/// مكتوبة ناقصة ويظهر كتحذير لا كتسوية صامتة.
library;

import '../models/journal.dart';

/// نصف سنت للتسامح عند مقارنة أرصدة الفواصل العشرية.
const double _kBalanceEpsilon = 0.005;

/// صف واحد في ميزان المراجعة: حساب واحد × عملة واحدة.
class TrialBalanceRow {
  const TrialBalanceRow({
    required this.account,
    required this.currency,
    required this.debitTotal,
    required this.creditTotal,
    this.entriesCount = 0,
  });

  /// مفتاح الحساب (من [LedgerAccount] أو نص مخصص).
  final String account;

  /// عملة الصف — السوم والتوازن داخل العملة الواحدة فقط.
  final String currency;

  /// مجموع الطرف المدين.
  final double debitTotal;

  /// مجموع الطرف الدائن.
  final double creditTotal;

  /// عدد الحركات المساهمة (للعرض فقط).
  final int entriesCount;

  /// الصافي المدين: موجب = مدين، سالب = دائن، صفر = متوازن.
  double get net => debitTotal - creditTotal;

  /// جهة الرصيد للعرض.
  String get balanceSideLabel {
    if (net.abs() <= _kBalanceEpsilon) return 'متوازن';
    return net > 0 ? 'مدين' : 'دائن';
  }

  /// القيمة المطلقة للصافي (للعرض).
  double get netAbs => net.abs();

  /// اسم الحساب المعروض.
  String get label => LedgerAccount.label(account);
}

/// مجاميع ميزان عملة واحدة.
class TrialBalanceTotals {
  const TrialBalanceTotals({
    required this.currency,
    required this.debitTotal,
    required this.creditTotal,
    required this.rowsCount,
  });

  final String currency;
  final double debitTotal;
  final double creditTotal;
  final int rowsCount;

  /// هل الميزان متوازن؟ (فرق ≤ نصف سنت).
  bool get isBalanced =>
      (debitTotal - creditTotal).abs() <= _kBalanceEpsilon;

  /// الفرق بين الطرفين (0 عند التوازن).
  double get difference => debitTotal - creditTotal;
}

/// ميزان المراجعة الكامل لفترة.
class TrialBalanceReport {
  const TrialBalanceReport({required this.rows});

  /// الصفوف كما هي (مرتبة: عملة فارغة ثم أبجدياً بالمفتاح).
  final List<TrialBalanceRow> rows;

  /// العملات الظاهرة في الميزان (الفراغ = مستندات بلا عملة).
  List<String> get currencies {
    final out = <String>[];
    for (final r in rows) {
      if (!out.contains(r.currency)) out.add(r.currency);
    }
    return out;
  }

  /// صفوف عملة محددة (فاصل شامل: '' يجلب الصفوف بلا عملة).
  List<TrialBalanceRow> rowsFor(String currency) =>
      rows.where((r) => r.currency == currency).toList();

  /// مجاميع عملة واحدة.
  TrialBalanceTotals totalsFor(String currency) {
    var debit = 0.0;
    var credit = 0.0;
    var count = 0;
    for (final r in rowsFor(currency)) {
      debit += r.debitTotal;
      credit += r.creditTotal;
      count++;
    }
    return TrialBalanceTotals(
      currency: currency,
      debitTotal: debit,
      creditTotal: credit,
      rowsCount: count,
    );
  }

  /// هل كل العملات متوازنة؟ (تُستخدم لبطاقة الحالة العليا).
  bool get isFullyBalanced {
    for (final c in currencies) {
      if (!totalsFor(c).isBalanced) return false;
    }
    return true;
  }

  /// العملات غير المتوازنة (لرسالة التحذير).
  List<String> get unbalancedCurrencies => [
    for (final c in currencies)
      if (!totalsFor(c).isBalanced) c,
  ];
}

/// بناء ميزان المراجعة من حركات الدفتر مع فلترة فترة اختيارية.
///
/// [fromIso]/[toIso] تقارنان نصياً على صيغة ISO — صيغة التواريخ
/// المخزنة موحدة (`toIso8601String`) فالمقارنة النصية صحيحة لها.
/// قيم الفارغة تُسقط الفلتر من الطرفين.
TrialBalanceReport buildTrialBalance(
  List<JournalEntry> entries, {
  String? fromIso,
  String? toIso,
}) {
  final debitTot = <String, double>{}; // مفتاح: account|currency
  final creditTot = <String, double>{};
  final counts = <String, int>{};

  for (final e in entries) {
    if (fromIso != null &&
        fromIso.isNotEmpty &&
        e.dateIso.compareTo(fromIso) < 0) {
      continue;
    }
    if (toIso != null && toIso.isNotEmpty && e.dateIso.compareTo(toIso) > 0) {
      continue;
    }
    // العملة تُوحَّد قبل التجميع: الفراغات تُنزع وحالة الأحرف اللاتينية
    // توحَّد (`sar` و`SAR` مفتاح واحد) فلا تظهر العملة الواحدة كصفوف
    // منفصلة في الميزان ولا تُقارن مع نفسها عبر مفتاحين مختلفين.
    final key = '${e.account}|${normalizeCurrencyKey(e.currency)}';
    if (e.debit > 0) {
      debitTot[key] = (debitTot[key] ?? 0) + e.debit;
    }
    if (e.credit > 0) {
      creditTot[key] = (creditTot[key] ?? 0) + e.credit;
    }
    counts[key] = (counts[key] ?? 0) + 1;
  }

  final keys = {...debitTot.keys, ...creditTot.keys}.toList();
  // ترتيب مستقر: الحساب ثم العملة — يبقى العرض متسقاً بين الفترات.
  keys.sort((a, b) {
    final aAcc = a.split('|').first;
    final bAcc = b.split('|').first;
    final byAccount = aAcc.compareTo(bAcc);
    if (byAccount != 0) return byAccount;
    return a.split('|').last.compareTo(b.split('|').last);
  });

  final rows = [
    for (final k in keys)
      TrialBalanceRow(
        account: k.split('|').first,
        currency: k.split('|').last,
        debitTotal: debitTot[k] ?? 0,
        creditTotal: creditTot[k] ?? 0,
        entriesCount: counts[k] ?? 0,
      ),
  ];
  return TrialBalanceReport(rows: rows);
}
