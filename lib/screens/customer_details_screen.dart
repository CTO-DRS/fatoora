import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../intelligence/registry_engine.dart';
import '../models/invoice.dart';
import '../services/intelligence_provider.dart';
import '../services/invoices_provider.dart';
import '../utils/formatters.dart';
import '../widgets/common.dart';
import '../widgets/ui_kit.dart';
import 'open_editor.dart';
import 'reports_pdf_screen.dart';
import 'voice_note_sheet.dart';
import '../voice/voice_note_engine.dart';

/// شاشة تفاصيل عميل واحد: ترويسة بياناته، بطاقات أرقامه، فواتيره،
/// ومواعيد التحصيل المتوقعة من محرك الذكاء.
class CustomerDetailsScreen extends StatelessWidget {
  const CustomerDetailsScreen({super.key, required this.summary});

  final CustomerSummary summary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final provider = context.watch<InvoicesProvider>();
    final intel = context.watch<IntelligenceProvider>();
    // ملخص محدث دائماً من المصدر.
    final live = provider.customerSummaryByName(summary.name) ?? summary;
    final docs = provider.docsOfCustomer(live.name);

    return Scaffold(
      appBar: AppBar(
        title: Text(live.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.graphic_eq_rounded),
            tooltip: 'ملاحظات صوتية',
            onPressed: () => showVoiceNotesSheet(
              context,
              refType: VoiceNoteRefType.customer,
              refKey: live.name,
              refTitle: live.name,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.assignment_rounded),
            tooltip: 'كشف حساب PDF',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) =>
                    ReportsPdfScreen.statement(customerName: live.name),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.receipt_long_rounded),
            tooltip: 'فاتورة جديدة لهذا العميل',
            onPressed: () => openEditor(
              context,
              type: DocType.invoice,
              clientName: live.name,
              presetCurrency: live.currencies.isNotEmpty
                  ? live.currencies.first
                  : context.read<IntelligenceProvider>().hasData
                  ? ''
                  : '',
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          // ترويسة العميل.
          SoftCard(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                AvatarCircle(
                  initial: live.name.trim().isEmpty
                      ? '؟'
                      : live.name.trim().substring(0, 1),
                  size: 56,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        live.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16.5,
                        ),
                      ),
                      const SizedBox(height: 3),
                      if (live.record?.phone.trim().isNotEmpty ?? false)
                        _infoRow(
                          context,
                          Icons.phone_rounded,
                          live.record!.phone.trim(),
                        ),
                      if (live.record?.address.trim().isNotEmpty ?? false)
                        _infoRow(
                          context,
                          Icons.location_on_rounded,
                          live.record!.address.trim(),
                        ),
                      if (live.record?.note.trim().isNotEmpty ?? false)
                        _infoRow(
                          context,
                          Icons.note_rounded,
                          live.record!.note.trim(),
                        ),
                      if ((live.record?.phone.trim().isEmpty ?? true) &&
                          (live.record?.address.trim().isEmpty ?? true) &&
                          (live.record?.note.trim().isEmpty ?? true))
                        Text(
                          'لا توجد بيانات تواصل محفوظة — عدل السجل لإضافتها',
                          style: TextStyle(
                            fontSize: 11,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // بطاقات الأرقام.
          Row(
            children: [
              Expanded(
                child: MiniStatCard(
                  title: 'إجمالي التعامل',
                  value: fmtMoney(live.totalBilled),
                  icon: Icons.account_balance_wallet_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: MiniStatCard(
                  title: 'المحصّل',
                  value: fmtMoney(live.totalPaid),
                  icon: Icons.check_circle_rounded,
                  iconColor: statusColor(PaymentStatus.paid),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: MiniStatCard(
                  title: 'المتبقي',
                  value: fmtMoney(live.outstanding),
                  icon: Icons.hourglass_bottom_rounded,
                  iconColor: statusColor(PaymentStatus.unpaid),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: MiniStatCard(
                  title: 'عدد المستندات',
                  value: fmtInt(live.docsCount),
                  icon: Icons.description_rounded,
                  iconColor: const Color(0xFF0EA5E9),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // توقعات التحصيل من المحرك الاستباقي.
          _expectedCollectionCard(context, intel, live),
          const SizedBox(height: 14),
          // مستندات العميل.
          SectionHeader(title: 'مستندات العميل', icon: Icons.folder_rounded),
          const SizedBox(height: 8),
          if (docs.isEmpty)
            SoftCard(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Center(
                  child: Text(
                    'لا توجد مستندات لهذا العميل بعد',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            )
          else
            for (final d in docs)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _docRow(
                  context,
                  d,
                  onOpen: () => openEditor(context, existing: d),
                ),
              ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _infoRow(BuildContext context, IconData icon, String text) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(
        children: [
          Icon(icon, size: 13, color: scheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  /// بطاقة التاريخ المتوقع للتحصيل (من التحليل الاستباقي).
  Widget _expectedCollectionCard(
    BuildContext context,
    IntelligenceProvider intel,
    CustomerSummary live,
  ) {
    final proactive = intel.report?.proactive;
    if (proactive == null || proactive.expectedCollections.isEmpty) {
      return const SizedBox.shrink();
    }
    final docs = context.read<InvoicesProvider>().docsOfCustomer(live.name);
    final expected = <(String, DateTime, double, String)>[];
    for (final d in docs) {
      if (d.remaining <= 0) continue;
      final e = proactive.expectedCollections[d.docNumber];
      if (e != null) {
        expected.add((d.docNumber, e, d.remaining, d.currency));
      }
    }
    if (expected.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(
            title: 'تحصيل متوقع',
            icon: Icons.event_available_rounded,
          ),
          const SizedBox(height: 6),
          for (final (num, date, amount, cur) in expected)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Icon(Icons.schedule_rounded, size: 14, color: scheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '$num — ${fmtDate(date.toIso8601String())}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    '${fmtMoney(amount)}${cur.isEmpty ? '' : ' $cur'}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: statusColor(PaymentStatus.unpaid),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          Text(
            'التاريخ تقديري مبني على متوسط تأخير العميل في السداد',
            style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _docRow(
    BuildContext context,
    InvoiceDoc d, {
    required VoidCallback onOpen,
  }) {
    final scheme = Theme.of(context).colorScheme;
    IconData icon;
    Color color;
    switch (d.docType) {
      case DocType.invoice:
        icon = Icons.receipt_long_rounded;
        color = const Color(0xFF059669);
        break;
      case DocType.quotation:
        icon = Icons.request_quote_rounded;
        color = const Color(0xFF0EA5E9);
        break;
      case DocType.inventory:
        icon = Icons.inventory_2_rounded;
        color = const Color(0xFFB7791F);
        break;
      case DocType.creditNote:
        icon = Icons.undo_rounded;
        color = const Color(0xFFDC2626);
        break;
      case DocType.debitNote:
        icon = Icons.add_card_rounded;
        color = const Color(0xFF7C3AED);
        break;
    }
    return SoftCard(
      onTap: onOpen,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          IconBadge(icon: icon, color: color, size: 40),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${d.docType.label} ${d.docNumber}',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                Text(
                  '${fmtDate(d.dateIso)} • ${fmtQty(d.totalQuantity)} قطعة',
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              MoneyText(
                amount: d.grandTotal,
                currency: d.currency,
                fontSize: 13,
                color: scheme.primary,
              ),
              const SizedBox(height: 4),
              StatusBadge(status: d.paymentStatus, compact: true),
            ],
          ),
        ],
      ),
    );
  }
}
