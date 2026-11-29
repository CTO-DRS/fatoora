import 'dart:convert';

/// سجل تدقيق: كل إضافة أو تعديل أو حذف أو استرجاع لمستند يُسجَّل
/// داخل نفس معاملة قاعدة البيانات، فلا يوجد تعديل بلا أثر.
class AuditEntry {
  const AuditEntry({
    this.id,
    required this.entity,
    required this.entityId,
    required this.action,
    required this.summary,
    required this.createdAtIso,
    this.beforeJson = '',
    this.afterJson = '',
  });

  final int? id;
  final String entity; // invoice | customer | catalog ...
  final int entityId;
  final String action; // create | update | delete | restore
  final String summary;
  final String createdAtIso;
  final String beforeJson;
  final String afterJson;

  Map<String, Object?> toMap() => {
    'entity': entity,
    'entity_id': entityId,
    'action': action,
    'summary': summary,
    'before_json': beforeJson,
    'after_json': afterJson,
    'created_at': createdAtIso,
  };

  factory AuditEntry.fromMap(Map<String, Object?> m) => AuditEntry(
    id: m['id'] as int?,
    entity: (m['entity'] as String?) ?? '',
    entityId: (m['entity_id'] as int?) ?? 0,
    action: (m['action'] as String?) ?? '',
    summary: (m['summary'] as String?) ?? '',
    beforeJson: (m['before_json'] as String?) ?? '',
    afterJson: (m['after_json'] as String?) ?? '',
    createdAtIso: (m['created_at'] as String?) ?? '',
  );
}

/// أسماء عربية للحقول المراقبة في رأس الفاتورة.
const Map<String, String> auditFieldLabels = {
  'doc_number': 'رقم المستند',
  'client_name': 'العميل',
  'date_iso': 'التاريخ',
  'currency': 'العملة',
  'paid_amount': 'المدفوع',
  'vat_rate': 'نسبة الضريبة',
  'discount': 'الخصم',
  'notes': 'الملاحظات',
};

class AuditDiff {
  const AuditDiff._();

  /// وصف التغييرات بين صورتين لرأس المستند. يعيد نصاً فارغاً عند عدم التغيير.
  static String describe(
    Map<String, Object?> before,
    Map<String, Object?> after,
  ) {
    final parts = <String>[];
    auditFieldLabels.forEach((key, label) {
      final a = before[key];
      final b = after[key];
      if ('$a' != '$b') parts.add('$label: ${a ?? '—'} ← ${b ?? '—'}');
    });
    return parts.join('، ');
  }

  /// لقطة JSON آمنة (تتجاهل ما لا يُرمَّز).
  static String snapshot(Map<String, Object?> map, {int itemsCount = -1}) {
    try {
      final m = Map<String, Object?>.from(map);
      if (itemsCount >= 0) m['items_count'] = itemsCount;
      return jsonEncode(m);
    } catch (_) {
      return '';
    }
  }
}
