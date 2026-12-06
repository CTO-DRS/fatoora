/// فهرس بحث شامل مسبق البناء (البند 14 — تحسينات أداء عالمية).
///
/// يحسّن أداء [GlobalSearchEngine] عبر تطبيع النصوص مرة واحدة عند بناء
/// الفهرس بدل إعادة تطبيعها في كل استعلام. مع آلاف المستندات (كل واحد
/// بأصنافه ودفعاته) يوفر ذلك عشرات الآلاف من عمليات التطبيع لكل استعلام.
///
/// الاستخدام:
/// ```dart
/// final index = SearchIndex.build(docs, suppliers: suppliers);
/// final results = index.search('سكر');
/// ```
///
/// النمط: نقي بلا Flutter — قابل للاختبار بمعزل. يحافظ على نفس ترتيب
/// النتائج ودرجاتها كـ [GlobalSearchEngine.search] (توافق خلفي كامل)،
/// لكن أسرع لأن النصوص المطبعة محفوظة مسبقاً.
library;

import '../models/invoice.dart';
import '../models/payment.dart' show PaymentMethodX;
import 'search_engine.dart' show SearchKind, SearchResult, GlobalSearchEngine;
import 'text_utils.dart' show normalizeArabic, normalizeDigits;

/// خلية فهرس واحدة: نص مطبَّع مسبقاً + بياناته الوصفية للنتيجة.
class _IndexEntry {
  const _IndexEntry({
    required this.kind,
    required this.normalizedText,
    required this.title,
    required this.subtitle,
    required this.scoreWeight,
    this.docId,
    this.docNumber,
    this.amount,
    this.dateIso,
  });

  final SearchKind kind;

  /// النص المطبع مسبقاً (بعد normalizeArabic + normalizeDigits + lowercase).
  final String normalizedText;

  /// العنوان الأصلي (غير مطبع) للعرض.
  final String title;

  /// العنوان الفرعي الأصلي للعرض.
  final String subtitle;

  /// وزن الدرجة (مضاعف درجة التطابق).
  final double scoreWeight;

  final int? docId;
  final String? docNumber;
  final double? amount;
  final String? dateIso;
}

/// فهرس بحث شامل — يُبنى مرة من المستندات، ثم يُستعلم بسرعة.
class SearchIndex {
  SearchIndex._(this._entries, this._size);

  final List<_IndexEntry> _entries;
  final int _size;

  /// عدد الخلايا في الفهرس (لكل مستند عدة خلايا: رقم، عميل، ملاحظة، أصناف، دفعات).
  int get size => _size;

  /// هل الفهرس فارغ؟
  bool get isEmpty => _entries.isEmpty;

