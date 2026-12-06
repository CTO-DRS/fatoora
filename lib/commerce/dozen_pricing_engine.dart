/// محرّك تسعير الدرزن — حساب فاتورة بسعرين: للحبة وللدرزن.
///
/// الدرزن = 12 حبة. يدعم:
/// - حساب إجمالي سطر من عدد درازن + حبات إضافية.
/// - حساب من إجمالي الحبات (تقسيم تلقائي لدرازن + باقي).
/// - اقتراح سعر الدرزن من سعر الحبة (مع خصم اختياري).
/// - حساب سعر الحبة الفعلي عند الشراء بالدرزن.
/// - نسبة التوفير مقارنة بشراء كل الحبات فرادى.
///
/// نقي (بلا Flutter) وقابل للاختبار.
library;

/// نتيجة حساب تسعير الدرزن لسطر فاتورة.
class DozenPricingResult {
  const DozenPricingResult({
    required this.dozens,
    required this.extraPieces,
    required this.totalPieces,
    required this.dozenSubtotal,
    required this.pieceSubtotal,
    required this.lineTotal,
    required this.savingsPercent,
    required this.dozenPrice,
  });

  /// عدد الدرازن الكاملة.
  final int dozens;

  /// الحبات الإضافية فوق الدرازن الكاملة (0..11).
  final int extraPieces;

  /// إجمالي الحبات = dozens*12 + extraPieces.
  final int totalPieces;

  /// إجمالي الدرازن = dozens × dozenPrice.
  final double dozenSubtotal;

  /// إجمالي الحبات الإضافية = extraPieces × piecePrice.
  final double pieceSubtotal;

  /// الإجمالي الكلي للسطر = dozenSubtotal + pieceSubtotal.
  final double lineTotal;

  /// نسبة التوفير (%) مقارنة بشراء كل الحبات بسعر الفردي.
  final double savingsPercent;

  /// سعر الدرزن المستخدم في الحساب.
  final double dozenPrice;

  /// سعر الحبة الفعلي عند الشراء بالدرزن (dozenPrice / 12).
  double get effectivePiecePrice =>
      DozenPricingEngine.effectivePiecePrice(dozenPrice);
}

class DozenPricingEngine {
  DozenPricingEngine._();

  /// عدد الحبات في الدرزن.
  static const int dozenSize = 12;

  /// يحسب نتيجة تسعير الدرزن من عدد درازن + حبات إضافية.
  ///
  /// [dozens] عدد الدرازن (≥ 0). [extraPieces] الحبات فوق الدرازن (≥ 0).
  /// [piecePrice] سعر الحبة الواحدة. [dozenPrice] سعر الدرزن الكامل.
  static DozenPricingResult compute({
    required int dozens,
    required int extraPieces,
    required double piecePrice,
    required double dozenPrice,
  }) {
    final d = dozens < 0 ? 0 : dozens;
    final e = extraPieces < 0 ? 0 : extraPieces;
    final totalPieces = d * dozenSize + e;
    final dozenSubtotal = d * dozenPrice;
    final pieceSubtotal = e * piecePrice;
    final lineTotal = dozenSubtotal + pieceSubtotal;

    // نسبة التوفير: قارن الإجمالي بشراء كل الحبات بسعر الفردي.
    final allAtPiecePrice = totalPieces * piecePrice;
    final savings = allAtPiecePrice <= 0
        ? 0.0
        : ((allAtPiecePrice - lineTotal) / allAtPiecePrice * 100).clamp(
            -100,
            100,
          );

    return DozenPricingResult(
      dozens: d,
      extraPieces: e,
      totalPieces: totalPieces,
      dozenSubtotal: dozenSubtotal,
      pieceSubtotal: pieceSubtotal,
      lineTotal: lineTotal,
      savingsPercent: savings.toDouble(),
      dozenPrice: dozenPrice,
    );
  }

  /// يحسب من إجمالي الحبات — يقسّم تلقائياً لدرازن كاملة + باقي حبات.
  static DozenPricingResult fromTotalPieces({
    required double totalPieces,
    required double piecePrice,
    required double dozenPrice,
  }) {
    final total = totalPieces < 0 ? 0 : totalPieces;
    var dozens = total ~/ dozenSize;
    // نقرّب الحبات المتبقية لأقرب عدد صحيح، ثم نطبّع الترحيل: إذا بلغت
    // الحبات الإضافية 12 (بسبب التقريب) تُرحّل إلى درزن كامل. هذا يصلح
    // خلل 11.6 → كان يعطي 0 درزن + 12 حبة، والصحيح 1 درزن + 0 حبات.
    var extraPieces = (total - dozens * dozenSize).round();
    if (extraPieces >= dozenSize) {
      dozens += extraPieces ~/ dozenSize;
      extraPieces = extraPieces % dozenSize;
    }
    return compute(
      dozens: dozens,
      extraPieces: extraPieces,
      piecePrice: piecePrice,
      dozenPrice: dozenPrice,
    );
  }

  /// يقترح سعر الدرزن من سعر الحبة (12 × سعر الحبة × (1 − الخصم/100)).
  /// [discountPercent] خصم اختياري على سعر الدرزن مقارنة بـ12 حبة فرادى.
  /// مثال: piecePrice=10, discount=10 → 12×10×0.9 = 108.
  static double suggestDozenPrice(
    double piecePrice, {
    double discountPercent = 0,
  }) {
    if (piecePrice <= 0) return 0;
    final raw = piecePrice * dozenSize * (1 - discountPercent / 100);
    return (raw * 100).round() / 100; // تقريب لسنتين.
  }

  /// سعر الحبة الفعلي عند الشراء بالدرزن = dozenPrice / 12.
  static double effectivePiecePrice(double dozenPrice) {
    return dozenPrice / dozenSize;
  }

  /// نسبة التوفير (%) لسعر درزن مقارنة بشراء 12 حبة فرادى.
  /// مثال: piecePrice=10, dozenPrice=108 → توفير 10%.
  static double savingsPercent(double piecePrice, double dozenPrice) {
    final pieceTotal = piecePrice * dozenSize;
    if (pieceTotal <= 0) return 0;
    return ((pieceTotal - dozenPrice) / pieceTotal * 100).clamp(-100, 100);
  }

  /// يوزّع سلسلة نصية مثل "2 درزن و 5" أو "3د+4" إلى درازن + حبات.
  /// يعود null إن لم يُعثر على أرقام صالحة.
  static ({int dozens, int extraPieces})? parseMixed(String input) {
    final s = input.replaceAll('ـ', '').trim();
    if (s.isEmpty) return null;
    int dozens = 0;
    int extraPieces = 0;
    // نمط: عدد قبل "درزن/دزينة/د".
    final dozenRe = RegExp(
      r'(\d+)\s*(?:درزن|دزينة|دزينه|د\u0651?)',
      caseSensitive: false,
    );
    final dm = dozenRe.firstMatch(s);
    if (dm != null) {
      dozens = int.tryParse(dm.group(1)!) ?? 0;
    }
    // نمط: عدد بعد إزالة الدرزن (الحبات المتبقية).
    final remaining = s.replaceAll(dozenRe, ' ');
    final pieceRe = RegExp(r'(\d+)');
    var foundPiece = false;
    for (final m in pieceRe.allMatches(remaining)) {
      final v = int.tryParse(m.group(1)!);
      if (v != null && m.group(1) != dm?.group(1)) {
        extraPieces = v;
        foundPiece = true;
        break;
      }
    }
    if (dm == null && !foundPiece) return null;
    return (dozens: dozens, extraPieces: extraPieces);
  }
}
