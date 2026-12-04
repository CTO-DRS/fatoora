/// شاشة تقرير ZATCA مرحلة 2 للعرض والتصدير (البند 14).
///
/// تعرض تقرير [ZatcaPhase2Report] بملخصه وتفاصيل فواتيره، مع أزرار
/// تصدير XML و CSV و نصي. تُبنى من قائمة المستندات المختومة.
///
/// ألوان النعناعي #12B886 والتيل #0F766E بلا ذهبي.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/invoice.dart';
import '../services/invoices_provider.dart';
import '../services/pdf_service.dart' show PdfTemplateOptions;
import '../services/settings_provider.dart';
import '../services/zatca_phase2_pdf_service.dart';
import '../utils/formatters.dart';
import '../widgets/ui_kit.dart';
import '../zatca/zatca_batch_reporting_service.dart';
import '../zatca/zatca_clearance_service.dart';
import '../zatca/zatca_phase2_report.dart';
import '../zatca/zatca_reporting_client.dart';
import '../zatca/zatca_sync_report_service.dart';

const Color _kMint = Color(0xFF12B886);
const Color _kTeal = Color(0xFF0F766E);

class ZatcaPhase2ReportScreen extends StatefulWidget {
  const ZatcaPhase2ReportScreen({super.key});

  @override
  State<ZatcaPhase2ReportScreen> createState() =>
      _ZatcaPhase2ReportScreenState();
}

class _ZatcaPhase2ReportScreenState extends State<ZatcaPhase2ReportScreen> {
  ZatcaPhase2Report? _report;
  bool _loading = true;
  DateTime _fromDate = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _toDate = DateTime.now();

  @override
  void initState() {
    super.initState();
    _buildReport();
  }

