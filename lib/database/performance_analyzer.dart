/// محرك تحليل أداء الاستعلامات وتحسينها (البند 14 — أداء إضافي).
///
/// يوفر:
/// - **تحليل الاستعلامات البطيئة**: يكتشف الأنماط غير المثلى (مسح كامل،
///   حقول غير مفهرسة) ويقترح فهارس.
/// - **توصيات الفهارس**: يحلل الجداول والاستعلامات ويقترح فهارس جديدة.
/// - **إحصائيات الأداء**: يحسب تقديرات حجم البيانات والأداء المتوقع.
/// - **تقارير صيانة**: يحسب إحصائيات الجداول (عدد الصفوف، الحجم التقريبي).
///
/// نقي بلا Flutter — قابل للاختبار بمعزل عن قاعدة البيانات.
library;

/// معلومات جدول للأداء.
class TableStats {
  const TableStats({
    required this.name,
    required this.estimatedRows,
    required this.hasIndex,
    required this.indexCount,
  });

  final String name;
  final int estimatedRows;
  final bool hasIndex;
  final int indexCount;

  /// هل الجدول كبير (يستحق فهارس)؟
  bool get isLarge => estimatedRows > 1000;

  /// هل الجدول ضخم (يحتاج فهارس حرجة)؟
  bool get isHuge => estimatedRows > 10000;
}

/// توصية فهرس.
class IndexRecommendation {
  const IndexRecommendation({
    required this.table,
    required this.columns,
    required this.reason,
    required this.priority,
    required this.sql,
  });

  final String table;
  final List<String> columns;
  final String reason;
  final IndexPriority priority;
  final String sql;
}

/// أولوية التوصية.
enum IndexPriority {
  /// حرج — استعلامات متكررة بلا فهرس.
  critical,

  /// عالٍ — استعلامات شائعة بلا فهرس.
  high,

  /// متوسط — تحسينات إضافية.
  medium,

  /// منخفض — تحسينات طفيفة.
  low,
}

extension IndexPriorityX on IndexPriority {
  String get label => switch (this) {
    IndexPriority.critical => 'حرج',
    IndexPriority.high => 'عالٍ',
    IndexPriority.medium => 'متوسط',
    IndexPriority.low => 'منخفض',
  };
}

/// نمط استعلام لاكتشافه.
class QueryPattern {
  const QueryPattern({
    required this.table,
    required this.whereColumns,
    required this.orderByColumns,
    required this.frequency,
  });

  final String table;
  final List<String> whereColumns;
  final List<String> orderByColumns;

  /// تكرار الاستعلام (1=نادر، 5=متكرر جداً).
  final int frequency;

  bool get isFrequent => frequency >= 4;
}

/// محرك تحليل الأداء (نقي، قابل للاختبار).
class PerformanceAnalyzer {
  PerformanceAnalyzer._();

  /// يحلل الأنماط ويقترح فهارس.
  ///
  /// [patterns] أنماط الاستعلامات المكتشفة. [existingIndexes] الفهارس
  /// الموجودة (مفتاح = اسم الجدول، قيمة = قائمة أزواج الأعمدة).
  static List<IndexRecommendation> analyze({
    required List<QueryPattern> patterns,
    required Map<String, List<List<String>>> existingIndexes,
  }) {
    final recommendations = <IndexRecommendation>[];
    final seen = <String>{};

    for (final p in patterns) {
      // هل يوجد فهرس يغطي أعمدة WHERE؟
      final existing = existingIndexes[p.table] ?? [];
      final hasCoveringIndex = existing.any(
        (cols) => _isCovered(p.whereColumns, cols),
      );

      if (!hasCoveringIndex) {
        final key = '${p.table}:${p.whereColumns.join(",")}';
        if (seen.contains(key)) continue;
        seen.add(key);

        // الأولوية حسب التكرار.
        final priority = p.isFrequent
            ? IndexPriority.critical
            : p.frequency >= 3
            ? IndexPriority.high
            : p.frequency >= 2
            ? IndexPriority.medium
            : IndexPriority.low;

        // SQL الفهرس المقترح.
        final indexName = 'idx_${p.table}_${p.whereColumns.join("_")}';
        final colsSql = p.whereColumns.join(', ');
        // أضف أعمدة ORDER BY لتسريع الترتيب.
        final allCols = [
          ...p.whereColumns,
          ...p.orderByColumns.where((c) => !p.whereColumns.contains(c)),
        ];
        final allColsSql = allCols.join(', ');

        recommendations.add(
          IndexRecommendation(
            table: p.table,
            columns: allCols,
            reason:
                'استعلام بتكرار ${p.frequency}/5 على $colsSql'
                '${p.orderByColumns.isNotEmpty ? ' بترتيب ${p.orderByColumns.join(", ")}' : ''}'
                ' بلا فهرس مغطٍّ.',
            priority: priority,
            sql:
                'CREATE INDEX IF NOT EXISTS $indexName ON ${p.table} ($allColsSql);',
          ),
        );
      }
    }

    // رتب بالأولوية.
    recommendations.sort((a, b) {
      final order = [
        IndexPriority.critical,
        IndexPriority.high,
        IndexPriority.medium,
        IndexPriority.low,
      ];
      return order.indexOf(a.priority).compareTo(order.indexOf(b.priority));
    });

    return recommendations;
  }

