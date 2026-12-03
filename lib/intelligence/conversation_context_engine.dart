/// محرك سياق المحادثة للمساعد الذكي (البند 14 — مساعد ذكي محسّن).
///
/// يحسّن فهم الأوامر العربية المتعددة المتتابعة عبر تتبع سياق المحادثة:
/// - **المراجع الضمنية**: «كررها»، «نفس الفاتورة»، «للعميل نفسه».
/// - **التعديلات**: «أضف 5 سكر»، «احذف الصنف الأول»، «غيّر السعر لـ 120».
/// - **الاستفسارات**: «كم الإجمالي؟»، «من العميل؟»، «كم تبقى؟».
/// - **السياق الزمني**: «أمس»، «الشهر الماضي»، «الأسبوع الماضي».
///
/// يعمل كطبقة فوق [ArabicInvoiceParser] — يحلل الأمر الحالي في ضوء
/// السياق السابق، فيفهم «كررها» أو «أضف 5 سكر» بلا إعادة ذكر العميل.
///
/// نقي بلا Flutter — قابل للاختبار بمعزل عن الواجهة.
library;

import 'arabic_invoice_parser.dart';

/// نوع السياق المحفوظ.
enum ConversationContextKind {
  /// لا سياق بعد (بداية محادثة).
  empty,

  /// آخر فاتورة أنشئت.
  lastInvoice,

  /// آخر عميل ذُكر.
  lastClient,

  /// آخر دفعة سُجلت.
  lastPayment,

  /// آخر استفسار.
  lastQuery,
}

/// سياق محادثة محفوظ.
class ConversationContext {
  const ConversationContext({
    required this.kind,
    this.clientName = '',
    this.invoiceNumber = '',
    this.lastAmount = 0,
    this.timestamp = '',
  });

  final ConversationContextKind kind;
  final String clientName;
  final String invoiceNumber;
  final double lastAmount;
  final String timestamp;

  /// هل السياق فارغ؟
  bool get isEmpty => kind == ConversationContextKind.empty;

  /// هل السياق صالح للاستخدام (غير فارغ)؟
  bool get hasContext => !isEmpty;
}

/// نوع مرجع الأمر الحالي للسياق السابق.
enum CommandReference {
  /// أمر صريح لا يحتاج سياق (أنشئ فاتورة لمحمد...).
  explicit,

  /// مرجع لآخر فاتورة (كررها، نفس الفاتورة).
  repeatLast,

  /// إضافة لآخر فاتورة (أضف 5 سكر).
  appendToLast,

  /// استفسار عن آخر فاتورة (كم الإجمالي؟).
  queryLast,

  /// تعديل آخر فاتورة (غيّر السعر).
  modifyLast,

  /// لا مرجع واضح.
  none,
}

/// نتيجة تحليل الأمر مع السياق.
class ContextualCommand {
  const ContextualCommand({
    required this.intent,
    required this.reference,
    required this.resolvedClient,
    this.contextUsed = false,
  });

  /// النية الأصلية من [ArabicInvoiceParser].
  final ParsedIntent intent;

  /// نوع المرجع للسياق.
  final CommandReference reference;

  /// اسم العميل المحلول (من الأمر أو من السياق).
  final String resolvedClient;

  /// هل استُخدم السياق لحل الأمر؟
  final bool contextUsed;
}

/// محرك سياق المحادثة (نقي، قابل للاختبار).
class ConversationContextEngine {
  ConversationContextEngine._();

  /// يكتشف نوع مرجع الأمر للسياق السابق.
  static CommandReference detectReference(String input) {
    final s = _norm(input);
    if (s.isEmpty) return CommandReference.none;

    // مرجع التكرار.
    if (_containsAny(s, ['كررها', 'كرر الفاتورة', 'نفس الفاتورة', 'كرر آخر'])) {
      return CommandReference.repeatLast;
    }

    // إضافة لآخر فاتورة.
    if (_containsAny(s, ['أضف', 'زيدي', 'ضيف', 'زود']) &&
        !_containsAny(s, ['فاتورة', 'عرض سعر'])) {
      return CommandReference.appendToLast;
    }

    // استفسار عن آخر فاتورة.
    if (_containsAny(s, ['كم الإجمالي', 'كم المتبقي', 'كم المجموع', 'ما الإجمالي'])) {
      return CommandReference.queryLast;
    }

    // تعديل آخر فاتورة.
    if (_containsAny(s, ['غيّر', 'غير', 'عدّل', 'عدل', 'احذف', 'ازال'])) {
      if (!_containsAny(s, ['فاتورة', 'العميل', 'المورد'])) {
        return CommandReference.modifyLast;
      }
    }

    return CommandReference.explicit;
  }

