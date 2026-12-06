/// محرك التحصيل الذكي (نقي دون Flutter وقابل للاختبار).
///
/// يرتّب الفواتير المتأخرة حسب المخاطر، يحسب أيام التأخر، يقترح نبرة
/// التذكير المناسبة، يمنع التذكير المتكرر المزعج، وينشئ رسائل واتساب
/// عربية جاهزة عبر رابط wa.me الرسمي (فتح المحادثة فقط — دون ادعاء
/// إرسال تلقائي).
library;

import '../models/invoice.dart';

/// نبرة التذكير المقترحة حسب شدة التأخر.
enum ReminderTone { friendly, polite, firm, urgent }

extension ReminderToneX on ReminderTone {
  String get label {
    switch (this) {
      case ReminderTone.friendly:
        return 'ودّية';
      case ReminderTone.polite:
        return 'مهذبة';
      case ReminderTone.firm:
        return 'حازمة بلطف';
      case ReminderTone.urgent:
        return 'عاجلة';
    }
  }
}

/// عنصر قائمة التحصيل: مستند متأخر مع مؤشراته.
class CollectionItem {
  const CollectionItem({
    required this.doc,
    required this.daysLate,
    required this.tone,
  });

  final InvoiceDoc doc;

  /// عدد أيام التأخر عن الاستحقاق.
  final int daysLate;

  /// النبرة المقترحة.
  final ReminderTone tone;

  double get amount => doc.remaining;
  String get client => doc.clientName;
}

/// سجل تذكير سابق (يُحفظ في الإعدادات المحلية بصيغة `docId:iso`).
class ReminderHistory {
  const ReminderHistory(this._lastByDoc);

  final Map<int, DateTime> _lastByDoc;

  /// هل يُنصح بالتذكير الآن؟ (لا تذكير قبل 5 أيام من آخر تذكير).
  bool shouldRemind(int docId, {DateTime? now, int minDays = 5}) {
    final last = _lastByDoc[docId];
    if (last == null) return true;
    final n = now ?? DateTime.now();
    return n.difference(last).inDays >= minDays;
  }

  /// بناء السجل من قائمة سطور نصية.
  static ReminderHistory parse(List<String> lines) {
    final map = <int, DateTime>{};
    for (final line in lines) {
      final parts = line.split(':');
      if (parts.length < 2) continue;
      final id = int.tryParse(parts[0]);
      final d = DateTime.tryParse(parts.skip(1).join(':'));
      if (id != null && d != null) map[id] = d;
    }
    return ReminderHistory(map);
  }

  /// الترميز للحفظ.
  List<String> encode() => [
    for (final e in _lastByDoc.entries) '${e.key}:${e.value.toIso8601String()}',
  ];
}

/// محرك التحصيل.
class CollectionsEngine {
  CollectionsEngine._();

  /// النبرة المقترحة حسب أيام التأخر.
  static ReminderTone toneFor(int daysLate) {
    if (daysLate <= 7) return ReminderTone.friendly;
    if (daysLate <= 30) return ReminderTone.polite;
    if (daysLate <= 90) return ReminderTone.firm;
    return ReminderTone.urgent;
  }

  /// بناء قائمة التحصيل: المستحقات المتأخرة مرتبة من الأشد خطراً.
  ///
  /// [creditDaysByClient] أيام السماح لكل عميل (بالتطبيع إن رغبت).
  /// [history] سجل التذكير لمنع التذكير المتكرر.
  /// [now] الوقت الحالي (للاختبار).
  static List<CollectionItem> buildQueue(
    List<InvoiceDoc> docs, {
    Map<String, int> creditDaysByClient = const {},
    ReminderHistory? history,
    DateTime? now,
    bool ignoreReminderCooldown = false,
  }) {
    final n = now ?? DateTime.now();
    final out = <CollectionItem>[];
    for (final doc in docs) {
      if (doc.isDraft || doc.docType == DocType.quotation) continue;
      if (doc.docStatus == DocStatus.cancelled) continue;
      if (doc.remaining <= 0) continue;
      final credit = creditDaysByClient[doc.clientName.trim()] ?? 30;
      if (!doc.isOverdue(creditDays: credit, now: n)) continue;
      final due = doc.effectiveDueDate(credit);
      final daysLate = n.difference(due).inDays;
      if (history != null &&
          doc.id != null &&
          !ignoreReminderCooldown &&
          !history.shouldRemind(doc.id!, now: n)) {
        continue;
      }
      out.add(
        CollectionItem(
          doc: doc,
          daysLate: daysLate < 0 ? 0 : daysLate,
          tone: toneFor(daysLate),
        ),
      );
    }
    // الأشد خطراً أولاً: أكبر تأخر ثم أكبر مبلغ.
    out.sort((a, b) {
      final byDays = b.daysLate.compareTo(a.daysLate);
      if (byDays != 0) return byDays;
      return b.amount.compareTo(a.amount);
    });
    return out;
  }

