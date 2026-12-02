/// محرك برامج الولاء: كسب النقاط من الفواتير واستردادها كخصم (نقي).
///
/// السياسة: نقطة لكل وحدة عملة من الإيراد (قابل للضبط)، حد أدنى للاسترداد،
/// وقيمة استرداد النقطة (مثلاً 0.10 ريال لكل نقطة). النقاط تُكتسب فقط من
/// الفواتير المسدّدة أو عند الإصدار حسب التكوين — الافتراض عند الإصدار.
library;

import '../models/invoice.dart';

class LoyaltyPolicy {
  const LoyaltyPolicy({
    this.pointsPerCurrency = 1.0,
    this.pointValue = 0.10,
    this.minRedeemPoints = 100,
    this.earnOnPaidOnly = false,
  });

  /// نقاط لكل وحدة عملة من الإيراد.
  final double pointsPerCurrency;

  /// قيمة النقطة الواحدة عند الاسترداد (بالعملة).
  final double pointValue;

  /// أدنى عدد نقاط للاسترداد.
  final double minRedeemPoints;

  /// هل تُكتسب النقاط فقط عند السداد الكامل؟
  final bool earnOnPaidOnly;

  static const LoyaltyPolicy defaultPolicy = LoyaltyPolicy();
}

class LoyaltyAccount {
  const LoyaltyAccount({
    this.id,
    required this.customerName,
    this.points = 0,
    this.createdAtIso = '',
    this.updatedAtIso = '',
  });

  final int? id;
  final String customerName;
  final double points;
  final String createdAtIso;
  final String updatedAtIso;

  /// قيمة الرصيد القابل للاسترداد (بالعملة) وفق سياسة معيّنة.
  double redeemableValue(LoyaltyPolicy policy) =>
      (points < 0 ? 0 : points) * policy.pointValue;

  /// هل يمكن استرداد الرصيد (≥ الحد الأدنى) وفق سياسة معيّنة؟
  bool canRedeem(LoyaltyPolicy policy) =>
      points >= policy.minRedeemPoints && points > 0;
}

class LoyaltyTransaction {
  const LoyaltyTransaction({
    this.id,
    required this.customerName,
    required this.delta,
    this.reason = '',
    this.invoiceId,
    this.createdAtIso = '',
  });

  final int? id;
  final String customerName;
  final double delta; // موجب = كسب، سالب = استرداد
  final String reason;
  final int? invoiceId;
  final String createdAtIso;
}

class LoyaltyEngine {
  LoyaltyEngine._();

  /// النقاط المكتسبة من فاتورة وفق السياسة.
  static double earnedPoints(
    InvoiceDoc doc, {
    LoyaltyPolicy policy = LoyaltyPolicy.defaultPolicy,
  }) {
    if (doc.docType != DocType.invoice) return 0;
    if (doc.isDraft) return 0;
    if (policy.earnOnPaidOnly && doc.remaining > 0) return 0;
    final base = doc.netTotal;
    if (base <= 0 || policy.pointsPerCurrency <= 0) return 0;
    return (base * policy.pointsPerCurrency).floorToDouble();
  }

  /// رصيد بعد كسب فاتورة.
  static LoyaltyAccount afterEarn(
    LoyaltyAccount account,
    InvoiceDoc doc, {
    LoyaltyPolicy policy = LoyaltyPolicy.defaultPolicy,
  }) {
    final pts = earnedPoints(doc, policy: policy);
    return LoyaltyAccount(
      id: account.id,
      customerName: account.customerName,
      points: account.points + pts,
      createdAtIso: account.createdAtIso,
      updatedAtIso: account.updatedAtIso,
    );
  }

  /// استرداد نقاط: يعيد (الرصيد بعد الاسترداد، قيمة الخصم) أو null إن لم
  /// يكن الرصيد كافياً.
  static (LoyaltyAccount, double)? redeem(
    LoyaltyAccount account,
    double points, {
    LoyaltyPolicy policy = LoyaltyPolicy.defaultPolicy,
  }) {
    if (points <= 0) return null;
    if (points > account.points) return null;
    if (points < policy.minRedeemPoints) return null;
    final value = points * policy.pointValue;
    final after = LoyaltyAccount(
      id: account.id,
      customerName: account.customerName,
      points: account.points - points,
      createdAtIso: account.createdAtIso,
      updatedAtIso: account.updatedAtIso,
    );
    return (after, value);
  }
}
