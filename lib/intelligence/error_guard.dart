/// حارس الأخطاء: فحص فوري لمستند قبل الحفظ.
///
/// يكشف الأسعار غير المنطقية، الكميات غير المعتادة، البيع بأقل من
/// التكلفة، الفواتير المكررة، الانحراف الكبير عن سعر العميل السابق،
/// أخطاء الحساب، تعارض العملة، ونقص البيانات الأساسية.
///
/// الفلسفة: تحذيرات قابلة للتجاوز (تُعطى رسالة واضحة للمستخدم) —
/// لا حجب صارم إلا للأخطاء الحسابية الحقيقية، ودون أحكام قطعية
/// على المستخدم.
library;

import '../models/invoice.dart';
import '../models/invoice_item.dart';
import 'duplicate_detector.dart';
import 'text_utils.dart';

enum GuardSeverity { info, warning, error }

extension GuardSeverityX on GuardSeverity {
  String get label {
    switch (this) {
      case GuardSeverity.info:
        return 'ملاحظة';
      case GuardSeverity.warning:
        return 'تحذير';
      case GuardSeverity.error:
        return 'خطأ';
    }
  }
}

/// رسالة حارس واحدة.
class GuardMessage {
  const GuardMessage({
    required this.severity,
    required this.code,
    required this.message,
  });

  final GuardSeverity severity;

  /// رمز ثابت للبرمجة: price_outlier, quantity_outlier, below_cost,
  /// duplicate, price_deviation, math_error, currency_conflict, missing_data
  final String code;
  final String message;
}

/// السياق التاريخي اللازم للحكم (يُبنى من المستودعات قبل الفحص).
class GuardContext {
  const GuardContext({
    this.avgTotal = 0,
    this.maxKnownPrice = const {},
    this.clientLastPrice = const {},
    this.existingDocKeys = const [],
    this.existingDocs = const [],
    this.defaultCurrency = '',
  });

  /// متوسط إجمالي الفواتير السابقة.
  final double avgTotal;

  /// أعلى سعر معروف لكل صنف (بالمفتاح المطبع: t:سكر).
  final Map<String, double> maxKnownPrice;

  /// آخر سعر لكل عميل لكل صنف (عميل|صنف).
  final Map<String, double> clientLastPrice;

  /// بصمات المستندات الموجودة لمنع التكرار.
  final List<String> existingDocKeys;

  /// المستندات المؤهلة لكشف التشابه القريب (نوع وعميل ومبلغ وتاريخ).
  final List<InvoiceDoc> existingDocs;

  final String defaultCurrency;
}

/// المحرك (نقي دون Flutter وقابل للاختبار).
class ErrorGuard {
  ErrorGuard._();

  /// بصمة تكرار مستند: عميل + إجمالي + تاريخ.
  static String docKey(InvoiceDoc doc) =>
      '${doc.docType.name}|${doc.currency.trim().toUpperCase()}|'
      '${normalizeArabic(doc.clientName)}|'
      '${doc.grandTotal.toStringAsFixed(2)}|${doc.dateIso}';