  /// يحل الأمر في ضوء السياق السابق.
  ///
  /// [input] نص الأمر. [intent] النية المحللة من [ArabicInvoiceParser].
  /// [context] السياق المحفوظ من الأمر السابق.
  static ContextualCommand resolve(
    String input,
    ParsedIntent intent,
    ConversationContext context,
  ) {
    final reference = detectReference(input);

    // إن كان الأمر صريحاً بلا مرجع، لا حاجة للسياق.
    if (reference == CommandReference.explicit ||
        reference == CommandReference.none) {
      return ContextualCommand(
        intent: intent,
        reference: reference,
        resolvedClient: intent.clientName,
        contextUsed: false,
      );
    }

    // استخدم السياق لحل العميل إن لم يُذكر.
    String resolvedClient = intent.clientName;
    bool usedContext = false;

    if (resolvedClient.isEmpty && context.hasContext) {
      resolvedClient = context.clientName;
      usedContext = true;
    }

    // للمراجع التي تتطلب سياقاً (كررها، أضف...): إن لم يكن سياق، أعدها explicit.
    if (!context.hasContext &&
        reference != CommandReference.explicit &&
        reference != CommandReference.none) {
      // لا سياق — حول لـ explicit ليتعامل معه المحلل العادي.
      return ContextualCommand(
        intent: intent,
        reference: CommandReference.none,
        resolvedClient: resolvedClient,
        contextUsed: false,
      );
    }

    return ContextualCommand(
      intent: intent,
      reference: reference,
      resolvedClient: resolvedClient,
      contextUsed: usedContext,
    );
  }

  /// يبني سياقاً جديداً من أمر محلول.
  static ConversationContext buildContextFrom(ContextualCommand command) {
    final intent = command.intent;
    if (intent.kind == IntentKind.createInvoice) {
      return ConversationContext(
        kind: ConversationContextKind.lastInvoice,
        clientName: command.resolvedClient,
        invoiceNumber: '',
        timestamp: DateTime.now().toIso8601String(),
      );
    }
    if (intent.kind == IntentKind.recordPayment) {
      return ConversationContext(
        kind: ConversationContextKind.lastPayment,
        clientName: command.resolvedClient,
        lastAmount: intent.paymentAmount ?? 0,
        timestamp: DateTime.now().toIso8601String(),
      );
    }
    if (command.resolvedClient.isNotEmpty) {
      return ConversationContext(
        kind: ConversationContextKind.lastClient,
        clientName: command.resolvedClient,
        timestamp: DateTime.now().toIso8601String(),
      );
    }
    return const ConversationContext(kind: ConversationContextKind.empty);
  }

  /// يكتشف السياق الزمني في الأمر.
  /// يعود Duration للمضي، أو null إن لا مرجع زمني.
  static Duration? detectTimeReference(String input) {
    // تطبيع الهمزات للبحث المرن (أ ↔ ا، إ ↔ ا، آ ↔ ا).
    final s = input
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (s.contains('اليوم')) return Duration.zero;
    if (s.contains('الان')) return Duration.zero;
    if (s.contains('امس') || s.contains('البارحة')) return const Duration(days: 1);
    if (s.contains('اول امس')) return const Duration(days: 2);
    if (s.contains('الاسبوع الماضي') || s.contains('الاسبوع الفائت')) {
      return const Duration(days: 7);
    }
    if (s.contains('الشهر الماضي') || s.contains('الشهر الفائت')) {
      return const Duration(days: 30);
    }
    return null;
  }

  // ---------- أدوات مساعدة ----------

  static String _norm(String s) {
    return s.trim().replaceAll(RegExp(r'\s+'), ' ');
  }

  static bool _containsAny(String s, List<String> patterns) {
    for (final p in patterns) {
      if (s.contains(p)) return true;
    }
    return false;
  }
}
