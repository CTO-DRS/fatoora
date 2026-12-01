import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../database/db_helper.dart';
import '../models/catalog_item.dart';
import '../models/invoice.dart';
import '../models/invoice_item.dart';
import '../scanning/catalog_match_helper.dart';
import '../scanning/handwriting_parser.dart';
import '../scanning/image_crop_service.dart';
import '../scanning/local_ocr_provider.dart';
import '../scanning/ocr_parser.dart';
import 'image_crop_screen.dart';
import 'open_editor.dart';
import '../security/access_control.dart';
import '../security/access_gate.dart';

/// شاشة المسح الضوئي: فاتورة أو قائمة جرد مكتوبة بخط اليد.
///
/// التدفق: اختيار/التقاط صورة ← قراءة محلية على الجهاز (ML Kit عربي)
/// ← تحليل ونظافة ← شاشة مراجعة مع نسبة ثقة لكل حقل ← تصدير الأسطر
/// إلى المحرر بعد تأكيد المستخدم. لا شيء يُرسل للإنترنت أبداً.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key, required this.mode});

  /// 'invoice' لفاتورة أو 'inventory' لقائمة جرد يدوية.
  final String mode;

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  bool _busy = false;
  String? _imagePath;
  String _rawText = '';
  OcrInvoiceData? _invoiceData;
  InventoryParseResult? _inventoryData;
  List<CatalogItemRecord> _catalog = const [];
  String? _error;
  late final LocalMlkitOcrProvider _ocr = LocalMlkitOcrProvider();

  @override
  void initState() {
    super.initState();
    _loadCatalog();
  }

  Future<void> _loadCatalog() async {
    try {
      final items = await DbHelper.instance.getCatalogItems();
      if (mounted) setState(() => _catalog = items);
    } catch (_) {
      // الكتالوج اختياري في المسح.
    }
  }

  Future<void> _pick({required bool fromCamera}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final picker = ImagePicker();
      final x = fromCamera
          ? await picker.pickImage(source: ImageSource.camera, imageQuality: 85)
          : await picker.pickImage(
              source: ImageSource.gallery,
              imageQuality: 85,
            );
      if (x == null) {
        setState(() => _busy = false);
        return;
      }
      // خطوة القص: يختار المستخدم منطقة الفاتورة قبل القراءة لتحسين الدقة.
      // يمكنه تخطّي القص فنستخدم الصورة الأصلية كما هي.
      if (!mounted) {
        setState(() => _busy = false);
        return;
      }
      final rect = await Navigator.of(context).push<CropRect>(
        MaterialPageRoute(
          builder: (_) => ImageCropScreen(imagePath: x.path),
          fullscreenDialog: true,
        ),
      );
      String ocrPath = x.path;
      if (rect != null) {
        try {
          ocrPath = await cropImageFile(x.path, rect);
        } catch (_) {
          ocrPath = x.path;
        }
      }
      setState(() => _imagePath = ocrPath);
      final result = await _ocr.recognizePath(ocrPath, language: 'ar');
      if (!mounted) return;
      if (!result.ok) {
        setState(() {
          _error = result.error ?? 'تعذر قراءة الصورة';
          _busy = false;
        });
        return;
      }
      setState(() {
        _rawText = result.text;
        if (widget.mode == 'invoice') {
          _invoiceData = result.toInvoiceData();
        } else {
          _inventoryData = HandwritingInventoryParser.parse(result.text);
        }
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'خطأ في المسح: $e';
        _busy = false;
      });
    }
  }

  /// تحويل الأسطر المعتمدة إلى قائمة [اسم، كمية، سعر، وحدة، ثقة].
  List<List<Object?>> _reviewRows() {
    if (widget.mode == 'invoice' && _invoiceData != null) {
      return [
        for (final l in _invoiceData!.lines)
          if (!l.isEmpty)
            [l.model, l.quantity, l.price, l.unit, l.rowConfidence, l.suspect],
      ];
    }
    if (_inventoryData != null) {
      return [
        for (final r in _inventoryData!.rows)
          [r.name, r.quantity, r.price, r.unit, r.confidence, r.needsReview],
      ];
    }
    return const [];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PermissionGate(
      permission: AppPermission.createDocuments,
      title: 'المسح الضوئي',
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.mode == 'invoice'
                ? 'مسح فاتورة بالكاميرا'
                : 'قراءة قائمة جرد بخط اليد',
          ),
        ),
        body: _busy
            ? const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 16),
                    Text('جارٍ القراءة محلياً على الجهاز...'),
                  ],
                ),
              )
            : SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // بطاقة التقاط.
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: FilledButton.icon(
                                    onPressed: () => _pick(fromCamera: true),
                                    icon: const Icon(Icons.camera_alt_outlined),
                                    label: const Text('فتح الكاميرا'),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: () => _pick(fromCamera: false),
                                    icon: const Icon(Icons.photo_outlined),
                                    label: const Text('من المعرض'),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'يتم التعرف على النص على الجهاز مباشرة — '
                              'الصورة لا تُرسل لأي جهة خارجية.',
                              style: theme.textTheme.bodySmall,
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Card(
                        color: theme.colorScheme.errorContainer,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              Icon(
                                Icons.error_outline,
                                color: theme.colorScheme.error,
                              ),
                              const SizedBox(width: 8),
                              Expanded(child: Text(_error!)),
                            ],
                          ),
                        ),
                      ),
                    ],
                    if (_imagePath != null && _rawText.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text('النص المقروء:', style: theme.textTheme.titleMedium),
                      Card(
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          constraints: const BoxConstraints(maxHeight: 140),
                          child: SingleChildScrollView(
                            child: Text(
                              _rawText,
                              style: theme.textTheme.bodySmall,
                              textDirection: TextDirection.rtl,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _buildReview(context),
                    ],
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildReview(BuildContext context) {
    final theme = Theme.of(context);
    final rows = _reviewRows();
    final catalog = _catalog;
    if (rows.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text('لم تُستخرج أسطر — جرّب صورة أوضح'),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('المراجعة قبل الاستيراد:', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final row in rows) _rowTile(context, row, catalog),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => _import(context),
              icon: const Icon(Icons.download),
              label: Text('استيراد ${rows.length} سطر إلى المحرر'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _rowTile(
    BuildContext context,
    List<Object?> row,
    List<CatalogItemRecord> catalog,
  ) {
    final theme = Theme.of(context);
    final name = '${row[0]}';
    final qty = (row[1] as num?)?.toDouble();
    final price = (row[2] as num?)?.toDouble();
    final unit = '${row[3]}';
    final conf = (row[4] as num?)?.toDouble() ?? 0;
    final suspect = row[5] == true;
    final matches = CatalogMatchHelper.match(name, catalog: catalog);
    return ListTile(
      dense: true,
      leading: CircleAvatar(
        backgroundColor: suspect
            ? theme.colorScheme.errorContainer
            : theme.colorScheme.primaryContainer,
        child: Text('${(conf * 100).round()}%'),
      ),
      title: Text(name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'الكمية: ${qty == null ? 'غير مقروءة' : '$qty ${unit.isEmpty ? '' : unit}'}'
            ' — السعر: ${price == null ? 'غير مقروء' : price.toStringAsFixed(2)}',
          ),
          if (matches.isNotEmpty)
            Text(
              'مطابقة الكتالوج: ${matches.first.matchedName} '
              '(${(matches.first.score * 100).round()}%)',
              style: theme.textTheme.bodySmall,
            ),
          if (suspect)
            Text(
              'يحتاج مراجعة',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
        ],
      ),
      isThreeLine: true,
    );
  }

  Future<void> _import(BuildContext context) async {
    // تحويل الأسطر المراجعة إلى أسطر فاتورة حقيقية وفتح المحرر بها.
    final rows = _reviewRows();
    if (rows.isEmpty) return;
    final items = [
      for (final row in rows)
        InvoiceItem(
          id: InvoiceItem.newId(),
          type: '${row[0]}',
          quantity: (row[1] as num?)?.toDouble(),
          unitPrice: (row[2] as num?)?.toDouble(),
          unit: '${row[3]}',
        ),
    ];
    if (!context.mounted) return;
    await openEditor(
      context,
      type: widget.mode == 'inventory' ? DocType.inventory : DocType.invoice,
      clientName: _invoiceData?.clientName,
      presetDocNumber: _invoiceData?.invoiceNumber,
      presetDateIso: _invoiceData?.dateIso,
      presetVatRate: _invoiceData?.vatRate,
      presetDiscount: _invoiceData?.discount,
      presetItems: items,
      startAsDraft: true,
    );
  }
}
