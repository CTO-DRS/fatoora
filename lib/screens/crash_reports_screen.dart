/// شاشة تقرير الأعطال المحلي (البند 13 — إضافات).
///
/// تعرض سجلات الأعطال الملتقطة محلياً بترتيب الأحدث أولاً، مع عرض
/// تفاصيل كل عطل، ونسخ التقرير العربي الكامل إلى الحافظة، ومشاركته،
/// ومسح السجل. عرض وتشخيص فقط — لا تلمس أي بيانات تجارية، والألوان
/// النعناعي #12B886 والتيل #0F766E بلا ذهبي.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../diagnostics/crash_log_engine.dart';
import '../services/crash_log_service.dart';
import '../utils/app_meta.dart';

/// شاشة سجل الأعطال المحلي.
class CrashReportsScreen extends StatefulWidget {
  const CrashReportsScreen({super.key});

  @override
  State<CrashReportsScreen> createState() => _CrashReportsScreenState();
}

class _CrashReportsScreenState extends State<CrashReportsScreen> {
  static const Color mint = Color(0xFF12B886);
  static const Color teal = Color(0xFF0F766E);

  bool _loading = true;
  List<CrashEntry> _entries = const [];

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final entries = await CrashLogService.instance.load();
    if (!mounted) return;
    setState(() {
      _entries = entries;
      _loading = false;
    });
  }

  Future<void> _copyReport() async {
    final text = await CrashLogService.instance.reportText();
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('نُسخ التقرير الكامل إلى الحافظة')),
    );
  }

  Future<void> _shareReport() async {
    final text = await CrashLogService.instance.reportText();
    await Share.share(text, subject: 'تقرير أعطال تطبيق فاتورة');
  }

  Future<void> _clearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('مسح سجل الأعطال؟'),
        content: const Text(
          'سيُحذف كل السجل المحفوظ محلياً على هذا الجهاز — لا يمكن '
          'استعادته. البيانات التجارية لا تتأثر إطلاقاً.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: teal),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('مسح السجل'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await CrashLogService.instance.clear();
    await _reload();
  }

  Future<void> _showDetails(CrashEntry entry) async {
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(
          entry.title.isEmpty ? 'عطل غير موصوف' : entry.title,
          maxLines: 3,
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _detailRow('المصدر', entry.source.label),
                _detailRow('الوقت', entry.occurredAtIso),
                _detailRow(
                  'الإصدار',
                  entry.appVersion.isEmpty ? AppMeta.version : entry.appVersion,
                ),
                _detailRow(
                  'المتجر',
                  entry.storeId.isEmpty ? 'غير محدد' : entry.storeId,
                ),
                const SizedBox(height: 12),
                SelectableText(
                  entry.details.isEmpty ? 'بلا تفاصيل إضافية' : entry.details,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontFamily: 'monospace',
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(
                ClipboardData(
                  text: CrashLogEngine.buildReportText(
                    [entry],
                    appVersion: AppMeta.version,
                  ),
                ),
              );
              Navigator.of(dialogCtx).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('نُسخ سجل العطل إلى الحافظة')),
              );
            },
            child: const Text('نسخ هذا السجل'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 12.5,
                color: teal,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(value, style: const TextStyle(fontSize: 12.5)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('تقرير الأعطال المحلي'),
        actions: [
          IconButton(
            tooltip: 'نسخ التقرير الكامل',
            icon: const Icon(Icons.copy_all_rounded),
            onPressed: _loading ? null : _copyReport,
          ),
          IconButton(
            tooltip: 'مشاركة التقرير',
            icon: const Icon(Icons.share_rounded),
            onPressed: _loading ? null : _shareReport,
          ),
          IconButton(
            tooltip: 'مسح السجل',
            icon: const Icon(Icons.delete_sweep_rounded),
            onPressed: _loading || _entries.isEmpty ? null : _clearAll,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _entries.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.verified_rounded,
                    size: 64,
                    color: mint,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'لا توجد أعطال مسجلة',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Text(
                      'التطبيق يعمل بلا أعطال محفوظة. تُسجل الأعطال تلقائياً '
                      'على هذا الجهاز فقط — لا يُرسل شيء إلى أي جهة خارجية.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: _entries.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final entry = _entries[index];
                return Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: scheme.outlineVariant, width: 1),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _showDetails(entry),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: mint.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  '${index + 1}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: teal,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  entry.title.isEmpty
                                      ? 'عطل غير موصوف'
                                      : entry.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '${entry.source.label} • ${entry.occurredAtIso}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
      floatingActionButton: _loading || _entries.isEmpty
          ? null
          : FloatingActionButton.extended(
              heroTag: 'crash_copy_fab',
              backgroundColor: teal,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.copy_all_rounded),
              label: const Text('نسخ التقرير'),
              onPressed: _copyReport,
            ),
    );
  }
}
