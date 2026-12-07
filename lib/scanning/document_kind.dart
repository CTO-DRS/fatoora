/// تصنيف نوع المستند الممسوح (محلياً من النص) + أسماء العرض.
library;

enum DocKind {
  invoice,
  receipt,
  voucher,
  contract,
  idCard,
  statement,
  letter,
  other,
}

extension DocKindX on DocKind {
  String get label => switch (this) {
    DocKind.invoice => 'فاتورة',
    DocKind.receipt => 'إيصال',
    DocKind.voucher => 'سند',
    DocKind.contract => 'عقد',
    DocKind.idCard => 'هوية / إثبات',
    DocKind.statement => 'كشف حساب',
    DocKind.letter => 'خطاب',
    DocKind.other => 'مستند',
  };

  /// أنواع تمتلك حقولاً مالية قابلة للتحويل إلى مسودة.
  bool get isFinancial =>
      this == DocKind.invoice ||
      this == DocKind.receipt ||
      this == DocKind.voucher;

  /// أنواع حساسة: تحذير قبل أي رفع سحابي.
  bool get isSensitive => this == DocKind.idCard;

  String get apiName => switch (this) {
    DocKind.idCard => 'id',
    _ => name,
  };

  static DocKind fromApi(String? s) {
    for (final k in DocKind.values) {
      if (k.apiName == s) return k;
    }
    return DocKind.other;
  }
}

class DocumentClassifier {
  DocumentClassifier._();

  static int _hits(String t, List<String> words) =>
      words.where((w) => t.contains(w)).length;

  /// تصنيف تقريبي بالكلمات المفتاحية (عربي/إنجليزي). يعيد other عند الشك.
  static DocKind classify(String raw) {
    final t = raw.toLowerCase();
    if (t.trim().length < 8) return DocKind.other;
    final scores = <DocKind, int>{
      DocKind.invoice: _hits(t, [
        'فاتورة',
        'ضريبية',
        'invoice',
        'tax invoice',
        'الرقم الضريبي',
        'vat',
        'الإجمالي',
        'المجموع',
        'subtotal',
      ]),
      DocKind.receipt: _hits(t, [
        'إيصال',
        'ايصال',
        'receipt',
        'نقدي',
        'cashier',
        'كاشير',
        'شكراً لزيارتكم',
        'thank you',
      ]),
      DocKind.voucher: _hits(t, [
        'سند قبض',
        'سند صرف',
        'سند',
        'voucher',
        'استلمت من',
        'المبلغ فقط',
      ]),
      DocKind.contract: _hits(t, [
        'عقد',
        'الطرف الأول',
        'الطرف الثاني',
        'اتفاقية',
        'agreement',
        'contract',
        'يلتزم',
        'بنود',
      ]),
      DocKind.idCard: _hits(t, [
        'بطاقة الهوية',
        'رقم الهوية',
        'الإقامة',
        'جواز سفر',
        'passport',
        'identity',
        'national id',
        'iqama',
        'تاريخ الميلاد',
      ]),
      DocKind.statement: _hits(t, [
        'كشف حساب',
        'statement',
        'الرصيد',
        'balance',
        'مدين',
        'دائن',
      ]),
      DocKind.letter: _hits(t, [
        'السلام عليكم',
        'تحية طيبة',
        'dear',
        'sincerely',
        'المحترم',
        'المحترمين',
      ]),
    };
    // فاتورة بالإيصال: "فاتورة" مع كلمة إيصال تبقى فاتورة إن ظهر الرقم الضريبي.
    var best = DocKind.other;
    var bestScore = 1; // نحتاج إشارتين على الأقل، أو واحدة قوية.
    scores.forEach((k, v) {
      if (v > bestScore) {
        best = k;
        bestScore = v;
      }
    });
    if (best == DocKind.other) {
      for (final k in [DocKind.voucher, DocKind.invoice, DocKind.idCard]) {
        if ((scores[k] ?? 0) >= 1 &&
            t.contains(
              k == DocKind.voucher
                  ? 'سند'
                  : (k == DocKind.invoice ? 'فاتورة' : 'بطاقة الهوية'),
            )) {
          return k;
        }
      }
    }
    return best;
  }
}