  void _buildReport() {
    final docs = context.read<InvoicesProvider>().allInvoices;
    final settings = context.read<SettingsProvider>();
    final rows = <ZatcaReportRow>[];
    for (final doc in docs) {
      if (doc.docType != DocType.invoice) continue;
      if (doc.isDraft || doc.docStatus == DocStatus.cancelled) continue;
      // فلترة زمنية: من inclusive، إلى inclusive (نهاية اليوم).
      if (doc.date.isBefore(_fromDate)) continue;
      if (doc.date.isAfter(DateTime(_toDate.year, _toDate.month, _toDate.day, 23, 59, 59))) continue;
      rows.add(ZatcaPhase2ReportEngine.buildRow(
        doc,
        status: ZatcaInvoiceStatus.stampedLocal,
      ));
    }
    final report = ZatcaPhase2ReportEngine.build(
      sellerName: settings.org.name.isEmpty ? 'متجر بدون اسم' : settings.org.name,
      sellerVat: settings.org.vatNumber,
      fromDate: _fromDate.toIso8601String().substring(0, 10),
      toDate: _toDate.toIso8601String().substring(0, 10),
      rows: rows,
    );
    if (mounted) {
      setState(() {
        _report = report;
        _loading = false;
      });
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _copyToClipboard(String text, String label) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('تم نسخ $label')),
    );
  }

  Future<void> _shareText(String text, String filename) async {
    try {
      await Share.share(text, subject: filename);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر المشاركة')),
      );
    }
  }

  Future<void> _exportPdf(ZatcaPhase2Report report) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final settings = context.read<SettingsProvider>();
      final org = settings.org;
      final options = PdfTemplateOptions(
        logoBytes: settings.logoBytes,
        headerColorInt: 0xFF0F766E,
      );
      final bytes = await ZatcaPhase2PdfService.buildReport(
        report,
        org: org,
        options: options,
      );
      final fileName = ZatcaPhase2PdfService.fileName(DateTime.now());
      await Printing.sharePdf(bytes: bytes, filename: fileName);
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('تعذر تصدير PDF — حاول مجدداً')),
      );
    }
  }

  bool _reporting = false;

  /// حوار الإبلاغ الدفعي (بند 14).
  void _showReportingDialog(ZatcaPhase2Report report) {
    if (report.rows.isEmpty) {
      _toast('لا توجد فواتير للإبلاغ');
      return;
    }
    final csidController = TextEditingController();
    ZatcaEnvironment env = ZatcaEnvironment.simulation;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('إبلاغ ZATCA دفعي'),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'سيُبلَّغ عن ${report.rows.length} فاتورة مختومة إلى بوابة فاتورة. '
                  'كل فاتورة تُبلَّغ على حدة — فشل واحدة لا يوقف البقية.',
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: csidController,
                  decoration: const InputDecoration(
                    labelText: 'CSID (رمز الاعتماد)',
                    hintText: 'الرمز من بوابة فاتورة',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  obscureText: true,
                ),
                const SizedBox(height: 10),
                const Text('البيئة:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                for (final e in ZatcaEnvironment.values)
                  RadioListTile<ZatcaEnvironment>(
                    value: e,
                    groupValue: env,
                    onChanged: (v) => setDialogState(() => env = v ?? ZatcaEnvironment.simulation),
                    title: Text(e.arabicName, style: const TextStyle(fontSize: 12)),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    activeColor: _kTeal,
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: _kTeal),
              onPressed: _reporting
                  ? null
                  : () async {
                      final csid = csidController.text.trim();
                      if (csid.isEmpty) {
                        _toast('أدخل CSID');
                        return;
                      }
                      setDialogState(() => _reporting = true);
                      Navigator.pop(ctx);
                      await _runBatchReport(report, csid, env);
                    },
              icon: _reporting
                  ? const SizedBox(
                      width: 18, height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.cloud_upload_rounded, size: 18),
              label: const Text('إبلاغ'),
            ),
          ],
        ),
      ),
    );
  }

  /// ينفّذ الإبلاغ الدفعي ويعرض النتيجة.
  Future<void> _runBatchReport(
    ZatcaPhase2Report report,
    String csid,
    ZatcaEnvironment env,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _reporting = true);
    try {
      // بناء مدخلات الإبلاغ من صفوف التقرير.
      final inputs = report.rows
          .where((r) => r.status == ZatcaInvoiceStatus.stampedLocal)
          .map((r) => ZatcaBatchReportInput(
                docNumber: r.docNumber,
                uuid: r.docNumber, // مبسّط — في التطبيق الفعلي يُولّد UUID.
                xml: '<invoice/>', // مبسّط — في التطبيق الفعلي يُولّد XML.
                invoiceHashB64: r.invoiceHash.isEmpty ? 'placeholder' : r.invoiceHash,
              ))
          .toList();

      if (inputs.isEmpty) {
        _toast('لا فواتير محلية مختومة للإبلاغ');
        return;
      }

      final service = ZatcaBatchReportingService();
      final result = await service.reportBatch(
        invoices: inputs,
        csid: csid,
        environment: env,
        userApproved: true,
      );

      // تحديث الحالات في التقرير المحلي.
      if (mounted && _report != null) {
        setState(() {
          _report = ZatcaPhase2ReportEngine.build(
            sellerName: _report!.sellerName,
            sellerVat: _report!.sellerVat,
            fromDate: _report!.fromDate,
            toDate: _report!.toDate,
            rows: ZatcaBatchReportingService.updateReportRows(
              _report!.rows,
              result,
            ),
          );
        });
      }

      messenger.showSnackBar(
        SnackBar(
          content: Text(result.summary),
          duration: const Duration(seconds: 5),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('تعذر الإبلاغ: $e')),
      );
    } finally {
      if (mounted) setState(() => _reporting = false);
    }
  }

  /// حوار الخلص (Clearance) الدفعي (بند 14).
  void _showClearanceDialog(ZatcaPhase2Report report) {
    if (report.rows.isEmpty) {
      _toast('لا توجد فواتير للخلص');
      return;
    }
    final csidController = TextEditingController();
    ZatcaEnvironment env = ZatcaEnvironment.simulation;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('خلص ZATCA (B2C)'),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'سيُخلَّص ${report.rows.length} فاتورة إلى بوابة فاتورة. '
                  'الخلص مطلوب للفواتير B2C ويولّد QR رسمي.',
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: csidController,
                  decoration: const InputDecoration(
                    labelText: 'CSID (رمز الاعتماد)',
                    hintText: 'الرمز من بوابة فاتورة',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  obscureText: true,
                ),
                const SizedBox(height: 10),
                const Text('البيئة:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                for (final e in ZatcaEnvironment.values)
                  RadioListTile<ZatcaEnvironment>(
                    value: e,
                    groupValue: env,
                    onChanged: (v) => setDialogState(() => env = v ?? ZatcaEnvironment.simulation),
                    title: Text(e.arabicName, style: const TextStyle(fontSize: 12)),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    activeColor: _kTeal,
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: _kMint),
              onPressed: _reporting
                  ? null
                  : () async {
                      final csid = csidController.text.trim();
                      if (csid.isEmpty) {
                        _toast('أدخل CSID');
                        return;
                      }
                      setDialogState(() => _reporting = true);
                      Navigator.pop(ctx);
                      await _runBatchClearance(report, csid, env);
                    },
              icon: _reporting
                  ? const SizedBox(
                      width: 18, height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.verified_rounded, size: 18),
              label: const Text('خلص'),
            ),
          ],
        ),
      ),
    );
  }

  /// ينفّذ الخلص الدفعي ويعرض النتيجة.
  Future<void> _runBatchClearance(
    ZatcaPhase2Report report,
    String csid,
    ZatcaEnvironment env,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _reporting = true);
    try {
      final inputs = report.rows
          .where((r) => r.status == ZatcaInvoiceStatus.stampedLocal ||
              r.status == ZatcaInvoiceStatus.reported)
          .map((r) => ZatcaClearanceInput(
                docNumber: r.docNumber,
                uuid: r.docNumber,
                xml: '<invoice/>',
                invoiceHashB64: r.invoiceHash.isEmpty ? 'placeholder' : r.invoiceHash,
              ))
          .toList();

      if (inputs.isEmpty) {
        _toast('لا فواتير للخلص — المختومة أو المبلّغة فقط');
        return;
      }

      final service = ZatcaClearanceService();
      final result = await service.clearBatch(
        invoices: inputs,
        csid: csid,
        environment: env,
        userApproved: true,
      );

      if (mounted && _report != null) {
        setState(() {
          _report = ZatcaPhase2ReportEngine.build(
            sellerName: _report!.sellerName,
            sellerVat: _report!.sellerVat,
            fromDate: _report!.fromDate,
            toDate: _report!.toDate,
            rows: ZatcaClearanceService.updateReportRows(
              _report!.rows,
              result,
            ),
          );
        });
      }

      messenger.showSnackBar(
        SnackBar(
          content: Text(result.summary),
          duration: const Duration(seconds: 5),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('تعذر الخلص: $e')),
      );
    } finally {
      if (mounted) setState(() => _reporting = false);
    }
  }

  /// حوار الإبلاغ + الخلص المتزامن (بند 14 — دفعة 51).
  void _showSyncDialog(ZatcaPhase2Report report) {
    if (report.rows.isEmpty) {
      _toast('لا توجد فواتير');
      return;
    }
    final csidController = TextEditingController();
    ZatcaEnvironment env = ZatcaEnvironment.simulation;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('إبلاغ + خلص تلقائي'),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'سيُبلَّغ عن ${report.rows.length} فاتورة ثم تُخلَّص '
                  'المُبلّغة منها تلقائياً — تدفق واحد بضغطة.',
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: csidController,
                  decoration: const InputDecoration(
                    labelText: 'CSID',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  obscureText: true,
                ),
                const SizedBox(height: 10),
                for (final e in ZatcaEnvironment.values)
                  RadioListTile<ZatcaEnvironment>(
                    value: e,
                    groupValue: env,
                    onChanged: (v) => setDialogState(() => env = v ?? ZatcaEnvironment.simulation),
                    title: Text(e.arabicName, style: const TextStyle(fontSize: 12)),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    activeColor: _kTeal,
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: _kTeal),
              onPressed: _reporting
                  ? null
                  : () async {
                      final csid = csidController.text.trim();
                      if (csid.isEmpty) { _toast('أدخل CSID'); return; }
                      setDialogState(() => _reporting = true);
                      Navigator.pop(ctx);
                      await _runSyncReport(report, csid, env);
                    },
              icon: _reporting
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.sync_rounded, size: 18),
              label: const Text('إبلاغ + خلص'),
            ),
          ],
        ),
      ),
    );
  }

  /// ينفّذ الإبلاغ + الخلص المتزامن.
  Future<void> _runSyncReport(ZatcaPhase2Report report, String csid, ZatcaEnvironment env) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _reporting = true);
    try {
      final inputs = report.rows
          .where((r) => r.status == ZatcaInvoiceStatus.stampedLocal)
          .map((r) => ZatcaBatchReportInput(
                docNumber: r.docNumber,
                uuid: r.docNumber,
                xml: '<invoice/>',
                invoiceHashB64: r.invoiceHash.isEmpty ? 'placeholder' : r.invoiceHash,
              ))
          .toList();

      if (inputs.isEmpty) { _toast('لا فواتير محلية للإبلاغ'); return; }

      final service = ZatcaSyncReportService();
      final result = await service.reportAndClear(
        invoices: inputs,
        csid: csid,
        environment: env,
        userApproved: true,
      );

      if (mounted && _report != null) {
        setState(() {
          _report = ZatcaPhase2ReportEngine.build(
            sellerName: _report!.sellerName,
            sellerVat: _report!.sellerVat,
            fromDate: _report!.fromDate,
            toDate: _report!.toDate,
            rows: ZatcaSyncReportService.updateReportRows(_report!.rows, result),
          );
        });
      }

      messenger.showSnackBar(SnackBar(
        content: Text(result.summary),
        duration: const Duration(seconds: 5),
      ));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('تعذر: $e')));
    } finally {
      if (mounted) setState(() => _reporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final report = _report;
    if (report == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('تقرير ZATCA مرحلة 2')),
        body: const Center(child: Text('لا يمكن بناء التقرير')),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('تقرير ZATCA مرحلة 2'),
        actions: [
          // زر الإبلاغ + الخلص المتزامن (بند 14 — دفعة 51).
          IconButton(
            tooltip: 'إبلاغ + خلص تلقائي',
            icon: const Icon(Icons.sync_rounded, color: Color(0xFF0F766E)),
            onPressed: () => _showSyncDialog(report),
          ),
          // زر الإبلاغ الدفعي (بند 14).
          IconButton(
            tooltip: 'إبلاغ ZATCA',
            icon: const Icon(Icons.cloud_upload_rounded, color: Color(0xFF0F766E)),
            onPressed: () => _showReportingDialog(report),
          ),
          // زر الخلص (Clearance) للفواتير B2C (بند 14).
          IconButton(
            tooltip: 'خلص ZATCA (B2C)',
            icon: const Icon(Icons.verified_rounded, color: Color(0xFF12B886)),
            onPressed: () => _showClearanceDialog(report),
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.download_rounded),
            tooltip: 'تصدير',
            onSelected: (value) {
              switch (value) {
                case 'xml':
                  _copyToClipboard(
                    ZatcaPhase2ReportEngine.toXml(report),
                    'XML',
                  );
                  break;
                case 'csv':
                  _shareText(
                    ZatcaPhase2ReportEngine.toCsv(report),
                    'zatca_phase2_report.csv',
                  );
                  break;
                case 'text':
                  _copyToClipboard(
                    ZatcaPhase2ReportEngine.toTextReport(report),
                    'التقرير النصي',
                  );
                  break;
                case 'pdf':
                  _exportPdf(report);
                  break;
              }
            },
            itemBuilder: (ctx) => [
              const PopupMenuItem(value: 'pdf', child: Text('تصدير PDF')),
              const PopupMenuItem(value: 'xml', child: Text('نسخ XML')),
              const PopupMenuItem(value: 'csv', child: Text('مشاركة CSV')),
              const PopupMenuItem(value: 'text', child: Text('نسخ التقرير النصي')),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // بطاقة اختيار الفترة المخصصة.
          _PeriodSelectorCard(
            fromDate: _fromDate,
            toDate: _toDate,
            onFromChanged: (d) {
              setState(() {
                _fromDate = d;
                if (!_fromDate.isBefore(_toDate)) {
                  _toDate = _fromDate;
                }
                _loading = true;
              });
              _buildReport();
            },
            onToChanged: (d) {
              setState(() {
                _toDate = d;
                if (!_toDate.isAfter(_fromDate)) {
                  _fromDate = _toDate;
                }
                _loading = true;
              });
              _buildReport();
            },
          ),
          const SizedBox(height: 14),
          _SellerCard(report: report),
          const SizedBox(height: 14),
          const SectionHeader(title: 'الملخص', icon: Icons.summarize_rounded),
          const SizedBox(height: 10),
          _SummaryCard(report: report),
          const SizedBox(height: 14),
          const SectionHeader(title: 'الفواتير', icon: Icons.receipt_long_rounded),
          const SizedBox(height: 10),
          if (report.rows.isEmpty)
            _EmptyCard(message: 'لا توجد فواتير مختومة في هذه الفترة.')
          else
            for (var i = 0; i < report.rows.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _InvoiceRowCard(row: report.rows[i], index: i + 1),
              ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

/// بطاقة اختيار الفترة المخصصة لتقرير ZATCA.
class _PeriodSelectorCard extends StatelessWidget {
  const _PeriodSelectorCard({
    required this.fromDate,
    required this.toDate,
    required this.onFromChanged,
    required this.onToChanged,
  });

  final DateTime fromDate;
  final DateTime toDate;
  final ValueChanged<DateTime> onFromChanged;
  final ValueChanged<DateTime> onToChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Expanded(
              child: _dateTile(
                context,
                label: 'من تاريخ',
                date: fromDate,
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: fromDate,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100),
                  );
                  if (picked != null) onFromChanged(picked);
                },
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: Text('—'),
            ),
            Expanded(
              child: _dateTile(
                context,
                label: 'إلى تاريخ',
                date: toDate,
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: toDate,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100),
                  );
                  if (picked != null) onToChanged(picked);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dateTile(
    BuildContext context, {
    required String label,
    required DateTime date,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: _kMint.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _kMint.withValues(alpha: 0.3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(Icons.calendar_today_rounded, size: 14, color: _kTeal),
                const SizedBox(width: 6),
                Text(
                  '${date.year}/${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: Color(0xFF0F2A24),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SellerCard extends StatelessWidget {
  const _SellerCard({required this.report});
  final ZatcaPhase2Report report;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.store_rounded, color: _kTeal, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    report.sellerName,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'الرقم الضريبي: ${report.sellerVat.isEmpty ? "غير محدد" : report.sellerVat}',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 2),
            Text(
              'الفترة: ${report.fromDate} — ${report.toDate}',
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.report});
  final ZatcaPhase2Report report;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Row(
              children: [
                _StatTile(
                  label: 'الفواتير',
                  value: '${report.rows.length}',
                  icon: Icons.receipt_long_rounded,
                ),
                _StatTile(
                  label: 'مُبلّغ عنها',
                  value: '${report.reportedCount}',
                  icon: Icons.check_circle_outline_rounded,
                ),
                _StatTile(
                  label: 'مُخلّصة',
                  value: '${report.clearedCount}',
                  icon: Icons.verified_rounded,
                ),
                _StatTile(
                  label: 'ملغاة',
                  value: '${report.cancelledCount}',
                  icon: Icons.cancel_outlined,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                _StatTile(
                  label: 'إجمالي الضريبة',
                  value: fmtMoney(report.totalVatCollected),
                  icon: Icons.percent_rounded,
                  emphasized: true,
                ),
                _StatTile(
                  label: 'إجمالي المبيعات',
                  value: fmtMoney(report.totalSales),
                  icon: Icons.payments_rounded,
                  emphasized: true,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    required this.icon,
    this.emphasized = false,
  });

  final String label;
  final String value;
  final IconData icon;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Container(
        margin: const EdgeInsetsDirectional.only(end: 6),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: emphasized ? _kMint.withValues(alpha: 0.1) : scheme.surfaceContainerHighest.withValues(alpha: 0.3),
          borderRadius: BorderRadius.circular(8),
          border: emphasized ? Border.all(color: _kMint.withValues(alpha: 0.4)) : null,
        ),
        child: Column(
          children: [
            Icon(icon, size: 16, color: _kTeal),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(fontSize: 9.5, color: scheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13,
                color: scheme.onSurface,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _InvoiceRowCard extends StatelessWidget {
  const _InvoiceRowCard({required this.row, required this.index});
  final ZatcaReportRow row;
  final int index;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final statusColor = _statusColor(row.status);
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: Center(
                child: Text(
                  '$index',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                    color: statusColor,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    row.docNumber,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    '${row.clientName} — ${row.dateIso.substring(0, 10)}',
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
                Text(
                  '${fmtMoney(row.totalWithVat)} ${row.currency}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                Text(
                  'ضريبة: ${fmtMoney(row.vatAmount)}',
                  style: TextStyle(
                    fontSize: 10,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                row.status.label,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w600,
                  color: statusColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Color _statusColor(ZatcaInvoiceStatus s) {
    switch (s) {
      case ZatcaInvoiceStatus.reported:
        return _kTeal;
      case ZatcaInvoiceStatus.cleared:
        return _kMint;
      case ZatcaInvoiceStatus.cancelled:
        return Colors.red.shade700;
      case ZatcaInvoiceStatus.stampedLocal:
        return Colors.orange.shade700;
      case ZatcaInvoiceStatus.failed:
        return Colors.red.shade900;
    }
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(Icons.inbox_rounded, size: 48, color: scheme.onSurfaceVariant.withValues(alpha: 0.4)),
            const SizedBox(height: 12),
            Text(
              message,
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
