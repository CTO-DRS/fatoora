import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../intelligence/aging_engine.dart';
import '../models/customer.dart';
import '../services/invoices_provider.dart';
import '../services/settings_provider.dart';
import '../services/statement_export_service.dart';
import '../utils/formatters.dart';
import '../utils/share_message.dart';
import '../widgets/ui_kit.dart';
import 'reports_pdf_screen.dart';

/// شاشة «العملاء الآجلون» — قائمة العملاء ذوي أرصدة مستحقة (متبقّين)
/// مع إجراءات سريعة لكل عميل: كشف حساب PDF، تصدير CSV، ومشاركة رسالة
/// واتساب تتضمن ملخص الرصيد.
///
/// تُبنى القائمة من `customerSummaries` حيث `outstanding > 0`، مرتبة
/// تنازلياً بالمبلغ المستحق. لا تُعدّل أي شاشة قائمة، بل هي مسار مستقل
/// يُفتح من مركز التقارير.
class DeferredCustomersScreen extends StatefulWidget {
  const DeferredCustomersScreen({super.key, this.initialCurrency});

  /// عملة فلترة اختيارية (فارغة = كل العملات).
  final String? initialCurrency;

  @override
  State<DeferredCustomersScreen> createState() =>
      _DeferredCustomersScreenState();
}

class _DeferredCustomersScreenState extends State<DeferredCustomersScreen> {
  String? _currencyFilter;

  @override
  void initState() {
    super.initState();
    _currencyFilter = widget.initialCurrency;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final provider = context.watch<InvoicesProvider>();
    final org = context.read<SettingsProvider>().org;
    final all = provider.customerSummaries
        .where((s) => s.outstanding > 0)
        .toList()
      ..sort((a, b) => b.outstanding.compareTo(a.outstanding));

    final currencies = <String>{};
    for (final s in all) {
      currencies.addAll(s.currencies);
    }
    final currencyList = currencies.toList()..sort();
    if (_currencyFilter != null &&
        _currencyFilter!.isNotEmpty &&
        !currencyList.contains(_currencyFilter)) {
      _currencyFilter = null;
    }

    final filtered = _currencyFilter == null || _currencyFilter!.isEmpty
        ? all
        : all
            .where(
              (s) => s.currencies.contains(_currencyFilter),
            )
            .toList();

    final totalOutstanding =
        filtered.fold<double>(0, (s, c) => s + c.outstanding);
    final accent = const Color(0xFF12B886);
    final teal = const Color(0xFF0F766E);

    return Scaffold(
      appBar: AppBar(
        title: const Text('العملاء الآجلون'),
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          // ---------- ملخص أعلى ----------
          SoftCard(
            fillColor: teal.withValues(alpha: 0.08),
            borderColor: teal.withValues(alpha: 0.25),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.schedule_send_rounded,
                    color: teal,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'إجمالي المستحقات',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        fmtMoney(totalOutstanding),
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: teal,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'عدد العملاء',
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      filtered.length.toString(),
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: scheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // ---------- فلتر العملة ----------
          if (currencyList.length > 1) ...[
            SectionHeader(
              title: 'فلترة بالعملة',
              icon: Icons.filter_list_rounded,
            ),
            const SizedBox(height: 8),
            FilterPills<String>(
              items: [
                ('', 'الكل', Icons.all_inclusive_rounded),
                for (final c in currencyList) (c, c, Icons.payments_rounded),
              ],
              selected: _currencyFilter ?? '',
              onSelect: (v) => setState(() => _currencyFilter = v),
            ),
            const SizedBox(height: 8),
          ],

          // ---------- قائمة العملاء ----------
          SectionHeader(
            title: 'العملاء المستحق عليهم',
            icon: Icons.group_rounded,
          ),
          const SizedBox(height: 10),
          if (filtered.isEmpty)
            SoftCard(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: Column(
                    children: [
                      Icon(
                        Icons.check_circle_outline_rounded,
                        size: 40,
                        color: accent,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'لا توجد أرصدة مستحقة حالياً',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            for (final s in filtered) ...[
              _DeferredCustomerCard(
                summary: s,
                currency: _currencyFilter ?? '',
                org: org,
                docs: provider.allInvoices,
              ),
              const SizedBox(height: 12),
            ],
        ],
      ),
    );
  }
}

/// بطاقة عميل آجل واحد: الاسم، المتبقي، العملات، وصف الإجراءات.
class _DeferredCustomerCard extends StatelessWidget {
  const _DeferredCustomerCard({
    required this.summary,
    required this.currency,
    required this.org,
    required this.docs,
  });

  final dynamic summary; // CustomerSummary
  final String currency;
  final OrgInfo org;
  final List<dynamic> docs; // List<InvoiceDoc>

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = const Color(0xFF12B886);
    final teal = const Color(0xFF0F766E);
    final name = (summary.name as String).trim();
    final outstanding = summary.outstanding as double;
    final currencies = (summary.currencies as List).cast<String>();
    final record = summary.record as CustomerRecord?;

    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: accent.withValues(alpha: 0.16),
                foregroundColor: teal,
                child: Text(_initials(name)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      currencies.isEmpty
                          ? 'متبقّي'
                          : 'متبقّي · ${currencies.join('، ')}',
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: teal.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  fmtMoney(outstanding),
                  style: TextStyle(
                    color: teal,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          if (record != null && record.phone.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.phone_rounded, size: 14, color: scheme.onSurfaceVariant),
                const SizedBox(width: 6),
                Text(
                  record.phone.trim(),
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ReportsPdfScreen.statement(
                        customerName: name,
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                  label: const Text('كشف PDF'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: () => _exportCsv(context, name),
                  icon: const Icon(Icons.table_view_rounded, size: 18),
                  label: const Text('CSV'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _shareText(name),
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.share_rounded, size: 18),
                  label: const Text('مشاركة'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _initials(String name) {
    if (name.isEmpty) return '؟';
    final parts = name.split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    final list = parts.toList();
    if (list.isEmpty) return name.substring(0, 1);
    if (list.length == 1) return list[0].substring(0, 1);
    return '${list[0].substring(0, 1)}${list[1].substring(0, 1)}';
  }

  Future<void> _exportCsv(BuildContext context, String name) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final st = StatementBuilder.build(
        customerName: name,
        docs: docs.cast(),
        currency: currency,
      );
      final path = await StatementExportService.exportStatementCsv(st, org: org);
      messenger.showSnackBar(
        SnackBar(
          content: Text('تم حفظ كشف الحساب CSV في: $path'),
          duration: const Duration(seconds: 4),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('تعذر تصدير كشف الحساب')),
      );
    }
  }

  Future<void> _shareText(String name) async {
    final st = StatementBuilder.build(
      customerName: name,
      docs: docs.cast(),
      currency: currency,
    );
    final message = statementShareMessage(st, orgName: org.name);
    try {
      await SharePlus.instance.share(ShareParams(text: message, title: 'كشف حساب $name'));
    } catch (_) {
      // تجاهل بأمان — بعض المنصات لا تدعم المشاركة النصية.
    }
  }
}