  /// ترتيب العملاء حسب مخاطر التأخر (أعلى مديونية متأخرة أولاً).
  static List<ClientRisk> clientRiskRanking(
    List<InvoiceDoc> docs, {
    Map<String, int> creditDaysByClient = const {},
    DateTime? now,
  }) {
    final n = now ?? DateTime.now();
    final map = <String, _RiskAgg>{};
    for (final doc in docs) {
      if (doc.isDraft || doc.docType == DocType.quotation) continue;
      if (doc.docStatus == DocStatus.cancelled) continue;
      final name = doc.clientName.trim();
      if (name.isEmpty || doc.remaining <= 0) continue;
      final credit = creditDaysByClient[name] ?? 30;
      final overdue = doc.isOverdue(creditDays: credit, now: n);
      final due = doc.effectiveDueDate(credit);
      final daysLate = overdue
          ? (n.difference(due).inDays.clamp(0, 100000))
          : 0;
      final agg = map[name] ?? _RiskAgg();
      agg.totalDue += doc.remaining;
      if (overdue) {
        agg.overdueDue += doc.remaining;
        agg.maxDays = daysLate > agg.maxDays ? daysLate : agg.maxDays;
        agg.overdueDocs++;
      }
      map[name] = agg;
    }
    final list = [
      for (final e in map.entries)
        ClientRisk(
          client: e.key,
          totalDue: e.value.totalDue,
          overdueDue: e.value.overdueDue,
          maxDaysLate: e.value.maxDays,
          overdueDocsCount: e.value.overdueDocs,
        ),
    ];
    list.sort((a, b) {
      final byOverdue = b.overdueDue.compareTo(a.overdueDue);
      if (byOverdue != 0) return byOverdue;
      return b.maxDaysLate.compareTo(a.maxDaysLate);
    });
    return list;
  }
}

class _RiskAgg {
  double totalDue = 0;
  double overdueDue = 0;
  int maxDays = 0;
  int overdueDocs = 0;
}

/// مخاطرة عميل مجمّعة.
class ClientRisk {
  const ClientRisk({
    required this.client,
    required this.totalDue,
    required this.overdueDue,
    required this.maxDaysLate,
    required this.overdueDocsCount,
  });

  final String client;
  final double totalDue;
  final double overdueDue;
  final int maxDaysLate;
  final int overdueDocsCount;

  /// درجة الخطر 0..100 (للعرض).
  int get riskScore {
    if (totalDue <= 0) return 0;
    final overdueRatio = (overdueDue / totalDue).clamp(0, 1);
    final daysFactor = (maxDaysLate / 90).clamp(0, 1);
    return ((overdueRatio * 0.6 + daysFactor * 0.4) * 100).round();
  }
}

/// مولد رسائل التحصيل العربية (نص جاهز + رابط واتساب الرسمي).
class ReminderMessages {
  ReminderMessages._();

  /// رسالة التحصيل حسب النبرة.
  static String message({
    required String clientName,
    required String amount,
    required String currency,
    required String docNumber,
    required String orgName,
    required int daysLate,
    ReminderTone tone = ReminderTone.polite,
    String? dueDateLabel,
  }) {
    final c = clientName.trim().isEmpty ? 'مولة الكريم' : clientName.trim();
    final org = orgName.trim().isEmpty ? 'مؤسستنا' : orgName.trim();
    final money =
        '$amount${currency.trim().isEmpty ? '' : ' ${currency.trim()}'}';
    final due = dueDateLabel == null ? '' : ' بتاريخ الاستحقاق $dueDateLabel';
    switch (tone) {
      case ReminderTone.friendly:
        return 'مرحباً $c، '
            'نذكّركم بوجود مبلغ مستحق بقيمة ($money) عن الفاتورة رقم ($docNumber)$due. '
            'نرجو التكرم بمراجعة المبلغ متى تيسر، مع خالص الشكر والتقدير.\n'
            '$org';
      case ReminderTone.polite:
        return 'مرحباً، نود تذكيركم بوجود مبلغ مستحق بقيمة ($money) '
            'عن الفاتورة رقم ($docNumber)$due. '
            'نرجو التكرم بمراجعة المبلغ، مع خالص الشكر.\n'
            '$org';
      case ReminderTone.firm:
        return 'مرحباً $c، '
            'ما زال المبلغ المستحق بقيمة ($money) عن الفاتورة رقم ($docNumber) '
            'غير مسدد وقد تجاوز تاريخ استحقاقه بـ $daysLate يوماً. '
            'نرجو التفضل بالسداد في أقرب وقت ممكن لتجنّب أي تأخير إضافي.\n'
            '$org';
      case ReminderTone.urgent:
        return 'مرحباً $c، '
            'تنبيه عاجل: الفاتورة رقم ($docNumber) بقيمة ($money) متأخرة '
            'عن السداد بـ $daysLate يوماً. '
            'نرجو التسديد الفوري أو التواصل معنا لترتيب الأمر، وجزاكم الله خيراً.\n'
            '$org';
    }
  }

  /// تنظيف رقم الهاتف لصيغة الرابط الدولي (9665xxxxxxx).
  static String normalizePhone(String phone) {
    var p = phone.trim();
    p = p.replaceAll(RegExp(r'[^\d+]'), '');
    // إزالة + ثم معالجة البادئات.
    p = p.replaceFirst('+', '');
    if (p.startsWith('00')) p = p.substring(2);
    if (p.startsWith('0')) p = '966${p.substring(1)}';
    return p;
  }

  /// رابط واتساب الرسمي (wa.me) مع تعبئة الرسالة — يفتح المحادثة فقط.
  static Uri whatsappUrl(String phone, String message) {
    final normalized = normalizePhone(phone);
    final digits = normalized.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 8) {
      throw ArgumentError('رقم هاتف غير صالح: $phone');
    }
    return Uri.parse(
      'https://wa.me/$digits?message=${Uri.encodeComponent(message)}',
    );
  }
}
