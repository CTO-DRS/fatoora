/// مركز التنبيهات الذكية في الواجهة: بطاقة لوحة القيادة + شاشة تفصيلية.
///
/// تربط المحرك النقي [AlertCenterEngine] بالبيانات الحية: تقرير
/// الصحة الكامل من [buildDataHealthReport] (المستندات + القيود +
/// المكرر + المصروفات)، وحالات المخزون من مزود المخزون عبر
/// [StockEngine]، وقرار النسخة الاحتياطية المستحقة من التفضيلات
/// عبر [BackupScheduleEngine.isDue]، والمستندات من مزود الفواتير.
///
/// البطاقة تعرض عدّادات الخطورة وأشد تنبيه، والنقر يفتح الشاشة
/// التفصيلية بكل التنبيهات وأزرار المتابعة إلى الشاشة الأم لكل
/// تصنيف. لا يعدل أي بيانات — عرض وتنبيه فقط، وكل تصحيح يبقى بيد
/// المستخدم عبر الشاشة الأم المطلوبة.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../intelligence/alert_center_engine.dart';
import '../intelligence/backup_schedule_engine.dart';
import '../models/invoice.dart';
import '../services/inventory_provider.dart';
import '../services/invoices_provider.dart';
import '../services/settings_provider.dart';
import '../widgets/ui_kit.dart';
import 'data_health_screen.dart';
import 'documents_screen.dart';
import 'inventory_screen.dart';
import 'reports_screen.dart';
import 'settings_screen.dart';

/// بناء تقرير التنبيهات من البيانات الحية.
///
/// [health] يمرر جاهزاً إن وُجد (بطاقة صحة البيانات تبنيه أصلاً)،
/// وإلا يُبنى من قاعدة البيانات. أي فشل في مصدر فرعي يرفق تحذيراً
/// واحدًا واضحاً بدل ترك المركز صامتاً.
Future<AlertReport> buildAlertReport(
  List<InvoiceDoc> docs, {
  HealthReport? health,
  List<StockStatus> stock = const [],
  bool backupDue = false,
  String? backupDueText,
  DateTime? now,
}) =>
    Future.value(AlertCenterEngine.build(
      docs: docs,
      health: health,
      stock: stock,
      backupDue: backupDue,
      backupDueText: backupDueText,
      now: now,
    ));

/// تجميع كل المدخلات الحية للمحرك من المزودين وقاعدة البيانات.
Future<AlertReport> buildLiveAlertReport(BuildContext context) async {
  final docs = context.read<InvoicesProvider>().allInvoices;
  final inventory = context.read<InventoryProvider>();
  final settings = context.read<SettingsProvider>();

  HealthReport? health;
  try {
    health = await buildDataHealthReport(docs);
  } catch (_) {
    // فشل فحص الصحة لا يمنع بقية التنبيهات — يظهر تحذير عام أدناه.
  }

  List<StockStatus> stock = const [];
  try {
    stock = inventory.statuses(docs, invoices.catalogRecords);
  } catch (_) {
    // لا مخزون محمّل — يُترك فارغاً بلا تنبيه إعادة طلب.
  }

  var backupDue = false;
  String? backupDueText;
  try {
    if (settings.autoBackupEnabled &&
        settings.autoBackupFrequency != AutoBackupFrequency.disabled) {
      final now = DateTime.now();
      backupDue = BackupScheduleEngine.isDue(
        frequency: settings.autoBackupFrequency,
        lastRunIso: settings.autoBackupLastRunIso,
        now: now,
      );
      if (backupDue) {
        backupDueText =
            'النسخة الاحتياطية التلقائية '
            '(${BackupScheduleEngine.humanizeDue(
              frequency: settings.autoBackupFrequency,
              lastRunIso: settings.autoBackupLastRunIso,
              now: now,
            )})';
      }
    }
  } catch (_) {
    // التفضيلات غير جاهزة — لا تنبيه نسخ احتياطي في هذه الدورة.
  }

  return AlertCenterEngine.build(
    docs: docs,
    health: health,
    stock: stock,
    backupDue: backupDue,
    backupDueText: backupDueText,
  );
}

