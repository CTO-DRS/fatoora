/// محرك توزيع الدفعة الواحدة على أكثر من مستند (نقي دون Flutter) —
/// دفعة v0.3.10.
///
/// البند المعلن في قيود دفعتَي v0.3.8 وv0.3.9 معاً: «دفعة تغطي أكثر
/// من مستند تُعرض بوصفها أقل من المتبقي لأقرب مرشح — الدمج اليدوي
/// عبر المحرر». هذا المحرك يغلق البند: عندما يتجاوز مبلغ الدفعة
/// الواردة المتبقي الأكبر بين المرشحين، يبني **خطة توزيع** محايدة
/// واضحة — أي مستند يأخذ أي جزء، وبكم، وما المتبقي بعد كل توزيع،
/// وما الفائض غير الموزع إن وُجد.
///
/// قواعد التوزيع الثابتة:
/// - **الأقدم أولاً (FIFO)** وفق اصطلاح المحاسبة في توزيع الدفعات:
///   المرشحون بترتيب التاريخ تصاعدياً، وعند التساوي برقم المستند
///   تصاعدياً — ترتيب حتمي بلا عشوائية ولا حالات حافة.
/// - **لا يُخصص لمستند أكثر من متبقيه**، ولا يُوزع مجموع أكثر من
///   مبلغ الدفعة — التسامح نفسه في محرك المطابقة (سنت + 0.05%).
/// - **لا جمع عبر العملات**: مستند بعملة أخرى لا يدخل الخطة أبداً،
///   وعدده يُذكر في التحذيرات كما في محرك المطابقة.
/// - **مستند بتاريخ لاحق لتاريخ الدفعة لا يدخل الخطة** — لا يمكن
///   أن تكون الدفعة عليه، وعدده يُذكر كما في محرك المطابقة.
/// - **العرض فقط**: الخطة اقتراح لا يسجل دفعة تلقائياً أبداً —
///   تسجيل كل جزء يتم بيد المستخدم من محرر كل مستند عبر مسار
///   الدفعات الأم، لا مسار حفظ ثانٍ ولا حفظ صامت.
/// - **لا استثناءات للمستخدم**: كل خلل يتحول تحذيراً عربياً واضحاً
///   ونتيجة فارغة آمنة.
library;

import 'payment_matching_engine.dart';
import 'text_utils.dart';

/// لاحقة العملة في النص العربي — فاعلية على مستوى المكتبة لاستخدامها
/// في الأسطر الجاهزة للعرض.
String _curSuffix(String currency) =>
    currency.trim().isEmpty ? '' : ' ${currency.trim()}';

/// خطة توزيع واحدة: جزء من الدفعة مخصص لمستند واحد.
class PaymentAllocationEntry {
  const PaymentAllocationEntry({
    required this.doc,
    required this.allocated,
    required this.remainingAfter,
  });

  /// المستند الموزع عليه هذا الجزء.
  final OpenDocCandidate doc;

  /// الجزء المخصص من الدفعة لهذا المستند.
  final double allocated;

  /// المتبقي على المستند بعد هذا التوزيع (المتبقي الأم − المخصص).
  final double remainingAfter;

  /// سطر عربي جاهز للعرض في بطاقة الخطة.
  String get summaryLine =>
      '${doc.docNumber} — يُخصص له ${fmtMoneyEngine(allocated)}'
      '${_curSuffix(doc.currency)}، والمتبقي بعده '
      '${fmtMoneyEngine(remainingAfter)}${_curSuffix(doc.currency)}';
}

/// خطة التوزيع الكاملة: الأسطر بالترتيب + الفائض + التحذيرات.
class PaymentAllocationPlan {
  const PaymentAllocationPlan({
    required this.entries,
    required this.allocatedTotal,
    required this.unallocated,
    required this.warnings,
  });

  /// أسطر الخطة بترتيب التوزيع (الأقدم أولاً).
  final List<PaymentAllocationEntry> entries;

  /// مجموع ما وُزع فعلاً من الدفعة.
  final double allocatedTotal;

  /// الفائض غير الموزع (مبلغ الدفعة − الموزع) — صفر عند التغطية
  /// الكاملة.
  final double unallocated;

