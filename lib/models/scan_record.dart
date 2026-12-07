/// سجل مستند ممسوح: صفحات (صور بمسارات نسبية)، نوع، نص، حقول، وربط اختياري بسجل.
library;

import 'dart:convert';

class ScanRecord {
  ScanRecord({
    this.id,
    required this.createdAtIso,
    this.kind = 'other',
    this.title = '',
    this.text = '',
    this.fields = const {},
    this.pages = const [],
    this.linkedType = '',
    this.linkedId,
  });

  final int? id;
  final String createdAtIso;

  /// DocKind.apiName.
  final String kind;
  final String title;
  final String text;
  final Map<String, Object?> fields;

  /// مسارات نسبية لصفحات المستند داخل مجلد صور التطبيق.
  final List<String> pages;

  /// نوع السجل المرتبط (invoice, purchase, expense, receipt_voucher, payment_voucher) أو فارغ.
  final String linkedType;
  final int? linkedId;

  ScanRecord copyWith({String? title, String? linkedType, int? linkedId}) =>
      ScanRecord(
        id: id,
        createdAtIso: createdAtIso,
        kind: kind,
        title: title ?? this.title,
        text: text,
        fields: fields,
        pages: pages,
        linkedType: linkedType ?? this.linkedType,
        linkedId: linkedId ?? this.linkedId,
      );

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'created_at': createdAtIso,
    'kind': kind,
    'title': title.trim(),
    'text': text,
    'fields_json': jsonEncode(fields),
    'pages_json': jsonEncode(pages),
    'linked_type': linkedType,
    'linked_id': linkedId,
  };

  static ScanRecord fromMap(Map<String, Object?> m) {
    Map<String, Object?> f = {};
    List<String> p = [];
    try {
      final d = jsonDecode('${m['fields_json'] ?? '{}'}');
      if (d is Map) f = d.map((k, v) => MapEntry('$k', v));
    } catch (_) {}
    try {
      final d = jsonDecode('${m['pages_json'] ?? '[]'}');
      if (d is List) p = d.map((e) => '$e').toList();
    } catch (_) {}
    return ScanRecord(
      id: m['id'] as int?,
      createdAtIso: '${m['created_at'] ?? ''}',
      kind: '${m['kind'] ?? 'other'}',
      title: '${m['title'] ?? ''}',
      text: '${m['text'] ?? ''}',
      fields: f,
      pages: p,
      linkedType: '${m['linked_type'] ?? ''}',
      linkedId: (m['linked_id'] as num?)?.toInt(),
    );
  }
}
