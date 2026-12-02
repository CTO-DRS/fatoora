/// شاشة مركز التصدير الشامل (البند 13 — إضافات).
///
/// تصدير الأصناف والعملاء والمستندات بصيغ CSV (متوافق Excel مع
/// BOM وحماية CsvGuard) وJSON (دورة كاملة مع النماذج) — الحفظ في
/// مجلد Fatoora_Exports على الجهاز ثم مشاركة فورية. بيانات فقط،
/// بلا أي كتابة على الأعمال، بألوان النعناعي #12B886 والتيل
/// #0F766E فقط بلا ذهبي.
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../database/db_helper.dart';
import '../models/catalog_item.dart';
import '../models/customer.dart';
import '../services/export_center_service.dart';
import '../services/file_service.dart';
import '../services/invoices_provider.dart';

/// النعناعي والتيل — هوية الألوان المعتمدة بلا ذهبي.
const Color kExportMint = Color(0xFF12B886);
const Color kExportTeal = Color(0xFF0F766E);

/// شاشة مركز التصدير.
class ExportCenterScreen extends StatefulWidget {
  const ExportCenterScreen({super.key});

  @override
  State<ExportCenterScreen> createState() => _ExportCenterScreenState();
}

class _ExportCenterScreenState extends State<ExportCenterScreen> {
  bool _busy = false;
  List<CatalogItemRecord>? _catalog;
  List<CustomerRecord>? _customers;

  @override
  void initState() {
    super.initState();
    _loadRegistries();
  }

  Future<void> _loadRegistries() async {
    try {
      final db = DbHelper.instance;
      final catalog = await db.getCatalogItems();
      final customers = await db.getCustomers();
      if (!mounted) return;
      setState(() {
        _catalog = catalog;
        _customers = customers;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _catalog = const [];
        _customers = const [];
      });
    }
  }

