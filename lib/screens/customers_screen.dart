import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../intelligence/registry_engine.dart';
import '../models/customer.dart';
import '../models/invoice.dart';
import '../services/invoices_provider.dart';
import '../services/settings_provider.dart';
import '../utils/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/common.dart';
import '../widgets/ui_kit.dart';
import 'customer_details_screen.dart';
import 'open_editor.dart';
import 'reports_pdf_screen.dart';
import '../security/access_control.dart';
import '../security/access_gate.dart';

/// شاشة سجل العملاء: بحث + قائمة بطاقات عملاء بأرصدتهم وإحصاءاتهم
/// + إضافة عميل جديد يدوياً + فتح كشف الحساب والتفاصيل.
class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// ورقة إضافة/تعديل بيانات تواصل عميل.
  Future<void> _editCustomerSheet([CustomerRecord? existing]) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final addressCtrl = TextEditingController(text: existing?.address ?? '');
    final noteCtrl = TextEditingController(text: existing?.note ?? '');
    final isNew = existing == null;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetCtx) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(sheetCtx).viewInsets.bottom,
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isNew ? 'عميل جديد' : 'تعديل بيانات العميل',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15.5,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameCtrl,
                  enabled: isNew,
                  decoration: AppTheme.fieldOf(
                    sheetCtx,
                    'اسم العميل',
                    icon: Icons.person_rounded,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: AppTheme.fieldOf(
                    sheetCtx,
                    'رقم الهاتف',
                    hint: 'اختياري',
                    icon: Icons.phone_rounded,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: addressCtrl,
                  decoration: AppTheme.fieldOf(
                    sheetCtx,
                    'العنوان',
                    hint: 'اختياري',
                    icon: Icons.location_on_rounded,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: noteCtrl,
                  maxLines: 2,
                  minLines: 1,
                  decoration: AppTheme.fieldOf(
                    sheetCtx,
                    'ملاحظة',
                    hint: 'اختياري',
                    icon: Icons.note_rounded,
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () async {
                      final name = nameCtrl.text.trim();
                      if (name.isEmpty) return;
                      final provider = sheetCtx.read<InvoicesProvider>();
                      final ok = await provider.saveCustomer(
                        CustomerRecord(
                          id: existing?.id,
                          name: name,
                          phone: phoneCtrl.text.trim(),
                          address: addressCtrl.text.trim(),
                          note: noteCtrl.text.trim(),
                          createdAtIso: existing?.createdAtIso,
                          updatedAtIso: existing?.updatedAtIso,
                        ),
                      );
                      if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                      _toast(
                        ok
                            ? (isNew
                                  ? 'تمت إضافة العميل'
                                  : 'تم تحديث بيانات العميل')
                            : 'تعذر الحفظ',
                      );
                    },
                    icon: const Icon(Icons.save_rounded),
                    label: const Text('حفظ'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// حذف سجل عميل (لا يحذف مستنداته).
  Future<void> _deleteRecord(CustomerSummary s) async {
    final rec = s.record;
    if (rec?.id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('حذف من السجل'),
        content: Text(
          'سيُحذف "${s.name}" من سجل العملاء فقط، وتبقى مستنداته '
          'والفواتير كما هي. متابعة؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dCtx, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final done = await context.read<InvoicesProvider>().deleteCustomerRecord(
      rec!.id!,
    );
    _toast(done ? 'تم الحذف من السجل' : 'تعذر الحذف');
  }

  List<CustomerSummary> _filtered(List<CustomerSummary> all, String q) {
    final query = q.trim().toLowerCase();
    if (query.isEmpty) return all;
    return all.where((s) => s.name.toLowerCase().contains(query)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<InvoicesProvider>();
    final scheme = Theme.of(context).colorScheme;
    final list = _filtered(provider.customerSummaries, _search.text);
    final hasOutstanding = list.any((s) => s.outstanding > 0);
    return PermissionGate(
      permission: AppPermission.manageCustomers,
      title: 'العملاء',
      child: Scaffold(
        appBar: AppBar(
          title: const Text('العملاء'),
          backgroundColor: scheme.surface,
          foregroundColor: scheme.onSurface,
          actions: [
            IconButton(
              icon: const Icon(Icons.person_add_alt_rounded),
              tooltip: 'عميل جديد',
              onPressed: () => _editCustomerSheet(),
            ),
          ],
        ),
        body: provider.loading && provider.totalCount == 0
            ? const Center(child: CircularProgressIndicator())
            : list.isEmpty
            ? EmptyState(
                title: _search.text.isEmpty
                    ? 'لا يوجد عملاء بعد'
                    : 'لا نتائج مطابقة',
                message: _search.text.isEmpty
                    ? 'أصدر فاتورة باسم عميل أو أضفه يدوياً، وسيبني '
                          'التطبيق سجلُّه تلقائياً مع أرصدته وتاريخه.'
                    : 'جرّب كلمة بحث أخرى.',
                icon: Icons.people_alt_outlined,
                actionLabel: _search.text.isEmpty ? 'إضافة عميل' : null,
                onAction: _search.text.isEmpty
                    ? () => _editCustomerSheet()
                    : null,
              )
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(0, 6, 0, 96),
                itemCount: list.length + 1,
                itemBuilder: (context, i) {
                  if (i == 0) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      child: Column(
                        children: [
                          TextField(
                            controller: _search,
                            onChanged: (_) => setState(() {}),
                            decoration:
                                AppTheme.fieldOf(
                                  context,
                                  'ابحث باسم العميل',
                                  icon: Icons.search_rounded,
                                ).copyWith(
                                  suffixIcon: _search.text.isEmpty
                                      ? null
                                      : IconButton(
                                          icon: const Icon(
                                            Icons.close_rounded,
                                            size: 18,
                                          ),
                                          onPressed: () {
                                            _search.clear();
                                            setState(() {});
                                          },
                                        ),
                                ),
                          ),
                          if (hasOutstanding) ...[
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Icon(
                                  Icons.info_outline_rounded,
                                  size: 14,
                                  color: statusColor(PaymentStatus.unpaid),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'العملاء بمبالغ متبقية مرتَّبون الأعلى رصيداً أولاً',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    );
                  }
                  final s = list[i - 1];
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 5,
                      horizontal: 12,
                    ),
                    child: CustomerCard(
                      summary: s,
                      onOpen: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => CustomerDetailsScreen(summary: s),
                        ),
                      ),
                      onEdit: () => _editCustomerSheet(s.record),
                      onDelete: () => _deleteRecord(s),
                      onStatement: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              ReportsPdfScreen.statement(customerName: s.name),
                        ),
                      ),
                      onNewInvoice: () => openEditor(
                        context,
                        type: DocType.invoice,
                        clientName: s.name,
                        presetCurrency: s.currencies.isNotEmpty
                            ? s.currencies.first
                            : context.read<SettingsProvider>().defaultCurrency,
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

/// بطاقة عميل واحدة في السجل.
class CustomerCard extends StatelessWidget {
  const CustomerCard({
    super.key,
    required this.summary,
    required this.onOpen,
    required this.onEdit,
    required this.onDelete,
    required this.onStatement,
    required this.onNewInvoice,
  });

  final CustomerSummary summary;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onStatement;
  final VoidCallback onNewInvoice;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasDue = summary.outstanding > 0;
    return SoftCard(
      onTap: onOpen,
      padding: const EdgeInsets.all(13),
      child: Column(
        children: [
          Row(
            children: [
              AvatarCircle(
                initial: summary.name.trim().isEmpty
                    ? '؟'
                    : summary.name.trim().substring(0, 1),
                size: 46,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            summary.name,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14.5,
                              color: scheme.onSurface,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (hasDue)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: statusColor(
                                PaymentStatus.unpaid,
                              ).withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'متبقي: ${fmtMoney(summary.outstanding)}',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: statusColor(PaymentStatus.unpaid),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      summary.record?.phone.trim().isNotEmpty ?? false
                          ? summary.record!.phone.trim()
                          : '${summary.docsCount} مستند • آخر نشاط ${fmtDate(_iso(summary.lastActivity))}',
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        _miniStat(
                          context,
                          label: 'إجمالي التعامل',
                          value: fmtCompactMoney(summary.totalBilled),
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 12),
                        _miniStat(
                          context,
                          label: 'نسبة السداد',
                          value: '${(summary.paymentRate * 100).round()}%',
                          color: summary.paymentRate >= 0.99
                              ? statusColor(PaymentStatus.paid)
                              : summary.paymentRate > 0
                              ? statusColor(PaymentStatus.partial)
                              : statusColor(PaymentStatus.unpaid),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // إجراءات سريعة.
          Row(
            children: [
              _actionBtn(
                context,
                icon: Icons.receipt_long_rounded,
                label: 'فاتورة',
                onTap: onNewInvoice,
              ),
              const SizedBox(width: 8),
              _actionBtn(
                context,
                icon: Icons.assignment_rounded,
                label: 'كشف حساب',
                onTap: onStatement,
              ),
              const Spacer(),
              _actionBtn(
                context,
                icon: Icons.edit_rounded,
                label: 'تعديل',
                onTap: onEdit,
                quiet: true,
              ),
              const SizedBox(width: 8),
              if (summary.record?.id != null)
                _actionBtn(
                  context,
                  icon: Icons.delete_outline_rounded,
                  label: 'حذف',
                  onTap: onDelete,
                  quiet: true,
                  color: scheme.error,
                ),
            ],
          ),
        ],
      ),
    );
  }

  String _iso(DateTime d) => d.toIso8601String();

  Widget _miniStat(
    BuildContext context, {
    required String label,
    required String value,
    required Color color,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label: ',
          style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _actionBtn(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool quiet = false,
    Color? color,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final c = color ?? (quiet ? scheme.onSurfaceVariant : scheme.primary);
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: c.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: c),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: c,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// تنسيق مبلغ مضغوط (بلا كسور زائدة).
String fmtCompactMoney(double v) =>
    v == v.roundToDouble() ? fmtInt(v.round()) : fmtMoney(v);
