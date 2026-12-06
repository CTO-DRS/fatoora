/// مركز صحة البيانات: فحص دوري شامل لاكتشاف مشاكل البيانات المحاسبية.
///
/// كل فحص يعطي: المستوى (تحذير/خطأ)، رسالة عربية واضحة، ومرجعاً
/// قابلًا للنقر إن وُجد. لا يعدل أي بيانات — فقط يفحص ويقترح.
///
/// دفعة التحصين (2.3.1):
/// - فحص «المدفوع يتجاوز الإجمالي» صار مستقلاً عن وجود سجلات دفعات،
///   ويحسب الأكبر بين المبلغ المدفوع ومجموع الدفعات المسجلة — فلا
///   يفلت تجاوز مُدخل مباشرة دون دفعات مرصودة.
/// - فحص «أسطر القيد ثنائية الطرف»: حركة تجمع مديناً ودائناً في السطر
///   نفسه تخالف اصطلاح القيد المزدوج وتشوش الأرصدة.
/// - فحص «مبالغ سالبة أو غير صالحة»: الكميات والأسعار والتكاليف
///   والمدفوع والخصم والضريبة والقيود — سالبة أو غير منتهية (NaN/∞)
///   هي بيانات معطوبة مهما كان مصدرها (استيراد/ترحيل قديم).
/// - توحيد العملات في فحص توازن الدفتر: `sar` و`SAR` عملة واحدة،
///   والقيم المعطوبة تُستبعد من الجمع حتى لا تُفسد حكم التوازن.
library;

import '../models/expense.dart';
import '../models/invoice.dart';
import '../models/invoice_item.dart';
import '../models/journal.dart';
import '../models/payment.dart';

/// نصف سنت للتسامح عند مقارنة المبالغ في الفحوص.
const double kHealthAmountEpsilon = 0.01;

enum HealthLevel { ok, warning, error }

enum HealthCheck {
  incompleteDocs,
  paidMismatch,
  overpaidDocs,
  invalidAmounts,
  itemsWithoutCost,
  unbalancedStock,
  journalTwoSided,
  duplicateCustomers,
  missingContact,
  orphanPayments,
}

extension HealthCheckX on HealthCheck {
  String get label {
    switch (this) {
      case HealthCheck.incompleteDocs:
        return 'مستندات ناقصة البيانات';
      case HealthCheck.paidMismatch:
        return 'عدم تطابق المدفوع مع الدفعات';
      case HealthCheck.overpaidDocs:
        return 'مدفوع يتجاوز الإجمالي';
      case HealthCheck.invalidAmounts:
        return 'مبالغ سالبة أو غير صالحة';
      case HealthCheck.itemsWithoutCost:
        return 'أصناف بلا تكلفة';
      case HealthCheck.unbalancedStock:
        return 'حركات مخزون غير متوازنة';
      case HealthCheck.journalTwoSided:
        return 'أسطر قيد ثنائية الطرف';
      case HealthCheck.duplicateCustomers:
        return 'عملاء مكررون';
      case HealthCheck.missingContact:
        return 'عملاء بلا بيانات تواصل';
      case HealthCheck.orphanPayments:
        return 'دفعات بلا مستندات';
    }
  }
}

/// مشكلة مفردة أعادها الفحص.
class HealthIssue {
  const HealthIssue({
    required this.check,
    required this.level,
    required this.message,
    this.docId,
    this.docNumber,
  });

  final HealthCheck check;
  final HealthLevel level;
  final String message;
  final int? docId;
  final String? docNumber;
}

/// تقرير الصحة الكامل.
class HealthReport {
  const HealthReport({required this.issues, required this.checkedDocs});

  final List<HealthIssue> issues;
  final int checkedDocs;

  int get errors => issues.where((e) => e.level == HealthLevel.error).length;
  int get warnings =>
      issues.where((e) => e.level == HealthLevel.warning).length;

  /// درجة صحة عامة 0..100 (تنقص بالمشاكل).
  int get score {
    if (checkedDocs == 0) return 100;
    final penalty = errors * 8 + warnings * 3;
    return (100 - penalty).clamp(0, 100);
  }

  bool get isHealthy => errors == 0 && warnings == 0;
}

/// المحرك (نقي دون Flutter وقابل للاختبار).
class DataHealthEngine {
  DataHealthEngine._();

