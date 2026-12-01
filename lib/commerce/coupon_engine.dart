/// محرك الكوبونات: التحقق من الصلاحية وحساب الخصم (نقي قابل للاختبار).
library;

class Coupon {
  const Coupon({
    this.id,
    required this.code,
    this.discountPercent = 0,
    this.discountAmount = 0,
    this.validFromIso = '',
    this.validUntilIso = '',
    this.maxUses = 0,
    this.usedCount = 0,
    this.active = true,
    this.createdAtIso = '',
    this.updatedAtIso = '',
  });

  final int? id;
  final String code;
  final double discountPercent; // 0..100
  final double discountAmount; // مبلغ ثابت
  final String validFromIso;
  final String validUntilIso;
  final int maxUses; // 0 = غير محدود
  final int usedCount;
  final bool active;
  final String createdAtIso;
  final String updatedAtIso;

  Map<String, Object?> toMap({required String nowIso}) => {
    'id': id,
    'code': code.trim(),
    'discount_percent': discountPercent,
    'discount_amount': discountAmount,
    'valid_from': validFromIso,
    'valid_until': validUntilIso,
    'max_uses': maxUses,
    'used_count': usedCount,
    'active': active ? 1 : 0,
    'created_at': createdAtIso.isEmpty ? nowIso : createdAtIso,
    'updated_at': nowIso,
  };

  factory Coupon.fromMap(Map<String, Object?> m) => Coupon(
    id: m['id'] as int?,
    code: '${m['code'] ?? ''}',
    discountPercent: (m['discount_percent'] as num?)?.toDouble() ?? 0,
    discountAmount: (m['discount_amount'] as num?)?.toDouble() ?? 0,
    validFromIso: '${m['valid_from'] ?? ''}',
    validUntilIso: '${m['valid_until'] ?? ''}',
    maxUses: (m['max_uses'] as num?)?.toInt() ?? 0,
    usedCount: (m['used_count'] as num?)?.toInt() ?? 0,
    active: (m['active'] as num?)?.toInt() == 1,
    createdAtIso: '${m['created_at'] ?? ''}',
    updatedAtIso: '${m['updated_at'] ?? ''}',
  );

  /// هل الكوبون صالح للاستخدام الآن (نشط + ضمن الصلاحية + لم يتجاوز الحد)؟
  bool isValid({DateTime? now}) {
    if (!active) return false;
    final at = now ?? DateTime.now();
    if (validUntilIso.isNotEmpty) {
      final until = DateTime.tryParse(validUntilIso);
      if (until != null && at.isAfter(until)) return false;
    }
    if (validFromIso.isNotEmpty) {
      final from = DateTime.tryParse(validFromIso);
      if (from != null && at.isBefore(from)) return false;
    }
    if (maxUses > 0 && usedCount >= maxUses) return false;
    return true;
  }

  /// نسخة بعد استعمال واحد (زيادة العداد).
  Coupon get afterUse => Coupon(
    id: id,
    code: code,
    discountPercent: discountPercent,
    discountAmount: discountAmount,
    validFromIso: validFromIso,
    validUntilIso: validUntilIso,
    maxUses: maxUses,
    usedCount: usedCount + 1,
    active: active,
    createdAtIso: createdAtIso,
    updatedAtIso: updatedAtIso,
  );
}

class CouponEngine {
  CouponEngine._();

  /// يبحث عن الكوبون بالكود (مطابقة غير حساسة للحالة والمسافات).
  static Coupon? findByCode(String code, List<Coupon> coupons) {
    final norm = _normalize(code);
    if (norm.isEmpty) return null;
    for (final c in coupons) {
      if (_normalize(c.code) == norm) return c;
    }
    return null;
  }

  /// يتحقق من الكوبون ويعيد قيمة الخصم على مبلغ ما، أو null إن لم يكن
  /// صالحاً. النسبة تُطبَّق على المبلغ، والمبلغ الثابت له الأولوية إن > 0.
  static double? validateAndDiscount(
    String code,
    List<Coupon> coupons,
    double amount, {
    DateTime? now,
  }) {
    if (amount <= 0) return null;
    final c = findByCode(code, coupons);
    if (c == null) return null;
    if (!c.isValid(now: now)) return null;
    if (c.discountAmount > 0) {
      return c.discountAmount > amount ? amount : c.discountAmount;
    }
    if (c.discountPercent > 0) {
      return amount * (c.discountPercent.clamp(0, 100) / 100.0);
    }
    return 0;
  }

  static String _normalize(String s) =>
      s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
}