  /// الفحص الكامل لمستند واحد.
  static List<GuardMessage> inspect(InvoiceDoc doc, GuardContext ctx) {
    final out = <GuardMessage>[];
    final valid = doc.items.where((e) => !e.isEmpty).toList();

    // 1. نقص البيانات الأساسية.
    if (doc.docType == DocType.invoice && doc.clientName.trim().isEmpty) {
      out.add(
        const GuardMessage(
          severity: GuardSeverity.warning,
          code: 'missing_data',
          message: 'الفاتورة بدون اسم عميل — يُنصح بإدخاله لتتبع الديون',
        ),
      );
    }
    if (valid.isEmpty) {
      out.add(
        const GuardMessage(
          severity: GuardSeverity.error,
          code: 'missing_data',
          message: 'لا توجد أصناف في المستند',
        ),
      );
    }

    // 2. العملة غير المتوافقة.
    final cur = doc.currency.trim();
    if (ctx.defaultCurrency.isNotEmpty &&
        cur.isNotEmpty &&
        cur != ctx.defaultCurrency) {
      out.add(
        GuardMessage(
          severity: GuardSeverity.info,
          code: 'currency_conflict',
          message:
              'عملة المستند ($cur) تختلف عن العملة الافتراضية (${ctx.defaultCurrency}) '
              '— التقارير تفصل العملات تلقائياً ولا تُجمع معاً',
        ),
      );
    }

    // 3. فحص كل سطر: سعر/كمية/تكلفة.
    for (final item in valid) {
      final key = _itemKey(item);
      final price = item.hasWholesaleData
          ? (item.wholesalePrice ?? 0)
          : (item.unitPrice ?? 0);
      final qty = item.quantity ?? item.wholesaleQty ?? 0;

      // سعر غير منطقي (سالب أو أعلى بـ 10x من أعلى سعر معروف).
      if (price < 0) {
        out.add(
          GuardMessage(
            severity: GuardSeverity.error,
            code: 'math_error',
            message: '«${item.type}»: سعر سالب غير صحيح',
          ),
        );
      } else if (price == 0 && qty > 0) {
        out.add(
          GuardMessage(
            severity: GuardSeverity.info,
            code: 'missing_data',
            message: '«${item.type}»: بدون سعر',
          ),
        );
      } else {
        final knownMax = ctx.maxKnownPrice[key] ?? 0;
        if (knownMax > 0 && price > knownMax * 10) {
          out.add(
            GuardMessage(
              severity: GuardSeverity.warning,
              code: 'price_outlier',
              message:
                  '«${item.type}»: السعر $price أعلى بكثير من أعلى سعر معروف '
                  '($knownMax) — تحقق من صحة الإدخال',
            ),
          );
        }
        // انحراف عن سعر العميل السابق (>50% ارتفاع).
        final lastForClient =
            ctx.clientLastPrice['${doc.clientName.trim()}|$key'];
        if (lastForClient != null &&
            lastForClient > 0 &&
            price > lastForClient * 1.5) {
          out.add(
            GuardMessage(
              severity: GuardSeverity.warning,
              code: 'price_deviation',
              message:
                  '«${item.type}»: السعر $price أعلى من آخر سعر لهذا العميل '
                  '($lastForClient) بأكثر من 50%',
            ),
          );
        }
        // بيع بأقل من التكلفة (إن عُرفت التكلفة في السطر).
        if (item.cost != null && item.cost! > 0 && price > 0) {
          final costPerUnit = item.cost!;
          if (price < costPerUnit) {
            out.add(
              GuardMessage(
                severity: GuardSeverity.warning,
                code: 'below_cost',
                message:
                    '«${item.type}»: البيع بسعر $price أقل من التكلفة '
                    '$costPerUnit — ربح السطر سالب',
              ),
            );
          }
        }
      }

      // كمية غير معتادة (سالبة أو صفرية مع سعر).
      if (qty < 0) {
        out.add(
          GuardMessage(
            severity: GuardSeverity.error,
            code: 'quantity_outlier',
            message: '«${item.type}»: كمية سالبة',
          ),
        );
      } else if (qty == 0 && price > 0) {
        out.add(
          GuardMessage(
            severity: GuardSeverity.info,
            code: 'missing_data',
            message: '«${item.type}»: بدون كمية',
          ),
        );
      }
    }

    // 4. أخطاء الحساب: إجمالي سالب أو خصم أكبر من المجموع.
    if (doc.discountAmount > doc.totalAmount + 0.01) {
      out.add(
        const GuardMessage(
          severity: GuardSeverity.error,
          code: 'math_error',
          message: 'الخصم أكبر من مجموع الأسطر',
        ),
      );
    }
    if (doc.grandTotal < 0) {
      out.add(
        const GuardMessage(
          severity: GuardSeverity.error,
          code: 'math_error',
          message: 'الإجمالي النهائي سالب',
        ),
      );
    }

    // 5. فاتورة مكررة (نفس العميل والمبلغ والتاريخ).
    var exactDuplicate = false;
    if (doc.id == null) {
      // الفحص للمستند الجديد فقط.
      final key = docKey(doc);
      if (ctx.existingDocKeys.contains(key) && doc.grandTotal > 0) {
        exactDuplicate = true;
        out.add(
          GuardMessage(
            severity: GuardSeverity.warning,
            code: 'duplicate',
            message:
                'يوجد مستند بنفس العميل والإجمالي والتاريخ — تأكد أنه ليس مكرراً',
          ),
        );
      }
    }

    // 6. تشابه قريب: اسم العميل قد يختلف بهجاء بسيط، مع مبلغ وتاريخ قريبين.
    // لا نكرر التحذير إذا وُجد تطابق كامل، ولا نقارن عملات مختلفة.
    if (!exactDuplicate) {
      final candidate = DuplicateDetector.findPotentialDuplicate(
        current: doc,
        existing: ctx.existingDocs,
      );
      if (candidate != null) {
        out.add(
          GuardMessage(
            severity: GuardSeverity.warning,
            code: 'possible_duplicate',
            message:
                'قد يكون هذا المستند قريباً من ${candidate.document.docNumber} '
                'لنفس العميل تقريباً وبمبلغ وتاريخ متقاربين — راجع قبل الحفظ',
          ),
        );
      }
    }

    return out;
  }

  /// مفتاح الصنف المطبع (نص مطبع أو كود).
  static String _itemKey(InvoiceItem item) {
    final type = item.type.trim();
    if (type.isNotEmpty) return 't:$type';
    return 'c:${item.code.trim()}';
  }

  /// بناء سياق من قائمة مستندات سابقة (يُستدعى قبل فحص مستند جديد).
  static GuardContext contextFrom(
    List<InvoiceDoc> docs,
    String defaultCurrency,
  ) {
    double total = 0;
    int n = 0;
    final maxPrice = <String, double>{};
    final clientPrice = <String, double>{};
    final keys = <String>[];
    final eligibleDocs = <InvoiceDoc>[];
    for (final d in docs) {
      if (d.isDraft || d.docStatus == DocStatus.cancelled) continue;
      eligibleDocs.add(d);
      if (d.grandTotal > 0) {
        total += d.grandTotal;
        n++;
      }
      keys.add(docKey(d));
      for (final it in d.items) {
        if (it.isEmpty) continue;
        final key = _itemKey(it);
        final price = it.hasWholesaleData
            ? (it.wholesalePrice ?? 0)
            : (it.unitPrice ?? 0);
        if (price > 0) {
          final curMax = maxPrice[key] ?? 0;
          if (price > curMax) maxPrice[key] = price;
          // آخر سعر للعميل: آخر مستند بالوقت يفوز — نعتمد الترتيب الممرر
          // (الأحدث أولاً) ونكتب فقط عند عدم وجود قيمة.
          final ck = '${d.clientName.trim()}|$key';
          clientPrice.putIfAbsent(ck, () => price);
        }
      }
    }
    return GuardContext(
      avgTotal: n > 0 ? total / n : 0,
      maxKnownPrice: maxPrice,
      clientLastPrice: clientPrice,
      existingDocKeys: keys,
      existingDocs: eligibleDocs,
      defaultCurrency: defaultCurrency,
    );
  }
}