  /// هل يغطي الفهرس أعمدة الاستعلام؟
  static bool _isCovered(List<String> queryCols, List<String> indexCols) {
    // الفهرس يغطي إن كانت أعمدة الاستعلام بادئة للفهرس.
    if (queryCols.length > indexCols.length) return false;
    for (var i = 0; i < queryCols.length; i++) {
      if (indexCols[i].toLowerCase() != queryCols[i].toLowerCase()) {
        return false;
      }
    }
    return true;
  }

  /// يحسب إحصائيات الجداول التقريبية.
  ///
  /// [tableSizes] تقديرات عدد الصفوف لكل جدول. [indexes] الفهارس الموجودة.
  static List<TableStats> computeStats({
    required Map<String, int> tableSizes,
    required Map<String, int> indexCounts,
  }) {
    return tableSizes.entries.map((e) {
      final indexCount = indexCounts[e.key] ?? 0;
      return TableStats(
        name: e.key,
        estimatedRows: e.value,
        hasIndex: indexCount > 0,
        indexCount: indexCount,
      );
    }).toList()..sort((a, b) => b.estimatedRows.compareTo(a.estimatedRows));
  }

  /// يبني تقرير أداء عربي من التوصيات والإحصائيات.
  static String buildReport({
    required List<IndexRecommendation> recommendations,
    required List<TableStats> stats,
  }) {
    final b = StringBuffer();
    b.writeln('تقرير أداء قاعدة البيانات');
    b.writeln('=' * 40);
    b.writeln();

    // إحصائيات الجداول.
    b.writeln('إحصائيات الجداول:');
    for (final s in stats) {
      final sizeLabel = s.isHuge
          ? 'ضخم'
          : s.isLarge
          ? 'كبير'
          : 'صغير';
      b.writeln(
        '  - ${s.name}: ${s.estimatedRows} صف ($sizeLabel)، ${s.indexCount} فهرس.',
      );
    }
    b.writeln();

    // التوصيات.
    if (recommendations.isEmpty) {
      b.writeln('لا توصيات — كل الاستعلامات مغطاة بالفهارس الحالية.');
    } else {
      b.writeln('التوصيات (${recommendations.length}):');
      for (var i = 0; i < recommendations.length; i++) {
        final r = recommendations[i];
        b.writeln(
          '  ${i + 1}. [${r.priority.label}] ${r.table}.${r.columns.join(", ")}',
        );
        b.writeln('     السبب: ${r.reason}');
        b.writeln('     SQL: ${r.sql}');
      }
    }

    return b.toString();
  }

  /// يحسب التقدير الزمني للاستعلام (تقريبي).
  ///
  /// [rows] عدد الصفوف. [hasIndex] هل يوجد فهرس؟
  /// يعود تقدير بالميلي ثانية.
  static double estimateQueryTime({required int rows, required bool hasIndex}) {
    if (rows == 0) return 0.1;
    if (hasIndex) {
      // O(log N) — سريع جداً. لـ 1 صف = 0.02ms (بحث مباشر).
      if (rows == 1) return 0.02;
      return _log2(rows.toDouble()) * 0.05;
    }
    // O(N) — مسح كامل.
    return rows * 0.001; // 1 مايكروثانية لكل صف تقريباً.
  }

  /// يحسب نسبة التحسن المتوقعة من إضافة فهرس.
  ///
  /// [rows] عدد الصفوف. يعود نسبة التحسن (مثلاً 100.0 = 100x أسرع).
  static double expectedImprovement(int rows) {
    if (rows <= 1) return 1.0;
    final withIndex = estimateQueryTime(rows: rows, hasIndex: true);
    final without = estimateQueryTime(rows: rows, hasIndex: false);
    return without / withIndex;
  }

  static double _log2(double x) {
    // log2(x) = ln(x) / ln(2). نستخدم تقريب بسيط.
    if (x <= 1) return 0;
    var result = 0.0;
    var v = x;
    while (v > 1) {
      v /= 2;
      result += 1;
    }
    return result;
  }
}
