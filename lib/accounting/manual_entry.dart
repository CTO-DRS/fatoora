/// الإدخال اليدوي للقيود المحاسبية: نموذج نقّي يحوّل مسودة الشاشة
/// إلى قيد مزدوج متوازن عبر [buildBalancedEntry] نفسه الذي تعتمده
/// خطط الترحيل القياسية — فلا يوجد مسار ثانٍ لبناء القيود.
///
/// القواعد الموروثة من المحرك الأم:
/// - القيد غير المتوازن **يُرفض بناءً** ولا يُسوّى صمتاً أبداً.
/// - السطر الواحد لا يجمع مديناً ودائناً معاً (الشاشة تختار الطرف).
/// - أرقام عربية-هندية وفواصل عربية مقبولة في إدخال المبالغ.
library;

import '../models/journal.dart';
import 'double_entry.dart';

/// طرف السطر في القيد اليدوي — الشاشة تعرضه كزرين لا كحقلين،
/// فالسطر الواحد طرف واحد دائماً.
enum ManualSide { debit, credit }

extension ManualSideX on ManualSide {
  String get labelAr => this == ManualSide.debit ? 'مدين' : 'دائن';
}

/// سطر مسودة واحد في شاشة القيد اليدوي — نصوص الواجهة كما كُتبت،
/// والتحويل إلى أرقام عند البناء فقط، فلا يُفقد ما كتبه المستخدم.
class ManualEntryLine {
  ManualEntryLine({
    this.account = '',
    this.side = ManualSide.debit,
    this.amountText = '',
    this.costCenterId,
    this.note = '',
  });

  /// مفتاح الحساب من الدليل (نفس مفتاح عمود `journal.account`).
  String account;

  ManualSide side;

  /// نص المبلغ كما كتبه المستخدم (أرقام لاتينية أو عربية-هندية).
  String amountText;

  int? costCenterId;

  String note;

  bool get isEmpty =>
      account.trim().isEmpty &&
      amountText.trim().isEmpty &&
      note.trim().isEmpty;

  ManualEntryLine clone() => ManualEntryLine(
    account: account,
    side: side,
    amountText: amountText,
    costCenterId: costCenterId,
    note: note,
  );
}

/// تحليل نص المبلغ بأمان وحياد: أرقام لاتينية، أرقام عربية-هندية
/// (٠-٩) وفارسية (۰-۹)، الفاصلة العشرية العربية (٫) واللاتينية،
/// فاصل الآلاف (٬ والفواصل اللاتينية)، والمسافات بأنواعها.
///
/// يرجع null عند أي نص غير قابل للتحويل أو قيمة سالبة أو غير منتهية —
/// والشاشة تُظهر رسالة عربية بدل القيمة الصامتة.
double? parseAmountText(String raw) {
  var s = raw.trim();
  if (s.isEmpty) return null;
  const easternArabic = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
  const easternPersian = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
  for (var i = 0; i < 10; i++) {
    s = s
        .replaceAll(easternArabic[i], '$i')
        .replaceAll(easternPersian[i], '$i');
  }
  // مسافات عادية وغير قابلة للكسر، وفاصل الآلاف العربي.
  s = s.replaceAll(RegExp(r'[\s\u00A0\u066C\u202F]'), '');
  // فاصلة الآلاف اللاتينية: تُسقط فقط حين تليها ثلاثة أرقام كاملة
  // (1,250.50 → 1250.50) وتُعد فاصلة عشرية في أي موضع آخر.
  s = s.replaceAllMapped(RegExp(r',(\d{3})(?!\d)'), (m) => m.group(1)!);
  s = s.replaceAll(RegExp(r'[,\u066B]'), '.');
  if (!RegExp(r'^\d+(\.\d+)?$').hasMatch(s)) return null;
  final v = double.tryParse(s);
  if (v == null || !v.isFinite || v < 0) return null;
  return v;
}

/// مسودة القيد اليدوي الكامل: تاريخ وعملة ووصف وأسطر، مع مجاميع حية
/// للشاشة وبناء القيد النهائي عبر المحرك الأم.
class ManualEntryDraft {
  ManualEntryDraft({
    required this.dateIso,
    required this.currency,
    required this.description,
    required this.lines,
  });

  final String dateIso;
  final String currency;
  final String description;
  final List<ManualEntryLine> lines;

  /// مجموع الأطراف المدينة (من الأسطر الصالحة فقط).
  double get debitSum {
    var s = 0.0;
    for (final l in lines) {
      if (l.side != ManualSide.debit) continue;
      final v = parseAmountText(l.amountText);
      if (v != null) s += v;
    }
    return s;
  }

  /// مجموع الأطراف الدائنة (من الأسطر الصالحة فقط).
  double get creditSum {
    var s = 0.0;
    for (final l in lines) {
      if (l.side != ManualSide.credit) continue;
      final v = parseAmountText(l.amountText);
      if (v != null) s += v;
    }
    return s;
  }

  /// الفرق المطلق بين الطرفين — صفر على القيد المتوازن.
  double get diff => (debitSum - creditSum).abs();

  /// التوازن بنفس تسامح نصف السنت المعتمد في المحرك الأم.
  bool get isBalanced => diff <= kBalancedEpsilon;

  /// بناء القيد المتوازن: أخطاء الأسطر أولاً (برسائل عربية مرقمة)،
  /// ثم فحوص المحرك الأم (التوازن وعدم جمع الطرفين). عند أي خطأ
  /// يعود بالقائمة دون قيد — لا قيمة جزئية أبداً.
  EntryBuildResult build({required String entryGroup}) {
    final errors = <String>[];
    final journalLines = <JournalLine>[];
    var ordinal = 0;

    for (final l in lines) {
      if (l.isEmpty) continue; // سطر أضيف وترك فارغاً — يُسقط بصمت.
      ordinal++;
      final label = 'السطر $ordinal';
      final account = l.account.trim();
      final amount = parseAmountText(l.amountText);

      if (account.isEmpty && amount == null) {
        errors.add('$label: اختر الحساب وأدخل المبلغ');
        continue;
      }
      if (account.isEmpty) {
        errors.add('$label: اختر الحساب');
        continue;
      }
      if (l.amountText.trim().isEmpty || amount == null) {
        errors.add('$label: المبلغ غير صالح');
        continue;
      }
      if (amount <= kBalancedEpsilon) {
        errors.add('$label: المبلغ يجب أن يكون أكبر من صفر');
        continue;
      }

      journalLines.add(
        JournalLine(
          account: account,
          debit: l.side == ManualSide.debit ? amount : 0,
          credit: l.side == ManualSide.credit ? amount : 0,
          costCenterId: l.costCenterId,
          description: l.note.trim(),
        ),
      );
    }

    if (errors.isNotEmpty) return EntryBuildResult(errors: errors);
    if (journalLines.isEmpty) {
      return EntryBuildResult(errors: ['لا يمكن كتابة قيد بأسطر فارغة']);
    }

    return buildBalancedEntry(
      dateIso: dateIso,
      currency: currency,
      sourceType: JournalSource.manual,
      entryGroup: entryGroup,
      description: description.trim(),
      lines: journalLines,
    );
  }
}
