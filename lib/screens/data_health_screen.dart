/// صحة البيانات في الواجهة: بطاقة لوحة القيادة + شاشة تفصيلية.
///
/// تربط محرك صحة البيانات النقي (DataHealthEngine) بالبيانات الحية:
/// المستندات من مزود الفواتير، والمصروفات والعملاء من قاعدة البيانات،
/// وأسماء العملاء المكررة من محرك كشف التكرار (DedupEngine)، ويُضاف
/// كذلك فحص القيود المحاسبية (أسطر ثنائية الطرف) على دفتر الأستاذ.
///
/// البطاقة تعرض الدرجة (0..100) وملخص الأخطاء والتحذيرات، والنقر
/// يفتح الشاشة التفصيلية المجمّعة حسب نوع الفحص. لا يعدل أي بيانات
/// — عرض وتنبيه فقط، والتصحيح يبقى قرار المستخدم.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../database/db_helper.dart';
import '../intelligence/dedup_engine.dart';
import '../intelligence/health_engine.dart';
import '../models/invoice.dart';
import '../services/invoices_provider.dart';
import '../widgets/charts.dart';
import '../widgets/ui_kit.dart';

/// بناء تقرير الصحة الكامل من البيانات الحية.
///
/// يقرأ المصروفات والعملاء من قاعدة البيانات، ويستخرج أسماء العملاء
/// المكررة من محرك التكرار، ثم يجمع نتائج فحص المستندات مع فحص
/// القيود على دفتر الأستاذ في تقرير واحد. أي فشل في قراءة المصادر
/// (قناة منصة غائبة مثلًا) يرتقي كخطأ في المستقبل ليُعرض للإعادة.
Future<HealthReport> buildDataHealthReport(List<InvoiceDoc> docs) async {
  final expenses = await DbHelper.instance.getExpenses();
  final customers = await DbHelper.instance.getCustomers();
  final duplicateNames = DedupEngine.duplicateCustomers(customers)
      .map((p) => p.secondary.name)
      .toList();
  final ledger = await DbHelper.instance.getJournal(limit: 100000);
  final report = DataHealthEngine.check(
    docs: docs,
    duplicateClientNames: duplicateNames,
    expenses: expenses,
  );
  final ledgerIssues = DataHealthEngine.checkLedger(ledger);
  return HealthReport(
    issues: [...report.issues, ...ledgerIssues],
    checkedDocs: report.checkedDocs,
  );
}

/// وصف نصي للدرجة (يوازي سلم ألوان حلقة الصحة).
String _scoreLabel(int score) {
  if (score >= 90) return 'ممتازة';
  if (score >= 75) return 'جيدة';
  if (score >= 50) return 'تحتاج انتباهاً';
  return 'تحتاج معالجة';
}

/// لون مستوى المشكلة (نفس سلم ألوان حلقة الصحة).
Color _levelColor(HealthLevel level) {
  switch (level) {
    case HealthLevel.error:
      return const Color(0xFFDC2626);
    case HealthLevel.warning:
      return const Color(0xFFD97706);
    case HealthLevel.ok:
      return const Color(0xFF16A34A);
  }
}

/// بطاقة صحة البيانات في لوحة القيادة — الدرجة والملخص، والنقر
/// يفتح الشاشة التفصيلية. تُعاد النتائج عند العودة منها.
class DataHealthCard extends StatefulWidget {
  const DataHealthCard({super.key});

  @override
  State<DataHealthCard> createState() => _DataHealthCardState();
}

