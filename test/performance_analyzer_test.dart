import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/database/performance_analyzer.dart';

void main() {
  group('IndexPriority — labels', () {
    test('كل أولوية لها label عربي', () {
      expect(IndexPriority.critical.label, 'حرج');
      expect(IndexPriority.high.label, 'عالٍ');
      expect(IndexPriority.medium.label, 'متوسط');
      expect(IndexPriority.low.label, 'منخفض');
    });
  });

  group('PerformanceAnalyzer — analyze', () {
    test('لا توصيات للاستعلامات المغطاة', () {
      final patterns = [
        const QueryPattern(
          table: 'invoices',
          whereColumns: ['doc_type'],
          orderByColumns: [],
          frequency: 5,
        ),
      ];
      final existing = {
        'invoices': [
          ['doc_type'],
        ],
      };
      final recs = PerformanceAnalyzer.analyze(
        patterns: patterns,
        existingIndexes: existing,
      );
      expect(recs, isEmpty);
    });

    test('توصية حرجة لاستعلام متكرر بلا فهرس', () {
      final patterns = [
        const QueryPattern(
          table: 'invoices',
          whereColumns: ['client_name'],
          orderByColumns: [],
          frequency: 5,
        ),
      ];
      final recs = PerformanceAnalyzer.analyze(
        patterns: patterns,
        existingIndexes: {},
      );
      expect(recs.length, 1);
      expect(recs.first.priority, IndexPriority.critical);
      expect(recs.first.table, 'invoices');
      expect(recs.first.columns, contains('client_name'));
      expect(recs.first.sql, contains('CREATE INDEX'));
    });

    test('توصية عالية لتكرار 3-4', () {
      final patterns = [
        const QueryPattern(
          table: 'journal',
          whereColumns: ['account'],
          orderByColumns: [],
          frequency: 3,
        ),
      ];
      final recs = PerformanceAnalyzer.analyze(
        patterns: patterns,
        existingIndexes: {},
      );
      expect(recs.first.priority, IndexPriority.high);
    });

    test('توصية متوسطة لتكرار 2', () {
      final patterns = [
        const QueryPattern(
          table: 'expenses',
          whereColumns: ['category'],
          orderByColumns: [],
          frequency: 2,
        ),
      ];
      final recs = PerformanceAnalyzer.analyze(
        patterns: patterns,
        existingIndexes: {},
      );
      expect(recs.first.priority, IndexPriority.medium);
    });

    test('توصية منخفضة لتكرار 1', () {
      final patterns = [
        const QueryPattern(
          table: 'audit_log',
          whereColumns: ['entity'],
          orderByColumns: [],
          frequency: 1,
        ),
      ];
      final recs = PerformanceAnalyzer.analyze(
        patterns: patterns,
        existingIndexes: {},
      );
      expect(recs.first.priority, IndexPriority.low);
    });

    test('توصيات مرتبة بالأولوية (حرج أولاً)', () {
      final patterns = [
        const QueryPattern(
          table: 't1',
          whereColumns: ['a'],
          orderByColumns: [],
          frequency: 1,
        ),
        const QueryPattern(
          table: 't2',
          whereColumns: ['b'],
          orderByColumns: [],
          frequency: 5,
        ),
        const QueryPattern(
          table: 't3',
          whereColumns: ['c'],
          orderByColumns: [],
          frequency: 3,
        ),
      ];
      final recs = PerformanceAnalyzer.analyze(
        patterns: patterns,
        existingIndexes: {},
      );
      expect(recs.first.priority, IndexPriority.critical);
      expect(recs[1].priority, IndexPriority.high);
      expect(recs[2].priority, IndexPriority.low);
    });

    test('فهرس يغطي بادئة الأعمدة = لا توصية', () {
      final patterns = [
        const QueryPattern(
          table: 'invoices',
          whereColumns: ['doc_type', 'date_iso'],
          orderByColumns: [],
          frequency: 5,
        ),
      ];
      final existing = {
        'invoices': [
          ['doc_type', 'date_iso', 'id'],
        ],
      };
      final recs = PerformanceAnalyzer.analyze(
        patterns: patterns,
        existingIndexes: existing,
      );
      expect(recs, isEmpty);
    });

    test('فهرس لا يغطي بادئة = توصية', () {
      final patterns = [
        const QueryPattern(
          table: 'invoices',
          whereColumns: ['doc_type'],
          orderByColumns: [],
          frequency: 5,
        ),
      ];
      // فهرس يبدأ بعمود آخر — لا يغطي.
      final existing = {
        'invoices': [
          ['client_name', 'doc_type'],
        ],
      };
      final recs = PerformanceAnalyzer.analyze(
        patterns: patterns,
        existingIndexes: existing,
      );
      expect(recs.length, 1);
    });

    test('أعمدة ORDER BY تُضاف للفهرس', () {
      final patterns = [
        const QueryPattern(
          table: 'invoices',
          whereColumns: ['doc_type'],
          orderByColumns: ['updated_at'],
          frequency: 5,
        ),
      ];
      final recs = PerformanceAnalyzer.analyze(
        patterns: patterns,
        existingIndexes: {},
      );
      expect(recs.first.columns, contains('doc_type'));
      expect(recs.first.columns, contains('updated_at'));
    });

    test('لا تكرار في التوصيات لنفس الجدول/الأعمدة', () {
      final patterns = [
        const QueryPattern(
          table: 'invoices',
          whereColumns: ['a'],
          orderByColumns: [],
          frequency: 5,
        ),
        const QueryPattern(
          table: 'invoices',
          whereColumns: ['a'],
          orderByColumns: [],
          frequency: 4,
        ),
      ];
      final recs = PerformanceAnalyzer.analyze(
        patterns: patterns,
        existingIndexes: {},
      );
      expect(recs.length, 1);
    });
  });

  group('PerformanceAnalyzer — computeStats', () {
    test('يبني إحصائيات مرتبة تنازلياً', () {
      final stats = PerformanceAnalyzer.computeStats(
        tableSizes: {'invoices': 5000, 'journal': 1000, 'audit_log': 200},
        indexCounts: {'invoices': 3, 'journal': 2, 'audit_log': 1},
      );
      expect(stats.first.name, 'invoices'); // الأكبر أولاً.
      expect(stats.first.estimatedRows, 5000);
      expect(stats.first.indexCount, 3);
      expect(stats.last.name, 'audit_log');
    });

    test('isLarge > 1000', () {
      final stats = PerformanceAnalyzer.computeStats(
        tableSizes: {'t1': 1500, 't2': 500},
        indexCounts: {},
      );
      expect(stats[0].isLarge, isTrue); // 1500.
      expect(stats[1].isLarge, isFalse); // 500.
    });

    test('isHuge > 10000', () {
      final stats = PerformanceAnalyzer.computeStats(
        tableSizes: {'t1': 15000, 't2': 5000},
        indexCounts: {},
      );
      expect(stats[0].isHuge, isTrue); // 15000.
      expect(stats[1].isHuge, isFalse); // 5000.
    });

    test('hasIndex = indexCount > 0', () {
      final stats = PerformanceAnalyzer.computeStats(
        tableSizes: {'t1': 100},
        indexCounts: {'t1': 0},
      );
      expect(stats.first.hasIndex, isFalse);
    });
  });

  group('PerformanceAnalyzer — buildReport', () {
    test('تقرير فارغ بلا توصيات', () {
      final report = PerformanceAnalyzer.buildReport(
        recommendations: const [],
        stats: const [],
      );
      expect(report, contains('تقرير أداء'));
      expect(report, contains('لا توصيات'));
    });

    test('تقرير بتوصيات', () {
      final recs = [
        IndexRecommendation(
          table: 'invoices',
          columns: const ['client_name'],
          reason: 'استعلام متكرر',
          priority: IndexPriority.critical,
          sql: 'CREATE INDEX IF NOT EXISTS idx_t ON t (c);',
        ),
      ];
      final stats = [
        const TableStats(
          name: 'invoices',
          estimatedRows: 5000,
          hasIndex: true,
          indexCount: 3,
        ),
      ];
      final report = PerformanceAnalyzer.buildReport(
        recommendations: recs,
        stats: stats,
      );
      expect(report, contains('invoices'));
      expect(report, contains('5000'));
      expect(report, contains('حرج'));
      expect(report, contains('CREATE INDEX'));
    });
  });

  group('PerformanceAnalyzer — estimateQueryTime', () {
    test('0 صفوف = ~0.1ms', () {
      final t = PerformanceAnalyzer.estimateQueryTime(rows: 0, hasIndex: false);
      expect(t, closeTo(0.1, 0.01));
    });

    test('مع فهرس = أسرع من بلا فهرس', () {
      final withIdx = PerformanceAnalyzer.estimateQueryTime(
        rows: 10000,
        hasIndex: true,
      );
      final without = PerformanceAnalyzer.estimateQueryTime(
        rows: 10000,
        hasIndex: false,
      );
      expect(withIdx, lessThan(without));
    });

    test('1 صف = سريع دائماً (كلاهما صغير)', () {
      final withIdx = PerformanceAnalyzer.estimateQueryTime(
        rows: 1,
        hasIndex: true,
      );
      final without = PerformanceAnalyzer.estimateQueryTime(
        rows: 1,
        hasIndex: false,
      );
      // كلاهما سريع (< 1ms) — الفهرس لا يفيد لصف واحد لكنه ليس بطيئاً.
      expect(withIdx, lessThan(1.0));
      expect(without, lessThan(1.0));
    });
  });

  group('PerformanceAnalyzer — expectedImprovement', () {
    test('1 صف = 1.0 (لا تحسن)', () {
      expect(PerformanceAnalyzer.expectedImprovement(1), 1.0);
    });

    test('10000 صف = تحسن كبير', () {
      final imp = PerformanceAnalyzer.expectedImprovement(10000);
      expect(imp, greaterThan(10));
    });

    test('تحسن يزيد مع حجم البيانات', () {
      final small = PerformanceAnalyzer.expectedImprovement(100);
      final large = PerformanceAnalyzer.expectedImprovement(10000);
      expect(large, greaterThan(small));
    });
  });
}
