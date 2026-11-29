/// محرك تدقيق تسلسل الترقيم (كشف الفجوات والتكرارات) — إضافة 2.3.
///
/// يفحص أرقام المستندات لكل بادئة (FTR / QTN / JRD / CRN / DBN)
/// ويكشف:
/// - الأرقام المفقودة بين أصغر وأكبر رقم (قد تشير إلى مستندات
///   محذوفة يدوياً — موضع تدقيق محاسبي).
/// - الأرقام المكررة (خطر تصادم ترقيم أو تعديل يدوي).
/// - الأرقام اليدوية خارج النمط القياسي.
///
/// نقي بلا Flutter — قابل للاختبار مباشرة.
library;

import '../models/invoice.dart';
import 'models.dart';

/// نتيجة تدقيق بادئة واحدة.
class SequenceGap {
  const SequenceGap({
    required this.prefix,
    required this.docTypeLabel,
    required this.maxSeen,
    required this.missing,
    required this.duplicates,
    required this.manualNumbers,
  });

  /// البادئة (FTR مثلاً).
  final String prefix;

  /// اسم نوع المستند بالعربية.
  final String docTypeLabel;

  /// أكبر رقم شوهد.
  final int maxSeen;

  /// الأرقام المفقودة (مرتبة).
  final List<int> missing;

  /// الأرقام المكررة.
  final List<int> duplicates;

  /// أمثلة الأرقام اليدوية خارج النمط (حتى 3).
  final List<String> manualNumbers;

  bool get hasIssues =>
      missing.isNotEmpty || duplicates.isNotEmpty || manualNumbers.isNotEmpty;

  /// جملة ملخص جاهزة للعرض.
  String get hint {
    final parts = <String>[];
    if (missing.isNotEmpty) {
      parts.add('${missing.length} رقم مفقود');
    }
    if (duplicates.isNotEmpty) {
      parts.add('${duplicates.length} رقم مكرر');
    }
    if (manualNumbers.isNotEmpty) {
      parts.add('${manualNumbers.length} رقم يدوي');
    }
    if (parts.isEmpty) return 'ترقيم $docTypeLabel متسلسل سليم';
    return '$docTypeLabel: ${parts.join(' و')}';
  }
}

/// محرك التدقيق (دوال ثابتة بلا حالة).
class SequenceAnomalyEngine {
  SequenceAnomalyEngine._();

  /// تحليل كل المستندات.
  static List<SequenceGap> detect(List<InvoiceDoc> docs) {
    final byPrefix = <String, List<int>>{};
    final prefixSeen = <String, Set<int>>{};
    final manualByPrefix = <String, List<String>>{};
    final prefixLabel = <String, String>{};

    for (final d in docs) {
      final raw = d.docNumber.trim().toUpperCase();
      final label = d.docType.label;
      final normalized = raw.replaceAll('،', '-').replaceAll('ـ', '-');
      final dash = normalized.indexOf('-');
      if (dash <= 0 || dash == normalized.length - 1) {
        // رقم يدوي بلا بادئة.
        (manualByPrefix['\u0000'] ??= <String>[]).add(raw);
        continue;
      }
      final prefix = normalized.substring(0, dash).trim();
      final numPart = normalized.substring(dash + 1).trim();
      final number = int.tryParse(numPart);
      if (prefix.isEmpty || number == null || number <= 0) {
        (manualByPrefix[prefix.isEmpty ? '\u0000' : prefix] ??= <String>[]).add(
          raw,
        );
        continue;
      }
      prefixLabel[prefix] ??= label;
      (byPrefix[prefix] ??= <int>[]).add(number);
      (prefixSeen[prefix] ??= <int>{}).add(number);
    }

    final out = <SequenceGap>[];
    // الترتيب حسب أهمية البادئة: الفواتير أولاً.
    const priority = ['FTR', 'QTN', 'CRN', 'DBN', 'JRD'];
    final prefixes = byPrefix.keys.toList()
      ..sort((a, b) {
        final ia = priority.indexOf(a);
        final ib = priority.indexOf(b);
        final ra = ia == -1 ? 99 : ia;
        final rb = ib == -1 ? 99 : ib;
        return ra.compareTo(rb);
      });

    for (final prefix in prefixes) {
      final numbers = byPrefix[prefix] ?? const <int>[];
      final unique = prefixSeen[prefix] ?? <int>{};
      if (numbers.isEmpty) continue;

      // المكررات.
      final counts = <int, int>{};
      for (final n in numbers) {
        counts[n] = (counts[n] ?? 0) + 1;
      }
      final duplicates = <int>[
        for (final e in counts.entries)
          if (e.value > 1) e.key,
      ]..sort();

      // الفجوات بين الأدنى والأعلى.
      final minN = unique.fold<int>(0x7FFFFFFF, (m, n) => n < m ? n : m);
      final maxN = unique.fold<int>(0, (m, n) => n > m ? n : m);
      final missing = <int>[];
      // حد أمان: لا تفحص أكثر من 500 رقم بين الأطراف.
      if (maxN - minN + 1 <= 500) {
        for (var n = minN; n <= maxN; n++) {
          if (!unique.contains(n)) missing.add(n);
        }
      }

      final manual = manualByPrefix[prefix] ?? const <String>[];

      final gap = SequenceGap(
        prefix: prefix,
        docTypeLabel: prefixLabel[prefix] ?? 'مستندات',
        maxSeen: maxN,
        missing: missing,
        duplicates: duplicates,
        manualNumbers: manual.take(3).toList(),
      );
      if (gap.hasIssues) out.add(gap);
    }

    // الأرقام اليدوية بلا بادئة صالحة.
    final looseManual = manualByPrefix['\u0000'] ?? const <String>[];
    if (looseManual.isNotEmpty) {
      out.add(
        SequenceGap(
          prefix: '',
          docTypeLabel: 'أرقام يدوية غير قياسية',
          maxSeen: 0,
          missing: const <int>[],
          duplicates: const <int>[],
          manualNumbers: looseManual.take(3).toList(),
        ),
      );
    }

    return out;
  }

  /// رؤى تلقائية من التدقيق.
  static List<Insight> buildInsights(List<SequenceGap> gaps) {
    final out = <Insight>[];

    // فجوات تسلسل الفواتير (الأهم محاسبياً).
    for (final g in gaps) {
      if (g.prefix == 'FTR' && g.missing.isNotEmpty) {
        out.add(
          Insight(
            id: 'seq_ftr',
            severity: InsightSeverity.warning,
            title: '${g.missing.length} رقم فاتورة مفقود من التسلسل',
            body:
                'أرقام مثل ${_sample(g.missing)} غير موجودة ضمن '
                'FTR-1 إلى FTR-${g.maxSeen}. إن حذفتها عمداً فحسنا، '
                'وإلا راجع النسخ الاحتياطية — التسلسل المكتمل مهم للتدقيق.',
            icon: 'fact_check',
          ),
        );
        break;
      }
    }

    // أرقام مكررة بأي نوع.
    for (final g in gaps) {
      if (g.duplicates.isNotEmpty) {
        out.add(
          Insight(
            id: 'seq_dup_${g.prefix}',
            severity: InsightSeverity.critical,
            title: 'أرقام ${g.docTypeLabel} مكررة',
            body:
                'الرقم ${_sample(g.duplicates)} مستخدم في أكثر من '
                'مستند — الترقيم المكرر يربك المراجعة ويؤثر على '
                'المطابقة الضريبية.',
            icon: 'content_copy',
          ),
        );
        break;
      }
    }
    return out;
  }

  static String _sample(List<int> xs) => xs.take(3).map((x) => '$x').join('، ');
}