/// لون خطورة التنبيه — نفس سلم ألوان الصحة المعتمد.
Color severityColor(AlertSeverity severity) {
  switch (severity) {
    case AlertSeverity.critical:
      return const Color(0xFFDC2626);
    case AlertSeverity.warning:
      return const Color(0xFFD97706);
    case AlertSeverity.info:
      return const Color(0xFF2563EB);
  }
}

/// أيقونة تصنيف التنبيه.
IconData categoryIcon(AlertCategory category) {
  switch (category) {
    case AlertCategory.collections:
      return Icons.schedule_rounded;
    case AlertCategory.dataHealth:
      return Icons.health_and_safety_rounded;
    case AlertCategory.inventory:
      return Icons.inventory_2_rounded;
    case AlertCategory.numbering:
      return Icons.rule_rounded;
    case AlertCategory.backup:
      return Icons.backup_rounded;
    case AlertCategory.followUp:
      return Icons.connect_without_contact_rounded;
  }
}

/// تسمية عربية للتصنيف.
String categoryLabel(AlertCategory category) {
  switch (category) {
    case AlertCategory.collections:
      return 'التحصيل';
    case AlertCategory.dataHealth:
      return 'سلامة البيانات';
    case AlertCategory.inventory:
      return 'المخزون';
    case AlertCategory.numbering:
      return 'الترقيم';
    case AlertCategory.backup:
      return 'النسخ الاحتياطي';
    case AlertCategory.followUp:
      return 'متابعة';
  }
}

/// صف عدّادات الخطورة: ثلاث شارات ملونة بأعدادها.
class AlertSeverityChips extends StatelessWidget {
  const AlertSeverityChips({
    super.key,
    required this.critical,
    required this.warning,
    required this.info,
    this.compact = false,
  });

  final int critical;
  final int warning;
  final int info;

  /// وضع مضغوط داخل البطاقة (خط أصغر وأرقام فقط).
  final bool compact;

  @override
  Widget build(BuildContext context) {
    Widget chip(String label, int count, Color color) {
      if (count <= 0) return const SizedBox.shrink();
      final text = compact ? '$count' : '$label $count';
      return Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 10 : 12,
          vertical: compact ? 4 : 6,
        ),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Text(
          text,
          style: TextStyle(
            color: color,
            fontSize: compact ? 11 : 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }

    return Wrap(spacing: 8, runSpacing: 6, children: [
      chip('حرج', critical, severityColor(AlertSeverity.critical)),
      chip('تحذير', warning, severityColor(AlertSeverity.warning)),
      chip('معلومة', info, severityColor(AlertSeverity.info)),
    ]);
  }
}

/// بطاقة مركز التنبيهات في لوحة القيادة — العدّادات وأشد تنبيه،
/// والنقر يفتح الشاشة التفصيلية ويُعيد الفحص عند العودة منها.
class AlertsCenterCard extends StatefulWidget {
  const AlertsCenterCard({super.key});

  @override
  State<AlertsCenterCard> createState() => _AlertsCenterCardState();
}

class _AlertsCenterCardState extends State<AlertsCenterCard> {
  Future<AlertReport>? _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    final future = buildLiveAlertReport(context);
    setState(() => _future = future);
  }

