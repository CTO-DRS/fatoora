part of '../reports_screen.dart';

// ورقة التقرير الذكي الشامل (v0.3.13): فئة الورقة المسؤولة
// عن توليد التقرير وعرضه ونسخه ومشاركته.

/// ورقة التقرير الذكي الشامل (v0.3.13): تولّد التقرير من المحركات
/// الأم نفسها وتعرضه أقساماً ملونة بالخطورة، مع نسخ ومشاركة النص
/// الكامل — عرض فقط، لا حفظ صامت أبداً.
class _SmartReportSheet extends StatelessWidget {
  const _SmartReportSheet({required this.docs});

  final List<InvoiceDoc> docs;

  /// لون الخطورة — نفس لوحة مركز التنبيهات دون استيراد دائري.
  static Color _severityColor(SmartReportSeverity s) {
    switch (s) {
      case SmartReportSeverity.critical:
        return const Color(0xFFDC2626);
      case SmartReportSeverity.warning:
        return const Color(0xFFD97706);
      case SmartReportSeverity.info:
        return const Color(0xFF2563EB);
      case SmartReportSeverity.ok:
        return const Color(0xFF16A34A);
    }
  }

  /// بطاقة قسم واحدة: ترويسة بعنوانه وخطورة محركه الأم وأسطره.
  Widget _sectionCard(BuildContext context, SmartReportSection s) {
    final scheme = Theme.of(context).colorScheme;
    final color = _severityColor(s.severity);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    s.title,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                Text(
                  s.severity.label,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (final line in s.lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '• ',
                      style: TextStyle(fontSize: 11, height: 1.5, color: color),
                    ),
                    Expanded(
                      child: Text(
                        line,
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  SmartReport _buildReport() {
    // المحرك الأم نفسه الذي تغذيه لوحة القيادة — لا إعادة حساب في
    // مسار ثانٍ، وكل قسم في التقرير مخرج محرك مختبر كما هو.
    final report = IntelligenceEngine.analyze(docs);
    final alerts = AlertCenterEngine.build(docs: docs);
    return SmartReportEngine.build(
      docs: docs,
      kpis: report.kpis,
      alerts: alerts,
      aging: report.aging,
      forecast: report.forecast,
      proactive: report.proactive,
      topClients: report.topClients,
      topItems: report.topItems,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final report = _buildReport();
    final text = report.toPlainText();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.85,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.auto_awesome_rounded,
                      size: 20,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'التقرير الذكي الشامل',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: _severityColor(report.worst)
                            .withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        report.noData
                            ? 'لا بيانات بعد'
                            : 'أسوأ خطورة: ${report.worst.label}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: _severityColor(report.worst),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      if (report.noData)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Text(
                            report.sections.first.lines.first,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        )
                      else
                        ...report.sections
                            .where((s) => !s.isEmpty)
                            .map((s) => _sectionCard(context, s)),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          // R5 (المرحلة 1): التقرير يحوي مبالغاً حساسة —
                          // تُنسخ عبر الحارس وتُمسح تلقائياً بعد المهلة.
                          await ClipboardGuard.instance.copySensitive(text);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'تم نسخ التقرير الكامل إلى الحافظة',
                                ),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        label: const Text('نسخ التقرير'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () async {
                          await SharePlus.instance.share(
                            ShareParams(
                              text: text,
                              title: 'التقرير الذكي الشامل',
                            ),
                          );
                        },
                        icon: const Icon(Icons.ios_share_rounded, size: 18),
                        label: const Text('مشاركة نصية'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // تصدير PDF (v0.3.14): نفس التقرير المعروض إلى ملف
                // بخط Amiri وهوية التطبيق — مسار المشاركة الأم نفسه
                // المستخدم في تقرير الذكاء، لا حفظ صامت أبداً.
                FilledButton.tonalIcon(
                  onPressed: () async {
                    final settings = context.read<SettingsProvider>();
                    final messenger = ScaffoldMessenger.of(context);
                    try {
                      final bytes = await SmartReportPdfService.buildReport(
                        report,
                        org: settings.org,
                        options: PdfTemplateOptions(
                          headerColorInt: settings.headerColor,
                          secondaryColorInt: settings.secondaryColor,
                          a4MarginMm: settings.a4MarginMm,
                          fontScale: settings.fontScale,
                          logoBytes: settings.logoBytes,
                        ),
                      );
                      try {
                        await Printing.sharePdf(
                          bytes: bytes,
                          filename: SmartReportPdfService.fileName(
                            report.generatedAt,
                          ),
                        );
                      } catch (_) {
                        try {
                          await Printing.layoutPdf(
                            onLayout: (_) async => bytes,
                          );
                        } catch (_) {
                          messenger.showSnackBar(
                            const SnackBar(
                              content: Text('تعذر فتح ملف التقرير'),
                            ),
                          );
                        }
                      }
                    } catch (_) {
                      messenger.showSnackBar(
                        const SnackBar(
                          content: Text('تعذر توليد ملف التقرير'),
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                  label: const Text('تصدير PDF'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
