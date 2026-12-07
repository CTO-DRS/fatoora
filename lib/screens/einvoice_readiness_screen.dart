/// شاشة جاهزية الفوترة الإلكترونية: ملخص وملاحظات المنشأة والمستندات.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/invoices_provider.dart';
import '../services/settings_provider.dart';
import '../widgets/ui_kit.dart';
import '../zatca/einvoice_readiness.dart';
import 'open_editor.dart';

class EInvoiceReadinessScreen extends StatelessWidget {
  const EInvoiceReadinessScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final rep = EInvoiceReadiness.check(
      context.watch<SettingsProvider>().org,
      context.watch<InvoicesProvider>().allInvoices,
    );
    final scheme = Theme.of(context).colorScheme;
    Widget issue(ReadinessIssue i) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            i.level == ReadinessLevel.error
                ? Icons.cancel_rounded
                : Icons.warning_amber_rounded,
            size: 16,
            color: i.level == ReadinessLevel.error
                ? scheme.error
                : Colors.orange.shade700,
          ),
          const SizedBox(width: 6),
          Expanded(child: Text(i.text, style: const TextStyle(fontSize: 12.5))),
        ],
      ),
    );
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('جاهزية الفوترة الإلكترونية')),
        body: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            SoftCard(
              key: const Key('readiness_summary'),
              child: Row(
                children: [
                  Icon(
                    rep.ready
                        ? Icons.verified_rounded
                        : Icons.report_problem_rounded,
                    size: 36,
                    color: rep.ready ? Colors.green : scheme.error,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      rep.ready
                          ? 'لا أخطاء تمنع الإصدار. ${rep.checked} مستند مفحوص، ${rep.stamped} مختوم، ${rep.reported} مُبلَّغ.'
                          : 'يوجد ما يلزم إصلاحه: ${rep.orgOk ? '' : 'بيانات المنشأة، '}${rep.errorDocs} مستند به أخطاء من ${rep.checked}. مختوم ${rep.stamped}، مُبلَّغ ${rep.reported}.',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            SoftCard(
              key: const Key('readiness_org'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'بيانات المنشأة',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  if (rep.orgIssues.isEmpty)
                    const Text('✔ مكتملة', style: TextStyle(fontSize: 12.5))
                  else
                    ...rep.orgIssues.map(issue),
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (rep.docs.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('لا ملاحظات على المستندات. 👌'),
              ),
            for (final d in rep.docs)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SoftCard(
                  onTap: () => openEditor(context, existing: d.doc),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${d.doc.docNumber}  ${d.doc.clientName}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      ...d.issues.map(issue),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 8),
            Text(
              'الفحص محلي ويغطي الأساسيات فقط؛ قبول الهيئة النهائي يعتمد على الشهادات والإبلاغ.',
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