  /// الفحص الشامل.
  ///
  /// [duplicateClientNames] أسماء العملاء المطبعية المكررة (من المحرك الآخر)،
  /// و[expenses] مصروفات تُفحص مبالغها للكشف عن السالب وغير الصالح.
  static HealthReport check({
    required List<InvoiceDoc> docs,
    List<String> duplicateClientNames = const [],
    List<ExpenseRecord> expenses = const [],
  }) {
    final issues = <HealthIssue>[];
    for (final doc in docs) {
      // 1. مستندات ناقصة البيانات: فاتورة معتمدة بلا عميل أو بلا أسطر.
      if (!doc.isDraft && doc.docType == DocType.invoice) {
        if (doc.clientName.trim().isEmpty) {
          issues.add(
            HealthIssue(
              check: HealthCheck.incompleteDocs,
              level: HealthLevel.warning,
              message: '${doc.docNumber}: فاتورة بدون اسم عميل',
              docId: doc.id,
              docNumber: doc.docNumber,
            ),
          );
        }
        if (doc.itemsCount == 0) {
          issues.add(
            HealthIssue(
              check: HealthCheck.incompleteDocs,
              level: HealthLevel.warning,
              message: '${doc.docNumber}: فاتورة بدون أصناف',
              docId: doc.id,
              docNumber: doc.docNumber,
            ),
          );
        }
      }

      // 2. تطابق المدفوع مع مجموع الدفعات (فقط حين توجد دفعات مرصودة).
      if (doc.payments.isNotEmpty) {
        final total = PaymentMath.total(doc.payments);
        final diff = (doc.paidAmount - total).abs();
        if (diff > kHealthAmountEpsilon) {
          issues.add(
            HealthIssue(
              check: HealthCheck.paidMismatch,
              level: HealthLevel.error,
              message:
                  '${doc.docNumber}: المدفوع (${doc.paidAmount.toStringAsFixed(2)}) '
                  'لا يطابق مجموع الدفعات (${total.toStringAsFixed(2)})',
              docId: doc.id,
              docNumber: doc.docNumber,
            ),
          );
        }
      }

      // 2ب. المدفوع يتجاوز الإجمالي — فحص مستقل عن سجلات الدفعات:
      // المبلغ المدفوع قد يُدخل مباشرة على المستند دون أي دفعة مرصودة،
      // وقد تتخطى الدفعات نفسها الإجمالي قبل تحديث حقل المدفوع.
      // نأخذ الأكبر بين الطرفين حتى لا يفلت أي شكل من التجاوز.
      if (doc.paymentTracked) {
        final grand = doc.grandTotal;
        if (grand.isFinite) {
          final paid = doc.paidAmount.isFinite && doc.paidAmount >= 0
              ? doc.paidAmount
              : 0.0;
          final payTotal = PaymentMath.total(doc.payments);
          final effective = paid > payTotal ? paid : payTotal;
          if (effective > grand + kHealthAmountEpsilon) {
            issues.add(
              HealthIssue(
                check: HealthCheck.overpaidDocs,
                level: HealthLevel.error,
                message:
                    '${doc.docNumber}: المدفوع (${effective.toStringAsFixed(2)}) '
                    'يتجاوز إجمالي المستند (${grand.toStringAsFixed(2)}) — '
                    'راجع الدفعات أو المبلغ المدفوع',
                docId: doc.id,
                docNumber: doc.docNumber,
              ),
            );
          }
        }
      }

      // 2ج. مبالغ المستند السالبة أو غير الصالحة (غير منتهية).
      _checkDocAmounts(doc, issues);

      // 3. الأسطر بلا تكلفة (يحد من دقة الربحية).
      for (final item in doc.items) {
        if (item.isEmpty) continue;
        if ((item.cost == null || item.cost! <= 0) &&
            doc.docType == DocType.invoice &&
            !doc.isDraft) {
          issues.add(
            HealthIssue(
              check: HealthCheck.itemsWithoutCost,
              level: HealthLevel.warning,
              message:
                  '${doc.docNumber}: «${item.type}» بلا تكلفة — الربحية ستكون ناقصة',
              docId: doc.id,
              docNumber: doc.docNumber,
            ),
          );
          break; // تحذير واحد لكل مستند كافٍ
        }
      }

      // 3ب. مبالغ الأسطر السالبة أو غير الصالحة.
      _checkItemAmounts(doc, issues);
    }

    // 4. أسماء عملاء مكررة.
    for (final name in duplicateClientNames) {
      issues.add(
        HealthIssue(
          check: HealthCheck.duplicateCustomers,
          level: HealthLevel.warning,
          message: 'يوجد أكثر من سجل باسم «$name» — يُنصح بالدمج',
        ),
      );
    }

    // 5. مبالغ المصروفات السالبة أو غير الصالحة.
    for (final e in expenses) {
      final label = e.title.trim().isEmpty ? 'مصروف بلا عنوان' : e.title.trim();
      if (!e.amount.isFinite) {
        issues.add(
          HealthIssue(
            check: HealthCheck.invalidAmounts,
            level: HealthLevel.error,
            message: 'المصروف «$label»: مبلغ غير صالح (غير منتهي)',
          ),
        );
      } else if (e.amount < 0) {
        issues.add(
          HealthIssue(
            check: HealthCheck.invalidAmounts,
            level: HealthLevel.error,
            message:
                'المصروف «$label»: مبلغ سالب (${e.amount.toStringAsFixed(2)})',
          ),
        );
      }
    }

    return HealthReport(issues: issues, checkedDocs: docs.length);
  }

