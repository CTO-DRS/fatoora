/// المرحلة ب: فهم أوامر السندات بالعربية محلياً (بلا إنترنت) وتحويلها إلى
/// مقترح إجراء ينتظر تأكيد التاجر قبل أي كتابة.
library;

import '../models/payment.dart';
import 'assistant_engine.dart';

enum ActionKind { receiptVoucher, paymentVoucher }

class ActionProposal {
  ActionProposal({
    required this.kind,
    this.party = '',
    this.amount,
    this.method = PaymentMethod.cash,
    this.purpose = '',
  });

  final ActionKind kind;
  String party;
  double? amount;
  PaymentMethod method;
  String purpose;

  bool get isReceipt => kind == ActionKind.receiptVoucher;
  bool get complete => party.trim().isNotEmpty && (amount ?? 0) > 0;

  String get title => isReceipt ? 'سند قبض' : 'سند صرف';

  /// سؤال الحقل الناقص (أو null إن اكتمل).
  String? get missingQuestion {
    if (party.trim().isEmpty) {
      return isReceipt ? 'ممن استلمت المبلغ؟' : 'لمن دفعت المبلغ؟';
    }
    if ((amount ?? 0) <= 0) return 'كم المبلغ؟';
    return null;
  }

  String summary(String currency) {
    final a = amount ?? 0;
    final amt = a == a.roundToDouble()
        ? a.toStringAsFixed(0)
        : a.toStringAsFixed(2);
    return '$title ${isReceipt ? 'من' : 'إلى'} ${party.trim()} '
        'بمبلغ $amt $currency (${method.label})'
        '${purpose.isNotEmpty ? '، البيان: $purpose' : ''}';
  }
}

class ActionParser {
  ActionParser._();

  static const _receiptWords = [
    'سند قبض',
    'استلمت',
    'استلمنا',
    'قبضت',
    'قبضنا',
    'اقبض',
  ];
  static const _paymentWords = [
    'سند صرف',
    'دفعت',
    'دفعنا',
    'صرفت',
    'صرفنا',
    'سدّدت',
    'سددت',
  ];
  static const _stops = {
    'مبلغ',
    'بمبلغ',
    'بقيمة',
    'نقد',
    'نقدا',
    'نقداً',
    'كاش',
    'تحويل',
    'بتحويل',
    'شيك',
    'بشيك',
    'شبكة',
    'بطاقة',
    'عن',
    'بيان',
    'مقابل',
    'ريال',
    'ر.س',
    'سعودي',
  };

  /// أمر سند صريح؟ يعيد null لأي نص آخر (فلا يتعارض مع تدفق المنتج).
  static ActionProposal? parse(String raw) {
    final t = AssistantEngine.normDigits(raw.trim()).replaceAll(',', '');
    if (t.isEmpty || t.length > 160) return null;
    final isRec = _receiptWords.any(t.contains);
    final isPay = _paymentWords.any(t.contains);
    if (isRec == isPay) return null; // لا شيء أو لبس.
    final p = ActionProposal(
      kind: isRec ? ActionKind.receiptVoucher : ActionKind.paymentVoucher,
    );
    final n = RegExp(r'\d+(?:\.\d+)?').firstMatch(t);
    if (n != null) {
      final v = double.tryParse(n.group(0)!);
      if (v != null && v > 0 && v < 1e11) p.amount = v;
    }
    p.method = _methodIn(t);
    p.party = _partyIn(t, isRec);
    final pm = RegExp(r'(?:عن|بيان|مقابل)\s+(.+)$').firstMatch(t);
    if (pm != null) {
      p.purpose = pm.group(1)!.replaceAll(RegExp(r'\d+(?:\.\d+)?'), '').trim();
    }
    return p;
  }

  static PaymentMethod _methodIn(String t) {
    if (t.contains('تحويل')) return PaymentMethod.bankTransfer;
    if (t.contains('شيك')) return PaymentMethod.cheque;
    if (t.contains('شبكة') || t.contains('بطاقة')) return PaymentMethod.card;
    return PaymentMethod.cash;
  }

  static String _partyIn(String t, bool receipt) {
    final re = receipt
        ? RegExp(r'(?:^|\s)من\s+(.+)$')
        : RegExp(r'(?:^|\s)(?:الى|إلى|ل|لـ|لل)\s*(.+)$');
    final m = re.firstMatch(t);
    if (m == null) return '';
    final words = <String>[];
    for (final w in m.group(1)!.split(RegExp(r'\s+'))) {
      if (w.isEmpty) continue;
      if (_stops.contains(w) || RegExp(r'\d').hasMatch(w)) break;
      words.add(w);
      if (words.length >= 4) break;
    }
    return words.join(' ');
  }

  static bool isYes(String text) => RegExp(
    r'^(نعم|ايوه|أيوه|ايوا|أيوا|اي|إي|تمام|اوكي|أوكي|ok|yes|نفذ|أنفذ|انفذ|أكد|اكد|موافق|ايه)\s*[.!؟]*$',
    caseSensitive: false,
  ).hasMatch(text.trim());

  static bool isNo(String text) => RegExp(
    r'^(لا|لأ|كلا|الغاء|إلغاء|الغي|ألغي|الغ|no|cancel|لا تنفذ|ما أبي|ما ابي)\s*[.!؟]*$',
    caseSensitive: false,
  ).hasMatch(text.trim());
}
