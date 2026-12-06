/// محرك البحث الشامل: بحث تقريبي بالعربية عبر كل كيانات النظام.
///
/// يبحث في: المستندات، الأصناف، العملاء، الموردين، الدفعات،
/// المصروفات، والملاحظات والأرقام المرجعية — بنتائج مرتبة بالأهمية.
library;

import '../intelligence/text_utils.dart';
import '../models/invoice.dart';
import '../models/payment.dart';

enum SearchKind { doc, item, client, supplier, payment, expense, note }

extension SearchKindX on SearchKind {
  String get label {
    switch (this) {
      case SearchKind.doc:
        return 'مستند';
      case SearchKind.item:
        return 'صنف';
      case SearchKind.client:
        return 'عميل';
      case SearchKind.supplier:
        return 'مورد';
      case SearchKind.payment:
        return 'دفعة';
      case SearchKind.expense:
        return 'مصروف';
      case SearchKind.note:
        return 'ملاحظة';
    }
  }
}

/// نتيجة بحث واحدة.
class SearchResult {
  const SearchResult({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.score,
    this.docId,
    this.docNumber,
    this.amount,
    this.dateIso,
  });

  final SearchKind kind;
  final String title;
  final String subtitle;
  final double score;
  final int? docId;
  final String? docNumber;
  final double? amount;
  final String? dateIso;
}

/// المحرك (نقي قابل للاختبار).
class GlobalSearchEngine {
  GlobalSearchEngine._();

  /// التطبيع الشامل للنص: عربي + أرقام موحدة + حذف مسافات.
  static String _norm(String s) {
    final arabic = normalizeArabic(s.trim());
    return normalizeDigits(
      arabic,
    ).toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  }

  /// درجة تطابق نص مع استعلام (احتواء > بداية > تطابق تام).
  static double _score(String query, String text) {
    final q = _norm(query);
    final t = _norm(text);
    if (q.isEmpty || t.isEmpty) return 0;
    if (t == q) return 1.0;
    if (t.startsWith(q)) return 0.9;
    if (t.contains(q)) return 0.75;
    // تطابق تقريبي: كل كلمات الاستعلام موجودة في النص.
    final words = q.split(' ').where((w) => w.length >= 2).toList();
    if (words.isNotEmpty) {
      final found = words.where(t.contains).length;
      if (found == words.length) return 0.7;
      if (found > 0) return 0.5 * found / words.length;
    }
    return 0;
  }

  /// البحث الشامل.
  ///
  /// [suppliers] قائمة أسماء الموردين (نصوص جاهزة).
  /// [payments] خرائط مختصرة للدفعات: (docNumber, note, amount, date).
  /// [expenses] خرائط مختصرة للمصروفات.
  static List<SearchResult> search(
    String query, {
    required List<InvoiceDoc> docs,
    List<String> suppliers = const [],
    List<Map<String, Object?>> payments = const [],
    List<Map<String, Object?>> expenses = const [],
    int limit = 40,
  }) {
    final q = query.trim();
    if (q.isEmpty) return [];
    final out = <SearchResult>[];

    for (final doc in docs) {
      // رقم المستند
      var s = _score(q, doc.docNumber) * 1.0;
      if (s > 0) {
        out.add(
          SearchResult(
            kind: SearchKind.doc,
            title: '${doc.docType.label} ${doc.docNumber}',
            subtitle: doc.clientName,
            score: s + 0.1,
            docId: doc.id,
            docNumber: doc.docNumber,
            amount: doc.grandTotal,
            dateIso: doc.dateIso,
          ),
        );
      }
      // اسم العميل
      s = _score(q, doc.clientName);
      if (s > 0) {
        out.add(
          SearchResult(
            kind: SearchKind.client,
            title: doc.clientName,
            subtitle: '${doc.docType.label} ${doc.docNumber}',
            score: s,
            docId: doc.id,
            docNumber: doc.docNumber,
            amount: doc.grandTotal,
            dateIso: doc.dateIso,
          ),
        );
      }
      // الرقم المرجعي والملاحظات
      s = _score(q, '${doc.refNumber} ${doc.notes}');
      if (s > 0) {
        out.add(
          SearchResult(
            kind: SearchKind.note,
            title: doc.docNumber,
            subtitle: doc.notes.isEmpty ? 'مرجع: ${doc.refNumber}' : doc.notes,
            score: s * 0.8,
            docId: doc.id,
            docNumber: doc.docNumber,
            dateIso: doc.dateIso,
          ),
        );
      }
      // الأسطر (أصناف)
      for (final item in doc.items) {
        if (item.isEmpty) continue;
        s = _score(q, '${item.type} ${item.code} ${item.reference}');
        if (s > 0) {
          out.add(
            SearchResult(
              kind: SearchKind.item,
              title: item.type.isEmpty ? item.code : item.type,
              subtitle:
                  '${doc.docType.label} ${doc.docNumber} — كمية ${item.quantity ?? '-'}',
              score: s * 0.9,
              docId: doc.id,
              docNumber: doc.docNumber,
              amount: item.effectiveTotal,
              dateIso: doc.dateIso,
            ),
          );
        }
      }
      // الدفعات داخل المستند
      for (final p in doc.payments) {
        s = _score(q, '${p.note} ${p.amount}');
        if (s > 0) {
          out.add(
            SearchResult(
              kind: SearchKind.payment,
              title: 'دفعة ${fmtAmount(p.amount)}${doc.currencySuffix}',
              subtitle: '${doc.docNumber} — ${p.method.label}',
              score: s * 0.7,
              docId: doc.id,
              docNumber: doc.docNumber,
              amount: p.amount,
              dateIso: p.dateIso,
            ),
          );
        }
      }
    }

    for (final sup in suppliers) {
      final s = _score(q, sup);
      if (s > 0) {
        out.add(
          SearchResult(
            kind: SearchKind.supplier,
            title: sup,
            subtitle: 'مورد',
            score: s * 0.85,
          ),
        );
      }
    }

    for (final e in expenses) {
      final title = '${e['title'] ?? ''}';
      final s = _score(q, '$title ${e['category'] ?? ''} ${e['amount'] ?? ''}');
      if (s > 0) {
        out.add(
          SearchResult(
            kind: SearchKind.expense,
            title: title,
            subtitle: '${e['category'] ?? ''} — ${e['amount'] ?? ''}',
            score: s * 0.7,
            amount: (e['amount'] as num?)?.toDouble(),
            dateIso: '${e['dateIso'] ?? ''}',
          ),
        );
      }
    }

    out.sort((a, b) => b.score.compareTo(a.score));
    return out.take(limit).toList();
  }

  static String fmtAmount(double v) =>
      v == v.truncateToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);
}
