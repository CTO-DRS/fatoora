part of '../reports_screen.dart';

/// أقسام تقرير ضريبة القيمة المضافة: بطاقة الضريبة وصفوفها
/// وتصدير التقرير CSV للمحاسب.
extension _ReportsVat on _ReportsScreenState {
  /// بطاقة تقرير ضريبة القيمة المضافة: صف لكل عملة + الإجماليات.
  Widget _vatReportCard(BuildContext context, VatReport report) {
    final scheme = Theme.of(context).colorScheme;
    const teal = Color(0xFF0F766E);
    const accent = Color(0xFF12B886);
    if (report.isEmpty) {
      return SoftCard(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Center(
            child: Text(
              'لا توجد حركات خاضعة للضريبة في هذه الفترة',
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
          ),
        ),
      );
    }
    return SoftCard(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.receipt_long_rounded, color: teal, size: 20),
                const SizedBox(width: 8),
                const Text(
                  'ضريبة المخرجات والمدخلات',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: teal.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    'الصافي المستحق: ${fmtMoney(report.totalPayable)}',
                    style: const TextStyle(
                      color: teal,
                      fontWeight: FontWeight.bold,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            for (final r in report.rows) ...[
              _vatRowLine(
                'صافي المبيعات',
                r.salesNet,
                r.currency,
                scheme.onSurface,
              ),
              _vatRowLine(
                'ضريبة المخرجات (+)',
                r.outputVat,
                r.currency,
                accent,
              ),
              _vatRowLine(
                'صافي المشتريات',
                r.purchasesNet,
                r.currency,
                scheme.onSurface,
              ),
              _vatRowLine(
                'ضريبة المدخلات (−)',
                r.inputVat,
                r.currency,
                scheme.onSurfaceVariant,
              ),
              const Divider(height: 14),
              _vatRowLine(
                'المستحق ${r.currency}',
                r.payable,
                r.currency,
                teal,
                bold: true,
              ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }

  Widget _vatRowLine(
    String label,
    double amount,
    String currency,
    Color color, {
    bool bold = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: bold ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ),
          Text(
            '${fmtMoney(amount)}${currency.isEmpty ? '' : ' $currency'}',
            style: TextStyle(
              fontSize: 13,
              color: color,
              fontWeight: bold ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _exportVatCsv() async {
    final messenger = ScaffoldMessenger.of(context);
    final docs = context.read<InvoicesProvider>().allInvoices;
    final purchases = context.read<InventoryProvider>().purchases;
    final report = VatReportEngine.build(
      invoices: docs,
      purchases: purchases,
      range: _vatRange,
    );
    if (report.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('لا توجد بيانات ضريبية لتصديرها')),
      );
      return;
    }
    try {
      final path = await exportVatReportCsv(report);
      messenger.showSnackBar(
        SnackBar(
          content: Text('تم حفظ تقرير الضريبة في: $path'),
          duration: const Duration(seconds: 4),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('تعذر تصدير تقرير الضريبة')),
      );
    }
  }
}