  /// فحص مبالغ رأس المستند: المدفوع والخصم ونسبة الضريبة.
  static void _checkDocAmounts(InvoiceDoc doc, List<HealthIssue> issues) {
    final n = doc.docNumber;
    if (!doc.paidAmount.isFinite) {
      issues.add(
        HealthIssue(
          check: HealthCheck.invalidAmounts,
          level: HealthLevel.error,
          message: '$n: المبلغ المدفوع غير صالح (غير منتهي)',
          docId: doc.id,
          docNumber: doc.docNumber,
        ),
      );
    } else if (doc.paidAmount < 0) {
      issues.add(
        HealthIssue(
          check: HealthCheck.invalidAmounts,
          level: HealthLevel.error,
          message:
              '$n: المبلغ المدفوع سالب (${doc.paidAmount.toStringAsFixed(2)})',
          docId: doc.id,
          docNumber: doc.docNumber,
        ),
      );
    }
    if (!doc.discount.isFinite || doc.discount < 0) {
      final shown = doc.discount.isFinite
          ? doc.discount.toStringAsFixed(2)
          : doc.discount.toString();
      issues.add(
        HealthIssue(
          check: HealthCheck.invalidAmounts,
          level: HealthLevel.error,
          message: '$n: الخصم سالب أو غير صالح ($shown)',
          docId: doc.id,
          docNumber: doc.docNumber,
        ),
      );
    }
    if (!doc.vatRate.isFinite) {
      issues.add(
        HealthIssue(
          check: HealthCheck.invalidAmounts,
          level: HealthLevel.error,
          message: '$n: نسبة الضريبة غير صالحة (غير منتهية)',
          docId: doc.id,
          docNumber: doc.docNumber,
        ),
      );
    } else if (doc.vatRate < 0 || doc.vatRate > 100) {
      issues.add(
        HealthIssue(
          check: HealthCheck.invalidAmounts,
          level: HealthLevel.warning,
          message:
              '$n: نسبة الضريبة خارج النطاق (${doc.vatRate.toStringAsFixed(2)}%) '
              '— الحساب يقصّها إلى 0-100 لكن يُنصح بتصحيح الإدخال',
          docId: doc.id,
          docNumber: doc.docNumber,
        ),
      );
    }
    // دفعات مسجلة بمبالغ سالبة أو غير منتهية (تصل من التخزين أو الاستيراد).
    for (final p in doc.payments) {
      if (!p.amount.isFinite) {
        issues.add(
          HealthIssue(
            check: HealthCheck.invalidAmounts,
            level: HealthLevel.error,
            message: '$n: دفعة بتاريخ ${p.dateIso} بمبلغ غير صالح (غير منتهي)',
            docId: doc.id,
            docNumber: doc.docNumber,
          ),
        );
      } else if (p.amount < 0) {
        issues.add(
          HealthIssue(
            check: HealthCheck.invalidAmounts,
            level: HealthLevel.error,
            message:
                '$n: دفعة بتاريخ ${p.dateIso} بمبلغ سالب '
                '(${p.amount.toStringAsFixed(2)})',
            docId: doc.id,
            docNumber: doc.docNumber,
          ),
        );
      }
    }
  }

  /// فحص مبالغ الأسطر: الكمية والسعر وسعر الجملة والتكلفة.
  static void _checkItemAmounts(InvoiceDoc doc, List<HealthIssue> issues) {
    for (final InvoiceItem item in doc.items) {
      if (item.isEmpty) continue;
      final name = item.type.trim().isEmpty
          ? item.code.trim()
          : item.type.trim();
      final label = name.isEmpty ? 'سطر بلا اسم' : name;
      _checkItemField(
        doc,
        issues,
        label: label,
        fieldLabel: 'الكمية',
        value: item.quantity,
      );
      _checkItemField(
        doc,
        issues,
        label: label,
        fieldLabel: 'السعر',
        value: item.unitPrice,
      );
      _checkItemField(
        doc,
        issues,
        label: label,
        fieldLabel: 'كمية الجملة',
        value: item.wholesaleQty,
      );
      _checkItemField(
        doc,
        issues,
        label: label,
        fieldLabel: 'سعر الجملة',
        value: item.wholesalePrice,
      );
      _checkItemField(
        doc,
        issues,
        label: label,
        fieldLabel: 'التكلفة',
        value: item.cost,
      );
    }
  }