  /// يبني فهرساً من قائمة مستندات وموردين.
  ///
  /// [docs] كل المستندات. [suppliers] أسماء الموردين (نصوص جاهزة).
  /// البناء O(N) حيث N = إجمالي الخلايا (مستندات + أصناف + دفعات).
  /// التطبيع يحدث هنا مرة واحدة فقط.
  static SearchIndex build(
    List<InvoiceDoc> docs, {
    List<String> suppliers = const [],
  }) {
    final entries = <_IndexEntry>[];

    for (final doc in docs) {
      // رقم المستند.
      entries.add(
        _IndexEntry(
          kind: SearchKind.doc,
          normalizedText: _norm(doc.docNumber),
          title: '${doc.docType.label} ${doc.docNumber}',
          subtitle: doc.clientName,
          scoreWeight: 1.1, // +0.1 كما في GlobalSearchEngine
          docId: doc.id,
          docNumber: doc.docNumber,
          amount: doc.grandTotal,
          dateIso: doc.dateIso,
        ),
      );

      // اسم العميل.
      if (doc.clientName.isNotEmpty) {
        entries.add(
          _IndexEntry(
            kind: SearchKind.client,
            normalizedText: _norm(doc.clientName),
            title: doc.clientName,
            subtitle: '${doc.docType.label} ${doc.docNumber}',
            scoreWeight: 1.0,
            docId: doc.id,
            docNumber: doc.docNumber,
            amount: doc.grandTotal,
            dateIso: doc.dateIso,
          ),
        );
      }

      // الرقم المرجعي والملاحظات.
      final refNotes = '${doc.refNumber} ${doc.notes}';
      if (refNotes.trim().isNotEmpty) {
        entries.add(
          _IndexEntry(
            kind: SearchKind.note,
            normalizedText: _norm(refNotes),
            title: doc.docNumber,
            subtitle: doc.notes.isEmpty ? 'مرجع: ${doc.refNumber}' : doc.notes,
            scoreWeight: 0.8,
            docId: doc.id,
            docNumber: doc.docNumber,
            dateIso: doc.dateIso,
          ),
        );
      }

      // الأسطر (أصناف).
      for (final item in doc.items) {
        if (item.isEmpty) continue;
        final itemText = '${item.type} ${item.code} ${item.reference}';
        if (itemText.trim().isEmpty) continue;
        entries.add(
          _IndexEntry(
            kind: SearchKind.item,
            normalizedText: _norm(itemText),
            title: item.type.isEmpty ? item.code : item.type,
            subtitle:
                '${doc.docType.label} ${doc.docNumber} — كمية ${item.quantity ?? '-'}',
            scoreWeight: 0.9,
            docId: doc.id,
            docNumber: doc.docNumber,
            amount: item.effectiveTotal,
            dateIso: doc.dateIso,
          ),
        );
      }

      // الدفعات.
      for (final p in doc.payments) {
        final payText = '${p.note} ${p.amount}';
        if (payText.trim().isEmpty) continue;
        entries.add(
          _IndexEntry(
            kind: SearchKind.payment,
            normalizedText: _norm(payText),
            title:
                'دفعة ${GlobalSearchEngine.fmtAmount(p.amount)}${doc.currencySuffix}',
            subtitle: '${doc.docNumber} — ${p.method.label}',
            scoreWeight: 0.7,
            docId: doc.id,
            docNumber: doc.docNumber,
            amount: p.amount,
            dateIso: p.dateIso,
          ),
        );
      }
    }

    // الموردون.
    for (final sup in suppliers) {
      if (sup.trim().isEmpty) continue;
      entries.add(
        _IndexEntry(
          kind: SearchKind.supplier,
          normalizedText: _norm(sup),
          title: sup,
          subtitle: 'مورد',
          scoreWeight: 0.85,
        ),
      );
    }

    return SearchIndex._(entries, entries.length);
  }

  /// يبحث في الفهرس بسرعة — النصوص المطبعة محفوظة مسبقاً.
  ///
  /// [query] نص الاستعلام (سيُطبَّع مرة واحدة هنا). [limit] حد النتائج.
  /// يعيد نفس ترتيب ودرجات [GlobalSearchEngine.search] (توافق خلفي).
  List<SearchResult> search(String query, {int limit = 40}) {
    final q = _norm(query);
    if (q.isEmpty) return const [];

    final out = <SearchResult>[];
    for (final e in _entries) {
      final s = _scoreNormalized(q, e.normalizedText);
      if (s > 0) {
        out.add(
          SearchResult(
            kind: e.kind,
            title: e.title,
            subtitle: e.subtitle,
            score: s * e.scoreWeight,
            docId: e.docId,
            docNumber: e.docNumber,
            amount: e.amount,
            dateIso: e.dateIso,
          ),
        );
      }
    }

    out.sort((a, b) => b.score.compareTo(a.score));
    return out.take(limit).toList();
  }

  /// تطبيع النص: عربي + أرقام موحدة + حذف مسافات زائدة.
  /// نفس منطق GlobalSearchEngine._norm للحفاظ على التوافق.
  static String _norm(String s) {
    final arabic = normalizeArabic(s.trim());
    return normalizeDigits(
      arabic,
    ).toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  }

  /// درجة تطابق استعلام مطبع مع نص مطبع (نفس منطق GlobalSearchEngine._score).
  static double _scoreNormalized(String q, String t) {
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
}
