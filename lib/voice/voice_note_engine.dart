/// محرك الملاحظات الصوتية (البند 13 — إضافات).
///
/// نقي بلا Flutter ولا قاعدة بيانات: يبني سجلات الملاحظات، يطبع
/// نصوصها ويقصّها، يرتبها ويحدّ عددها لكل مرجع، ويبني نص تقرير
/// عربي قابل للنسخ. التعرف الصوتي نفسه يعمل على الجهاز بمحرك
/// النظام (speech_to_text) — بلا إنترنت وبلا أي خدمة مدفوعة،
/// والتخزين الفعلي في جدول voice_notes بعد ترحيل v20.
library;

/// نوع المرجع الذي تُلحَق به الملاحظة.
enum VoiceNoteRefType { customer, invoice }

extension VoiceNoteRefTypeX on VoiceNoteRefType {
  /// تسمية عربية للعرض.
  String get label => switch (this) {
    VoiceNoteRefType.customer => 'عميل',
    VoiceNoteRefType.invoice => 'مستند',
  };

  String get storage => name;
}

VoiceNoteRefType parseVoiceNoteRefType(String value) {
  for (final t in VoiceNoteRefType.values) {
    if (t.name == value) return t;
  }
  return VoiceNoteRefType.customer;
}

/// سجل ملاحظة صوتية واحدة (نص منقول صوتياً على الجهاز).
class VoiceNoteRecord {
  const VoiceNoteRecord({
    this.id,
    required this.refType,
    required this.refKey,
    required this.text,
    required this.createdAtIso,
  });

  /// معرف قاعدة البيانات (null قبل أول حفظ).
  final int? id;

  /// نوع المرجع.
  final VoiceNoteRefType refType;

  /// مفتاح المرجع (اسم العميل المطبَّع أو رقم المستند).
  final String refKey;

  /// نص الملاحظة (مطبع ومقصوص).
  final String text;

  /// لحظة الإنشاء ISO 8601.
  final String createdAtIso;

  Map<String, Object?> toMap() => {
    'ref_type': refType.storage,
    'ref_key': refKey.trim(),
    'text': text,
    'created_at': createdAtIso,
  };

  /// قراءة متسامحة: أي حقل مفقود يعود لقيمته الافتراضية الآمنة.
  static VoiceNoteRecord fromMap(Map<String, Object?> map) =>
      VoiceNoteRecord(
        id: map['id'] as int?,
        refType: parseVoiceNoteRefType('${map['ref_type'] ?? ''}'),
        refKey: '${map['ref_key'] ?? ''}',
        text: '${map['text'] ?? ''}',
        createdAtIso: '${map['created_at'] ?? ''}',
      );
}

/// أقصى طول لنص الملاحظة الواحدة.
const int kVoiceNoteTextMaxLength = 2000;

/// أقصى عدد ملاحظات محفوظة لكل مرجع (الأحدث تبقى).
const int kVoiceNotesPerRefLimit = 200;

/// محرك الملاحظات الصوتية — دوال ثابتة بلا حالة، حتمية.
class VoiceNoteEngine {
  VoiceNoteEngine._();

  /// بناء سجل من نص منقول صوتياً: تطبيع الفراغات، إزالة المحارف
  /// غير المرئية (عدا السطر الجديد)، قصّ إلى الحد المعلن.
  static VoiceNoteRecord create({
    required VoiceNoteRefType refType,
    required String refKey,
    required String text,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    return VoiceNoteRecord(
      refType: refType,
      refKey: _sanitize(refKey, 120),
      text: _sanitize(text, kVoiceNoteTextMaxLength),
      createdAtIso: at.toIso8601String(),
    );
  }

  /// ترتيب تنازلي بالأحدث أولاً (ثم المعرف للتعادل) وقصّ إلى الحد.
  static List<VoiceNoteRecord> sortAndCap(
    List<VoiceNoteRecord> notes, {
    int limit = kVoiceNotesPerRefLimit,
  }) {
    final sorted = [...notes]..sort((a, b) {
      final byTime = b.createdAtIso.compareTo(a.createdAtIso);
      if (byTime != 0) return byTime;
      return (b.id ?? 0).compareTo(a.id ?? 0);
    });
    if (sorted.length <= limit) return sorted;
    return sorted.sublist(0, limit);
  }

  /// تصفية ملاحظات مرجع محدد: مفتاح مطبَّع متساوي تماماً.
  static List<VoiceNoteRecord> listFor(
    List<VoiceNoteRecord> notes, {
    required VoiceNoteRefType refType,
    required String refKey,
  }) {
    final key = _sanitize(refKey, 120);
    return notes
        .where((n) => n.refType == refType && n.refKey == key)
        .toList();
  }

  /// نص تقرير عربي قابل للنسخ لملاحظات مرجع — حتمي بايتاً بايتاً،
  /// والقائمة الفارغة تعلن ذلك صراحةً بلا ادعاءات.
  static String buildReportText(
    List<VoiceNoteRecord> notes, {
    required VoiceNoteRefType refType,
    required String refKey,
    required DateTime now,
  }) {
    final forRef = sortAndCap(
      listFor(notes, refType: refType, refKey: refKey),
    );
    final buf = StringBuffer();
    buf.writeln('ملاحظات ${refType.label} — ${refKey.trim()}');
    buf.writeln('عدد الملاحظات: ${forRef.length}');
    if (forRef.isEmpty) {
      buf.write('لا ملاحظات محفوظة لهذا المرجع.');
      return buf.toString();
    }
    buf.writeln();
    for (var i = 0; i < forRef.length; i++) {
      final n = forRef[i];
      buf
        ..writeln('(${i + 1}) ${n.createdAtIso}')
        ..writeln(n.text)
        ..writeln();
    }
    return buf.toString().trimRight();
  }

  /// تطبيع النص: توحيد نهايات الأسطر، إزالة المحارف غير المرئية
  /// وضوابط الاتجاه، ضغط الفراغات المتتالية، ثم قصّ بالحد.
  static String _sanitize(String raw, int max) {
    if (raw.isEmpty) return '';
    var normalized = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final buf = StringBuffer();
    var lastWasSpace = true;
    for (final ch in normalized.runes) {
      final isControl = ch < 0x20 && ch != 0x0A;
      final isBidiControl =
          (ch >= 0x200B && ch <= 0x200F) ||
          (ch >= 0x202A && ch <= 0x202E) ||
          ch == 0x2066 ||
          ch == 0x2067 ||
          ch == 0x2068 ||
          ch == 0x2069;
      if (isControl || isBidiControl) continue;
      if (ch == 0x20 || ch == 0x0A) {
        if (!lastWasSpace) buf.writeCharCode(ch);
        lastWasSpace = true;
        continue;
      }
      buf.writeCharCode(ch);
      lastWasSpace = false;
    }
    normalized = buf.toString().trim();
    if (normalized.length > max) {
      normalized =
          '${normalized.substring(0, max)}…[مقصوص]';
    }
    return normalized;
  }
}