  /// تحذيرات عربية تشرح الاستبعادات والفائض.
  final List<String> warnings;

  /// هل الخطة توزيعاً حقيقياً على أكثر من مستند؟
  bool get isMultiDoc => entries.length >= 2;
}

/// محرك التوزيع — دوال ثابتة نقية بلا حالة.
class PaymentAllocationEngine {
  /// تشغيل التوزيع على قائمة مرشحين. لا استثناءات — كل خلل يتحول
  /// تحذيراً عربياً ونتيجة فارغة. [probe] هو الدفعة الواردة نفسها
  /// التي تُمرر لمحرك المطابقة — لا مسار إدخال ثانٍ.
  static PaymentAllocationPlan allocate(
    IncomingPaymentProbe probe,
    List<OpenDocCandidate> candidates,
  ) {
    final warnings = <String>[];

    // 1) صحة مبلغ الدفعة أولاً — نفس فحص محرك المطابقة حرفياً.
    if (!probe.amount.isFinite || probe.amount <= 0) {
      return PaymentAllocationPlan(
        entries: const [],
        allocatedTotal: 0,
        unallocated: 0,
        warnings: ['مبلغ الدفعة غير صالح — أدخل مبلغاً موجباً صحيحاً.'],
      );
    }

    // 2) فلتر العملة: لا جمع عبر العملات أبداً. عملة الدفعة الفارغة
    //    تُفحص كل العملات بتحذير صريح.
    final probeCurrency = probe.currency.trim();
    final probeCurNorm = probeCurrency.isEmpty
        ? ''
        : normalizeArabic(probeCurrency);
    var pool = <OpenDocCandidate>[];
    var otherCurrencyOpen = 0;
    for (final c in candidates) {
      if (c.remaining <= exactEpsilonOf(c.remaining)) continue; // ليس مفتوحاً
      final cCurNorm = normalizeArabic(c.currency);
      if (probeCurNorm.isEmpty) {
        pool.add(c);
        continue;
      }
      if (cCurNorm == probeCurNorm) {
        pool.add(c);
      } else {
        otherCurrencyOpen++;
      }
    }
    if (probeCurNorm.isEmpty && candidates.isNotEmpty) {
      warnings.add(
        'لم تُحدَّد عملة الدفعة — فُحصت المستندات المفتوحة بكل العملات.',
      );
    }
    if (pool.isEmpty) {
      if (otherCurrencyOpen > 0) {
        warnings.add(
          'لا توجد مستندات غير مسددة بعملة الدفعة ($probeCurrency) — '
          'المستندات المفتوحة بغيرها: $otherCurrencyOpen. '
          'لا تُجمع العملات تلقائياً.',
        );
      } else {
        warnings.add('لا توجد مستندات غير مسددة أصلاً — كل ما هو مفتوح مسدد.');
      }
      return PaymentAllocationPlan(
        entries: const [],
        allocatedTotal: 0,
        unallocated: 0,
        warnings: warnings,
      );
    }

    // 3) فلتر التاريخ: مستند بتاريخ لاحق لتاريخ الدفعة لا يدخل
    //    الخطة — يُستبعد ويُذكر عدده كما في محرك المطابقة.
    final probeDate = normalizeArabic(probe.dateIso);
    final datesValid = _validIso(probe.dateIso);
    var futureDocs = 0;
    final kept = <OpenDocCandidate>[];
    for (final c in pool) {
      if (datesValid &&
          _validIso(c.dateIso) &&
          normalizeArabic(c.dateIso).compareTo(probeDate) > 0) {
        futureDocs++;
        continue;
      }
      kept.add(c);
    }
    pool = kept;
    if (pool.isEmpty) {
      warnings.add(
        futureDocs > 0
            ? 'كل المستندات المفتوحة بعملة الدفعة بتاريخ لاحق لتاريخ '
                  'الدفعة (عددها: $futureDocs) — لا توزيع عليها.'
            : 'لا توجد مستندات مرشحة بعملة الدفعة.',
      );
      return PaymentAllocationPlan(
        entries: const [],
        allocatedTotal: 0,
        unallocated: 0,
        warnings: warnings,
      );
    }
    if (futureDocs > 0) {
      warnings.add(
        'استُبعد $futureDocs مستند بتاريخ لاحق لتاريخ الدفعة — '
        'لا توزيع على مستندات ما بعد تاريخ الاستلام.',
      );
    }

    // 4) هل التوزيع مطلوب أصلاً؟ الدفعة التي يغطيها أكبر متبقي
    //    وحده تُسجل على ذلك المستند دون تقسيم — التوزيع للمبلغ
    //    الذي يتجاوز أكبر متبقي بين المرشحين فقط.
    final largest = pool
        .reduce((a, b) => a.remaining >= b.remaining ? a : b)
        .remaining;
    if (probe.amount <= largest + exactEpsilonOf(probe.amount)) {
      return PaymentAllocationPlan(
        entries: const [],
        allocatedTotal: 0,
        unallocated: 0,
        warnings: warnings,
      );
    }

    // 5) الترتيب الحتمي: الأقدم أولاً (FIFO وفق اصطلاح المحاسبة)،
    //    وعند تساوي التاريخ برقم المستند تصاعدياً.
    final ordered = [...pool]
      ..sort((a, b) {
        final byDate = normalizeArabic(
          a.dateIso,
        ).compareTo(normalizeArabic(b.dateIso));
        if (byDate != 0) return byDate;
        return a.docNumber.compareTo(b.docNumber);
      });

    // 6) التوزيع الجيبي: كل مستند يأخذ أصغر ما بين متبقيه وما بقي
    //    من الدفعة، بلا تجاوز أبداً.
    var amountLeft = probe.amount;
    final entries = <PaymentAllocationEntry>[];
    for (final c in ordered) {
      if (amountLeft <= exactEpsilonOf(probe.amount)) break;
      final take = c.remaining < amountLeft ? c.remaining : amountLeft;
      entries.add(
        PaymentAllocationEntry(
          doc: c,
          allocated: take,
          remainingAfter: c.remaining - take,
        ),
      );
      amountLeft -= take;
    }

    // 7) الفائض غير الموزع إن وُجد.
    final allocatedTotal = entries.fold<double>(
      0,
      (sum, e) => sum + e.allocated,
    );
    final unallocated = probe.amount - allocatedTotal;
    if (unallocated > exactEpsilonOf(probe.amount)) {
      warnings.add(
        'فائض غير موزع: ${fmtMoneyEngine(unallocated)}'
        '${_curSuffix(probeCurrency)} — مجموع متبقي المستندات المفتوحة '
        'أقل من الدفعة. راجع الحالة أو سجّل الفائض بقرارك الخاص.',
      );
    }

    // 8) التحقق الذاتي: الموزع لا يتجاوز الدفعة أبداً، وكل مستند
    //    لا يأخذ أكثر من متبقيه — حصن ضد أي انحراف مستقبلي.
    assert(
      allocatedTotal <= probe.amount + exactEpsilonOf(probe.amount),
      'مجموع التوزيع تجاوز مبلغ الدفعة — خطأ داخلي',
    );
    for (final e in entries) {
      assert(
        e.allocated <= e.doc.remaining + exactEpsilonOf(e.doc.remaining) &&
            e.remainingAfter >= -exactEpsilonOf(e.doc.remaining),
        'توزيع تجاوز متبقي المستند ${e.doc.docNumber} — خطأ داخلي',
      );
    }

    return PaymentAllocationPlan(
      entries: entries,
      allocatedTotal: allocatedTotal,
      unallocated: unallocated,
      warnings: warnings,
    );
  }

  /// تسامح «مبلغ يطابق متبقي المستند»: سنت واحد + 0.05% من المبلغ
  /// — نفس اصطلاح `PaymentMatchingEngine.exactEpsilon` حرفياً.
  static double exactEpsilonOf(double amount) => 0.01 + amount * 0.0005;

  /// صحة صيغة ISO للتاريخ (سنة-شهر-يوم على الأقل) قبل المقارنة
  /// النصية — نفس فحص محرك المطابقة حرفياً.
  static bool _validIso(String iso) {
    final s = iso.trim();
    if (s.length < 10) return false;
    return DateTime.tryParse(s) != null;
  }
}