class _DataHealthCardState extends State<DataHealthCard> {
  Future<HealthReport>? _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    final docs = context.read<InvoicesProvider>().allInvoices;
    // حساب المستقبل خارج setState — الدالة غير متزامنة وsetState
    // يمنع أن يعيد الرد الوظيفي Future (المدقق يرمي استثناءً).
    final future = buildDataHealthReport(docs);
    setState(() {
      _future = future;
    });
  }

  Future<void> _openDetails() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const DataHealthScreen()),
    );
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      onTap: _openDetails,
      child: FutureBuilder<HealthReport>(
        future: _future,
        builder: (context, snap) {
          final report = snap.connectionState == ConnectionState.done &&
                  !snap.hasError
              ? snap.data
              : null;
          final errors = report?.errors ?? 0;
          final warnings = report?.warnings ?? 0;
          final subtitle = report == null
              ? (snap.hasError
                  ? 'تعذر إكمال الفحص — اضغط للتفاصيل'
                  : 'جارٍ فحص البيانات...')
              : report.issues.isEmpty
                  ? 'لا مشاكل — كل شيء سليم'
                  : '$errors خطأ • $warnings تحذير • '
                      'فُحص ${report.checkedDocs} مستنداً';
          return Row(
            children: [
              SizedBox(
                width: 64,
                height: 64,
                child: report == null
                    ? (snap.hasError
                        ? const Icon(
                            Icons.broken_image_outlined,
                            size: 28,
                            color: Color(0xFFD97706),
                          )
                        : const Center(
                            child: SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                              ),
                            ),
                          ))
                    : HealthRingChart(
                        score: report.score,
                        size: 64,
                        lineWidth: 7,
                        label: '${report.score}',
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'صحة البيانات',
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: report != null && report.issues.isNotEmpty
                                ? (report.errors > 0
                                    ? _levelColor(HealthLevel.error)
                                    : _levelColor(HealthLevel.warning))
                                : null,
                          ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_left, size: 20),
            ],
          );
        },
      ),
    );
  }
}

/// الشاشة التفصيلية لتقرير صحة البيانات: الدرجة والملخص ثم
/// المشاكل مجمّعة حسب نوع الفحص، مع زر إعادة الفحص.
class DataHealthScreen extends StatefulWidget {
  const DataHealthScreen({super.key});

  @override
  State<DataHealthScreen> createState() => _DataHealthScreenState();
}

class _DataHealthScreenState extends State<DataHealthScreen> {
  Future<HealthReport>? _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    final docs = context.read<InvoicesProvider>().allInvoices;
    // حساب المستقبل خارج setState (انظر ملاحظة البطاقة أعلاه).
    final future = buildDataHealthReport(docs);
    setState(() {
      _future = future;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('صحة البيانات'),
        actions: [
          IconButton(
            tooltip: 'إعادة الفحص',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _reload,
          ),
        ],
      ),
      body: FutureBuilder<HealthReport>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final report = snap.hasError ? null : snap.data;
          if (report == null) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.error_outline, size: 40, color: scheme.error),
                  const SizedBox(height: 12),
                  const Text('تعذر حساب تقرير الصحة'),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: _reload,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('إعادة المحاولة'),
                  ),
                ],
              ),
            );
          }
          if (report.issues.isEmpty) {
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _scoreCard(context, report),
                const SizedBox(height: 12),
                SoftCard(
                  child: Column(
                    children: [
                      const Icon(
                        Icons.verified_rounded,
                        size: 44,
                        color: Color(0xFF16A34A),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'كل شيء سليم',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'لم يجد الفحص أي مشاكل في المستندات '
                        'والمصروفات وأسماء العملاء ودفتر الأستاذ.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            );
          }
          // تجميع المشاكل حسب نوع الفحص مع الحفاظ على ترتيب الاكتشاف.
          final groups = <HealthCheck, List<HealthIssue>>{};
          for (final issue in report.issues) {
            groups.putIfAbsent(issue.check, () => []).add(issue);
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _scoreCard(context, report),
              for (final entry in groups.entries) ...[
                const SizedBox(height: 12),
                SectionHeader(
                  title: '${entry.key.label} (${entry.value.length})',
                ),
                SoftCard(
                  child: Column(
                    children: [
                      for (final issue in entry.value) ...[
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              issue.level == HealthLevel.error
                                  ? Icons.error_outline
                                  : Icons.warning_amber_rounded,
                              size: 18,
                              color: _levelColor(issue.level),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                issue.message,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                          ],
                        ),
                        if (issue != entry.value.last)
                          const Divider(height: 14),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _scoreCard(BuildContext context, HealthReport report) {
    return SoftCard(
      child: Row(
        children: [
          HealthRingChart(
            score: report.score,
            size: 92,
            label: '${report.score}',
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'حالة البيانات: ${_scoreLabel(report.score)}',
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  'فُحص ${report.checkedDocs} مستنداً',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                Text(
                  '${report.errors} خطأ • ${report.warnings} تحذير',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