  Future<void> _export(ExportKind kind, String format) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      // XLSX يُنتج بايتات مباشرة (ملف ثنائي) لا نصاً، لذا يُعامل بمسار
      // مستقل عن CSV/JSON النصية.
      Uint8List bytes;
      String mimeType;
      if (format == 'xlsx') {
        final xlsxBytes = _buildXlsxBytes(kind);
        if (xlsxBytes == null || xlsxBytes.isEmpty) {
          messenger.showSnackBar(
            SnackBar(content: Text('لا توجد بيانات ${kind.label} للتصدير')),
          );
          return;
        }
        bytes = xlsxBytes;
        mimeType =
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
      } else {
        final content = await _buildContent(kind, format);
        if (content == null || content.isEmpty) {
          messenger.showSnackBar(
            SnackBar(content: Text('لا توجد بيانات ${kind.label} للتصدير')),
          );
          return;
        }
        bytes = Uint8List.fromList(
          ExportCenterService.toBytes(content, format),
        );
        mimeType = format == 'csv' ? 'text/csv' : 'application/json';
      }
      final path = await FileService.saveBytes(
        bytes,
        ExportCenterService.fileName(kind, format, DateTime.now()),
        folder: 'Fatoora_Exports',
      );
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('حُفظ الملف في: $path')),
      );
      await Share.shareXFiles([
        XFile(path, mimeType: mimeType),
      ], subject: 'تصدير ${kind.label} — فاتورة');
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('تعذر التصدير — حاول مجدداً')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// بناء بايتات XLSX من المصادر الحية. يعيد null لو لا بيانات أو لو
  /// النوع لا يدعم XLSX (المستندات).
  Uint8List? _buildXlsxBytes(ExportKind kind) {
    switch (kind) {
      case ExportKind.catalog:
        final items = _catalog ?? const <CatalogItemRecord>[];
        if (items.isEmpty) return null;
        return ExportCenterService.catalogXlsx(items);
      case ExportKind.customers:
        final customers = _customers ?? const <CustomerRecord>[];
        if (customers.isEmpty) return null;
        return ExportCenterService.customersXlsx(customers);
      case ExportKind.documents:
        // المستندات لا تُصدَّر XLSX (بياناتها متداخلة لا تُسطَّح بأمان).
        return null;
    }
  }

  /// بناء محتوى التصدير من المصادر الحية.
  Future<String?> _buildContent(ExportKind kind, String format) async {
    switch (kind) {
      case ExportKind.catalog:
        final items = _catalog ?? const <CatalogItemRecord>[];
        if (items.isEmpty) return null;
        return format == 'csv'
            ? ExportCenterService.catalogCsv(items)
            : ExportCenterService.catalogJson(items);
      case ExportKind.customers:
        final customers = _customers ?? const <CustomerRecord>[];
        if (customers.isEmpty) return null;
        return format == 'csv'
            ? ExportCenterService.customersCsv(customers)
            : ExportCenterService.customersJson(customers);
      case ExportKind.documents:
        final docs = context.read<InvoicesProvider>().allInvoices;
        if (docs.isEmpty) return null;
        return ExportCenterService.documentsJson(docs);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final docs = context.watch<InvoicesProvider>().allInvoices;
    return Scaffold(
      appBar: AppBar(title: const Text('مركز التصدير الشامل')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'صدّر بياناتك بصيغ قياسية تفتح في Excel وأي نظام آخر — '
            'الملفات تُحفظ في مجلد Fatoora_Exports على جهازك وتُشارك '
            'فوراً، ولا يُرفع شيء إلى أي خدمة خارجية.',
            style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          _ExportCard(
            title: 'الأصناف (الكتالوج)',
            subtitle:
                'الاسم والكود والتصنيف ورقم الموديل والوحدات والأسعار '
                'والتكاليف والباركود وحد النقص',
            count: '${_catalog?.length ?? '…'} صنفاً',
            icon: Icons.inventory_2_rounded,
            busy: _busy,
            hasData: (_catalog?.isNotEmpty ?? false),
            onCsv: () => _export(ExportKind.catalog, 'csv'),
            onJson: () => _export(ExportKind.catalog, 'json'),
            onXlsx: () => _export(ExportKind.catalog, 'xlsx'),
          ),
          const SizedBox(height: 12),
          _ExportCard(
            title: 'العملاء',
            subtitle:
                'الاسم والهاتف والعنوان والرقم الضريبي وأيام السماح '
                'والضريبة الافتراضية',
            count: '${_customers?.length ?? '…'} عميلاً',
            icon: Icons.people_alt_rounded,
            busy: _busy,
            hasData: (_customers?.isNotEmpty ?? false),
            onCsv: () => _export(ExportKind.customers, 'csv'),
            onJson: () => _export(ExportKind.customers, 'json'),
            onXlsx: () => _export(ExportKind.customers, 'xlsx'),
          ),
          const SizedBox(height: 12),
          _ExportCard(
            title: 'المستندات',
            subtitle:
                'كل الفواتير والعروض والإشعارات وأصنافها ودفعاتها — '
                'JSON كامل قابل للمعالجة أو الأرشفة',
            count: '${docs.length} مستنداً',
            icon: Icons.receipt_long_rounded,
            busy: _busy,
            hasData: docs.isNotEmpty,
            onCsv: null,
            onJson: () => _export(ExportKind.documents, 'json'),
            onXlsx: null,
          ),
          const SizedBox(height: 16),
          Center(
            child: Text(
              'ملفات CSV تُحفظ بترميز UTF-8 مع BOM وتفتح في Excel مباشرة '
              'بالعربية السليمة، ومحمية من حقن الصيغ بـ CsvGuard. '
              'ملفات XLSX ملفات Excel حقيقية بخلايا عددية، تُقرأ أيضاً '
              'من مركز الاستيراد لدورة كاملة',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

/// بطاقة تصدير واحدة: العنوان والعدد وأزرار الصيغ (CSV/XLSX/JSON).
class _ExportCard extends StatelessWidget {
  const _ExportCard({
    required this.title,
    required this.subtitle,
    required this.count,
    required this.icon,
    required this.busy,
    required this.hasData,
    required this.onCsv,
    required this.onJson,
    this.onXlsx,
  });

  final String title;
  final String subtitle;
  final String count;
  final IconData icon;
  final bool busy;
  final bool hasData;
  final VoidCallback? onCsv;
  final VoidCallback? onJson;
  final VoidCallback? onXlsx;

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
                Icon(icon, color: kExportMint, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                ),
                Text(
                  count,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 11.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: kExportTeal,
                    ),
                    onPressed: busy || !hasData || onXlsx == null
                        ? null
                        : onXlsx,
                    icon: const Icon(Icons.grid_on_rounded, size: 18),
                    label: const Text('Excel (xlsx)'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: busy || !hasData || onCsv == null
                        ? null
                        : onCsv,
                    icon: const Icon(Icons.table_view_rounded, size: 18),
                    label: const Text('CSV'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: busy || !hasData || onJson == null
                        ? null
                        : onJson,
                    icon: const Icon(Icons.data_object_rounded, size: 18),
                    label: const Text('JSON'),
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