  Future<void> _openDetails() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const AlertsCenterScreen()),
    );
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      onTap: _openDetails,
      child: FutureBuilder<AlertReport>(
        future: _future,
        builder: (context, snap) {
          final report = snap.connectionState == ConnectionState.done &&
                  !snap.hasError
              ? snap.data
              : null;
          final empty =
              report == null || report.isEmpty;
          final subtitle = report == null
              ? (snap.hasError
                  ? 'تعذر جمع التنبيهات — اضغط للتفاصيل'
                  : 'جارٍ جمع التنبيهات...')
              : empty
                  ? 'لا تنبيهات الآن — كل شيء تحت السيطرة'
                  : report.top!.title;
          final accent = empty || report == null
              ? const Color(0xFF16A34A)
              : severityColor(report.top!.severity);
          return Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: accent.withValues(alpha: 0.35)),
                ),
                child: Icon(
                  empty ? Icons.verified_rounded : Icons.notifications_active_rounded,
                  color: accent,
                  size: 26,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'مركز التنبيهات الذكية',
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: accent,
                          ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (report != null && !empty) ...[
                      const SizedBox(height: 8),
                      AlertSeverityChips(
                        critical: report.criticalCount,
                        warning: report.warningCount,
                        info: report.infoCount,
                        compact: true,
                      ),
                    ],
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

/// الشاشة التفصيلية لمركز التنبيهات: ملخص الخطورة ثم بطاقة لكل
/// تنبيه بنصه الكامل وزر المتابعة إلى الشاشة الأم المناسبة.
class AlertsCenterScreen extends StatefulWidget {
  const AlertsCenterScreen({super.key});

  @override
  State<AlertsCenterScreen> createState() => _AlertsCenterScreenState();
}

class _AlertsCenterScreenState extends State<AlertsCenterScreen> {
  late Future<AlertReport> _future;

  @override
  void initState() {
    super.initState();
    _future = buildLiveAlertReport(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('مركز التنبيهات الذكية')),
      body: FutureBuilder<AlertReport>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline_rounded,
                        size: 40, color: Color(0xFFD97706)),
                    const SizedBox(height: 12),
                    Text(
                      'تعذر جمع التنبيهات — أعد المحاولة من لوحة القيادة',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
            );
          }
          final report = snap.data!;
          if (report.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.verified_rounded,
                      size: 56, color: Color(0xFF16A34A)),
                  const SizedBox(height: 12),
                  Text(
                    'لا تنبيهات الآن',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'ديونك سليمة وبياناتك متوازنة ومخزونك فوق الحد — '
                    'يُعاد الفحص تلقائياً مع كل تغيير',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              AlertSeverityChips(
                critical: report.criticalCount,
                warning: report.warningCount,
                info: report.infoCount,
              ),
              const SizedBox(height: 6),
              Text(
                'مرتّبة من الأشد — التحليل يجري داخل جهازك بالكامل',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              for (final alert in report.alerts)
                _AlertTile(alert: alert, onFollow: () => _follow(alert)),
            ],
          );
        },
      ),
    );
  }

  /// فتح الشاشة الأم للتصنيف — كل شاشة تحمي نفسها ببوابة صلاحياتها.
  Future<void> _follow(SmartAlert alert) async {
    Widget? target;
    switch (alert.category) {
      case AlertCategory.collections:
      case AlertCategory.numbering:
        target = const ReportsScreen();
      case AlertCategory.dataHealth:
        target = const DataHealthScreen();
      case AlertCategory.inventory:
        target = const InventoryScreen();
      case AlertCategory.backup:
        target = const SettingsScreen();
      case AlertCategory.followUp:
        target = const DocumentsScreen();
    }
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => target!),
    );
    if (mounted) {
      setState(() => _future = buildLiveAlertReport(context));
    }
  }
}

/// بطاقة تنبيه واحدة داخل الشاشة — شريط لون بخطورة التنبيه وأيقونة
/// تصنيفه ونصه الكامل وزر متابعة اختياري.
class _AlertTile extends StatelessWidget {
  const _AlertTile({required this.alert, required this.onFollow});

  final SmartAlert alert;
  final VoidCallback onFollow;

  @override
  Widget build(BuildContext context) {
    final color = severityColor(alert.severity);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SoftCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(categoryIcon(alert.category), color: color, size: 22),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        alert.title,
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        '${categoryLabel(alert.category)}'
                        '${alert.count > 1 ? ' • ${alert.count} عنصر' : ''}',
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: color),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              alert.body,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.5),
            ),
            if (alert.actionLabel != null) ...[
              const SizedBox(height: 10),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: onFollow,
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: Text('متابعة في ${alert.actionLabel}'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