  /// فحص حقل رقمي واحد في سطر صنف.
  static void _checkItemField(
    InvoiceDoc doc,
    List<HealthIssue> issues, {
    required String label,
    required String fieldLabel,
    required double? value,
  }) {
    if (value == null) return;
    if (!value.isFinite) {
      issues.add(
        HealthIssue(
          check: HealthCheck.invalidAmounts,
          level: HealthLevel.error,
          message:
              '${doc.docNumber}: «$label» — $fieldLabel غير صالح (غير منتهي)',
          docId: doc.id,
          docNumber: doc.docNumber,
        ),
      );
    } else if (value < 0) {
      issues.add(
        HealthIssue(
          check: HealthCheck.invalidAmounts,
          level: HealthLevel.error,
          message:
              '${doc.docNumber}: «$label» — $fieldLabel سالب '
              '(${value.toStringAsFixed(2)})',
          docId: doc.id,
          docNumber: doc.docNumber,
        ),
      );
    }
  }

  /// فحص توازن دفتر الأستاذ مع توحيد العملات ونظافة القيم.
  ///
  /// القواعد:
  /// - العملة تُوحَّد قبل التجميع (`sar` و`SAR` مفتاح واحد) — التوازن
  ///   يُفحص لكل عملة على حدة ولا تُخلط العملات أبداً.
  /// - السطر الذي يجمع مديناً ودائناً معاً يُبلّغ كخطأ مستقل (يخالف
  ///   اصطلاح القيد المزدوج)، ويدخل في الجمع لطرفيه كما هو مكتوب.
  /// - السطر ذو القيم السالبة أو غير المنتهية يُبلّغ كخطأ ويُستبعد من
  ///   جمع التوازن حتى لا تُفسد قيمة معطوبة حكم التوازن كله.
  static List<HealthIssue> checkLedger(List<JournalEntry> entries) {
    final issues = <HealthIssue>[];
    final debitByCurrency = <String, double>{};
    final creditByCurrency = <String, double>{};
    for (final e in entries) {
      final cur = normalizeCurrencyKey(e.currency);
      final when = e.dateIso.isEmpty ? 'بلا تاريخ' : e.dateIso;
      final ref = 'الحركة [$when / ${LedgerAccount.label(e.account)}]';

      // سطر ثنائي الطرف: مدين ودائن في السطر نفسه.
      if (e.debit > kHealthAmountEpsilon && e.credit > kHealthAmountEpsilon) {
        issues.add(
          HealthIssue(
            check: HealthCheck.journalTwoSided,
            level: HealthLevel.error,
            message:
                '$ref تجمع مديناً (${e.debit.toStringAsFixed(2)}) ودائناً '
                '(${e.credit.toStringAsFixed(2)}) في السطر نفسه — '
                'فصل الطرفين إلى سطرين مستقلين',
          ),
        );
      }

      // قيم سالبة أو غير منتهية: خطأ مستقل واستبعاد من الجمع.
      final debitBad = !e.debit.isFinite || e.debit < 0;
      final creditBad = !e.credit.isFinite || e.credit < 0;
      if (debitBad) {
        issues.add(
          HealthIssue(
            check: HealthCheck.invalidAmounts,
            level: HealthLevel.error,
            message: '$ref قيمة المدين سالبة أو غير صالحة — راجع مصدر الإدخال',
          ),
        );
      }
      if (creditBad) {
        issues.add(
          HealthIssue(
            check: HealthCheck.invalidAmounts,
            level: HealthLevel.error,
            message: '$ref قيمة الدائن سالبة أو غير صالحة — راجع مصدر الإدخال',
          ),
        );
      }
      if (debitBad || creditBad) continue; // لا تدخل في جمع التوازن

      debitByCurrency[cur] = (debitByCurrency[cur] ?? 0) + e.debit;
      creditByCurrency[cur] = (creditByCurrency[cur] ?? 0) + e.credit;
    }

    debitByCurrency.forEach((cur, debit) {
      final credit = creditByCurrency[cur] ?? 0;
      final diff = (debit - credit).abs();
      if (diff > 0.02) {
        issues.add(
          HealthIssue(
            check: HealthCheck.unbalancedStock,
            level: HealthLevel.warning,
            message:
                'دفتر الأستاذ${cur.isEmpty ? '' : ' ($cur)'} غير متوازن: '
                'مدين ${debit.toStringAsFixed(2)} مقابل دائن ${credit.toStringAsFixed(2)}',
          ),
        );
      }
    });
    return issues;
  }
}
