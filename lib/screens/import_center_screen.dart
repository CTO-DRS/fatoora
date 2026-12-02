import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../intelligence/import_engine.dart';
import '../intelligence/invoice_import_engine.dart';
import '../intelligence/migration_presets.dart';
import '../intelligence/registry_engine.dart' show CatalogSummary;
import '../models/catalog_item.dart' show CatalogItemRecord;
import '../models/customer.dart' show CustomerRecord;
import '../models/invoice.dart' show DocType;
import '../models/invoice_item.dart';
import '../scanning/handwriting_parser.dart';
import '../scanning/local_ocr_provider.dart';
import '../scanning/pdf_text_extractor.dart';
import '../services/invoices_provider.dart';
import '../widgets/ui_kit.dart';
import '../security/access_control.dart';
import '../security/access_gate.dart';
import 'open_editor.dart';

/// النعناعي والتيل — هوية الألوان المعتمدة بلا ذهبي (مطابقة لمركز التصدير).
const Color _kMint = Color(0xFF12B886);
const Color _kTeal = Color(0xFF0F766E);

/// مركز الاستيراد الذكي: رفع ملفات بعدة صيغ (Excel xlsx، CSV/TSV،
/// JSON، PDF، صور) وقراءتها محلياً على الجهاز ثم استخراج الأصناف
/// والعملاء منها بتعيين أعمدة تلقائي عربي/إنجليزي مع كشف التكرارات.
///
/// لا يُرفع أي ملف للإنترنت — كل القراءة محلية تماماً.
class ImportCenterScreen extends StatefulWidget {
  const ImportCenterScreen({super.key});

  @override
  State<ImportCenterScreen> createState() => _ImportCenterScreenState();
}

class _ImportCenterScreenState extends State<ImportCenterScreen> {
  /// مراحل الشاشة.
  bool _busy = false;
  ImportAnalysis? _analysis;
  ImportTarget _target = ImportTarget.auto;
  bool _skipDuplicates = true;
  bool _updateExisting = true;
  String? _fileName;
  ImportPreparation? _prep;
  FileInvoiceExtraction? _invoice;
  String? _error;
  String _resultSummary = '';

  /// قالب الترحيل المختار (اختياري). null = المطابقة العامة فقط.
  String? _selectedPresetId;

  final LocalMlkitOcrProvider _ocr = LocalMlkitOcrProvider();

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  void _reset() {
    setState(() {
      _analysis = null;
      _prep = null;
      _invoice = null;
      _fileName = null;
      _error = null;
      _resultSummary = '';
      _busy = false;
    });
  }

  // ------------------------------------------------------------------
  // اختيار وتحليل الملفات.
  // ------------------------------------------------------------------

  Future<void> _pickTableFile() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['xlsx', 'csv', 'tsv', 'txt', 'json', 'pdf', 'docx'],
      );
      if (file == null || file.path == null) {
        setState(() => _busy = false);
        return;
      }
      final bytes = await File(file.path!).readAsBytes();
      final name = p.basename(file.path!);
      await _analyzeBytes(name, bytes);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'تعذر قراءة الملف: $e';
        _busy = false;
      });
    }
  }

  Future<void> _pickImage({required bool fromCamera}) async {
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
      final result = await _ocr.recognizePath(x.path, language: 'ar');
      if (!mounted) return;
      if (!result.ok) {
        setState(() {
          _error = result.error ?? 'تعذر قراءة الصورة';
          _busy = false;
        });
        return;
      }
      final table = _tableFromLines(result.text.split('\n'));
      setState(() {
        _fileName = p.basename(x.path);
        _analysis = ImportAnalysis(
          source: ImportSource.image,
          table: table,
          warning: table.rows.isEmpty
              ? 'لم تُستخرج أسطر من الصورة — جرّب صورة أوضح'
              : null,
          notes: ['تمت القراءة الضوئية على الجهاز دون إنترنت'],
        );
        _busy = false;
        _refreshPreparation();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'خطأ في القراءة: $e';
        _busy = false;
      });
    }
  }

  /// تحليل بايتات ملف (جدولي أو PDF) وتجهيز العرض.
  Future<void> _analyzeBytes(String name, List<int> rawBytes) async {
    final bytes = rawBytes is Uint8List
        ? rawBytes
        : Uint8List.fromList(rawBytes);
    final source = detectSource(name, bytes);
    if (source == ImportSource.pdf) {
      final extraction = PdfTextExtractor.extract(bytes);
      final table = _tableFromLines(extraction.lines);
      if (!mounted) return;
      setState(() {
        _fileName = name;
        _analysis = ImportAnalysis(
          source: ImportSource.pdf,
          table: table,
          warning: extraction.note,
          notes: [
            if (extraction.pageCount > 0) 'صفحات: ${extraction.pageCount}',
          ],
        );
        _busy = false;
        _refreshPreparation();
      });
      return;
    }
    final analysis = analyzeTableFile(name, bytes);
    if (!mounted) return;
    setState(() {
      _fileName = name;
      _analysis = analysis;
      _busy = false;
      _refreshPreparation();
    });
  }

  /// تحويل سطور نصية (PDF/OCR) إلى جدول أصناف عبر محلل السطور الذكي.
  ImportTable _tableFromLines(List<String> lines) {
    final text = lines.join('\n');
    final parsed = HandwritingInventoryParser.parse(text);
    if (parsed.rows.isNotEmpty) {
      return ImportTable(
        headers: const ['الصنف', 'الكمية', 'السعر', 'الوحدة'],
        rows: [
          for (final r in parsed.rows)
            [
              r.name,
              r.quantity == null ? '' : '${r.quantity}',
              r.price == null ? '' : '${r.price}',
              r.unit,
            ],
        ],
      )..headerDetected = true;
    }
    return ImportTable.fromLines(lines);
  }

  // ------------------------------------------------------------------
  // التحضير والاستيراد.
  // ------------------------------------------------------------------

  Set<String> _existingKeys(ImportTarget resolved) {
    final provider = context.read<InvoicesProvider>();
    return resolved == ImportTarget.customers
        ? existingCustomerKeys(provider.customerRecords)
        : existingItemKeys(
            [
              for (final s in provider.catalogSummaries) s.record,
            ].whereType<CatalogItemRecord>().toList(),
          );
  }

  void _refreshPreparation() {
    final analysis = _analysis;
    if (analysis == null || analysis.table.isEmpty) {
      _prep = null;
      _invoice = null;
      return;
    }
    // هدف الفاتورة الكاملة: استخراج رأس + أسطر بلا تعيين أعمدة كتالوج.
    if (_target == ImportTarget.invoice) {
      _prep = null;
      _invoice = extractInvoiceFromTable(analysis.table);
      return;
    }
    _invoice = null;
    var mapping = buildColumnMapping(analysis.table, _target);
    // تطبيق قالب الترحيل المختار كطبقة override صريحة — للأنظمة
    // المعروفة (دفترة...) الأسماء ثابتة فيُعتمد عليها بدل التخمين.
    final preset = _selectedPresetId == null
        ? null
        : findPresetById(_selectedPresetId!);
    if (preset != null) {
      mapping = ColumnMapping(
        fields: applyPresetToFields(
          tableHeaders: analysis.table.headers,
          existing: mapping.fields,
          preset: preset,
        ),
        hasHeader: mapping.hasHeader,
        nameIndex: mapping.nameIndex,
        confidence: mapping.confidence,
      );
    }
    final resolved = resolveTarget(_target, mapping);
    final prep = prepareImport(
      table: analysis.table,
      mapping: mapping,
      target: _target,
      options: ImportOptions(
        skipDuplicates: _skipDuplicates,
        updateExistingPrices: _updateExisting,
      ),
      existingKeys: _existingKeys(resolved),
    );
    _prep = prep;
  }

  bool _willImport(ValidatedRow row) =>
      row.isImportable && (row.duplicateOf.isEmpty || !_skipDuplicates);

  int get _importCount => _prep?.rows.where(_willImport).length ?? 0;

  Future<void> _importNow() async {
    final prep = _prep;
    if (prep == null) return;
    setState(() => _busy = true);
    final provider = context.read<InvoicesProvider>();
    var saved = 0;
    var skipped = 0;
    try {
      for (final row in prep.rows) {
        if (!_willImport(row)) {
          skipped++;
          continue;
        }
        if (prep.target == ImportTarget.customers) {
          final ok = await _saveCustomerSmart(provider, row);
          if (ok)
            saved++;
          else
            skipped++;
        } else {
          final ok = await _saveItemSmart(provider, row);
          if (ok)
            saved++;
          else
            skipped++;
        }
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _resultSummary =
            'استُوردت $saved بنجاح'
            '${skipped > 0 ? ' • تم تخطي $skipped' : ''}';
      });
      _toast(_resultSummary);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'خطأ أثناء الاستيراد: $e';
      });
    }
  }

  /// حفظ صنف مع دمج ذكي عند وجود الصنف (تحديث الأسعار إن اختير).
  Future<bool> _saveItemSmart(
    InvoicesProvider provider,
    ValidatedRow row,
  ) async {
    final rec = buildCatalogItem(row);
    final summaries = provider.catalogSummaries;
    final nameKey = normalizeArabic(rec.name);
    CatalogSummary? existing;
    for (final s in summaries) {
      if (normalizeArabic(s.name) == nameKey) {
        existing = s;
        break;
      }
    }
    final old = existing?.record;
    if (old != null) {
      if (!_updateExisting) return false;
      // دمج: قيم الملف أولوية، وتبقى قيم الكتالوج عند الفراغ.
      final merged = CatalogItemRecord(
        id: old.id,
        key: old.key,
        name: rec.name.isNotEmpty ? rec.name : old.name,
        code: rec.code.isNotEmpty ? rec.code : old.code,
        unit: rec.unit.isNotEmpty ? rec.unit : old.unit,
        defaultPrice: rec.defaultPrice ?? old.defaultPrice,
        note: old.note,
        minStock: old.minStock,
        leadDays: old.leadDays,
        packSize: old.packSize,
        lastCost: old.lastCost,
        avgCost: old.avgCost,
        barcode: old.barcode,
        saleUnit: old.saleUnit,
        purchaseUnit: old.purchaseUnit,
        wholesalePrice: old.wholesalePrice,
        createdAtIso: old.createdAtIso,
        updatedAtIso: old.updatedAtIso,
      );
      return provider.saveCatalogItem(merged);
    }
    return provider.saveCatalogItem(rec);
  }

  /// حفظ عميل مع دمج بيانات التواصل عند وجوده.
  Future<bool> _saveCustomerSmart(
    InvoicesProvider provider,
    ValidatedRow row,
  ) async {
    final rec = buildCustomer(row);
    final nameKey = normalizeArabic(rec.name);
    CustomerRecord? existing;
    for (final c in provider.customerRecords) {
      if (normalizeArabic(c.name) == nameKey) {
        existing = c;
        break;
      }
    }
    if (existing != null) {
      if (!_updateExisting) return false;
      final merged = CustomerRecord(
        id: existing.id,
        name: existing.name,
        phone: rec.phone.isNotEmpty ? rec.phone : existing.phone,
        address: rec.address.isNotEmpty ? rec.address : existing.address,
        note: existing.note,
        taxNumber: rec.taxNumber.isNotEmpty
            ? rec.taxNumber
            : existing.taxNumber,
        preferredCurrency: existing.preferredCurrency,
        creditDays: existing.creditDays,
        defaultVat: existing.defaultVat,
        createdAtIso: existing.createdAtIso,
        updatedAtIso: existing.updatedAtIso,
      );
      return provider.saveCustomer(merged);
    }
    return provider.saveCustomer(rec);
  }

  // ------------------------------------------------------------------
  // الواجهة.
  // ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PermissionGate(
      permission: AppPermission.manageCatalog,
      title: 'مركز الاستيراد الذكي',
      child: Scaffold(
        appBar: AppBar(
          title: const Text('مركز الاستيراد الذكي'),
          backgroundColor: scheme.surface,
          foregroundColor: scheme.onSurface,
          actions: [
            if (_analysis != null)
              IconButton(
                icon: const Icon(Icons.refresh_rounded),
                tooltip: 'ملف جديد',
                onPressed: _reset,
              ),
          ],
        ),
        body: _busy
            ? const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 14),
                    Text('جارٍ التحليل محلياً على الجهاز...'),
                  ],
                ),
              )
            : _analysis == null
            ? _buildPickView(context)
            : _buildReviewView(context),
      ),
    );
  }

  Widget _buildPickView(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SoftCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                IconBadge(
                  icon: Icons.upload_file_rounded,
                  color: const Color(0xFFD97706),
                  size: 56,
                ),
                const SizedBox(height: 12),
                Text(
                  'ارفع ملفك بأي صيغة — سيقرأه التطبيق محلياً',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 6),
                Text(
                  'يستخرج الأصناف والعملاء تلقائياً بتعيين أعمدة ذكي '
                  'عربي/إنجليزي، مع كشف التكرارات قبل الاستيراد.',
                  style: theme.textTheme.bodySmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _pickTableFile,
                  icon: const Icon(Icons.folder_open_rounded),
                  label: const Text('اختيار ملف (Excel / CSV / JSON / PDF)'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickImage(fromCamera: true),
                        icon: const Icon(Icons.camera_alt_outlined),
                        label: const Text('تصوير'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickImage(fromCamera: false),
                        icon: const Icon(Icons.photo_outlined),
                        label: const Text('صورة من المعرض'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionHeader(title: 'الصيغ المدعومة', icon: Icons.grid_view_rounded),
          const SizedBox(height: 8),
          _formatTile(
            context,
            icon: Icons.table_chart_rounded,
            color: const Color(0xFF16A34A),
            title: 'Excel (xlsx)',
            subtitle: 'قوائم الأصناف والعملاء — ترويسة عربية أو إنجليزية',
          ),
          _formatTile(
            context,
            icon: Icons.description_rounded,
            color: const Color(0xFF2563EB),
            title: 'CSV / TSV / TXT',
            subtitle: 'بكل الترميزات: UTF-8 و Windows-1256 (Excel العربي)',
          ),
          _formatTile(
            context,
            icon: Icons.code_rounded,
            color: const Color(0xFF7C3AED),
            title: 'JSON',
            subtitle: '[{"name":"..."}] أو {"items": [...]} أو نسخة احتياطية',
          ),
          _formatTile(
            context,
            icon: Icons.article_rounded,
            color: const Color(0xFF059669),
            title: 'Word (docx)',
            subtitle: 'جدول الأصناف/العملاء داخل المستند أو الفقرات النصية',
          ),
          _formatTile(
            context,
            icon: Icons.picture_as_pdf_rounded,
            color: const Color(0xFFDC2626),
            title: 'PDF نصي',
            subtitle: 'استخراج تقريبي للنص وأسطر الفاتورة محلياً',
          ),
          _formatTile(
            context,
            icon: Icons.document_scanner_rounded,
            color: const Color(0xFFD97706),
            title: 'صورة فاتورة أو جرد',
            subtitle: 'قراءة ضوئية عربية على الجهاز (OCR)',
          ),
          const SizedBox(height: 12),
          InfoBanner(
            message:
                'خصوصية كاملة: الملفات لا تُرفع لأي جهة — '
                'كل التحليل يتم داخل هاتفك.',
            icon: Icons.lock_outline_rounded,
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Card(
              color: theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Icon(Icons.error_outline, color: theme.colorScheme.error),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_error!)),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _formatTile(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SoftCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 19, color: color),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: scheme.onSurfaceVariant,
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

  Widget _buildReviewView(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final analysis = _analysis!;
    final prep = _prep;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // بطاقة الملف.
          SoftCard(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                IconBadge(
                  icon: Icons.description_rounded,
                  color: scheme.primary,
                  size: 44,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _fileName ?? 'ملف',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13.5,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${sourceLabel(analysis.source)} • '
                        '${analysis.table.rows.length} صف',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  tooltip: 'إلغاء',
                  onPressed: _reset,
                ),
              ],
            ),
          ),
          if (analysis.warning != null) ...[
            const SizedBox(height: 10),
            InfoBanner(
              message: analysis.warning!,
              icon: Icons.warning_amber_rounded,
              color: const Color(0xFFD97706),
            ),
          ],
          for (final n in analysis.notes) ...[
            const SizedBox(height: 10),
            InfoBanner(message: n),
          ],
          const SizedBox(height: 14),
          SectionHeader(title: 'وجهة الاستيراد', icon: Icons.flag_rounded),
          const SizedBox(height: 6),
          FilterPills<ImportTarget>(
            items: [
              (ImportTarget.auto, 'تلقائي', Icons.auto_fix_high_rounded),
              (ImportTarget.items, 'الأصناف', Icons.inventory_2_rounded),
              (ImportTarget.customers, 'العملاء', Icons.people_alt_rounded),
              (
                ImportTarget.invoice,
                'فاتورة كاملة',
                Icons.receipt_long_rounded,
              ),
            ],
            selected: _target,
            onSelect: (v) {
              setState(() {
                _target = v;
                _refreshPreparation();
              });
            },
          ),
          if (_target != ImportTarget.invoice) ...[
            const SizedBox(height: 14),
            _buildPresetSelector(context),
          ],
          const SizedBox(height: 14),
          if (_target == ImportTarget.invoice) ...[
            _buildInvoiceReviewCard(context),
            const SizedBox(height: 14),
            _buildInvoiceConfirmButton(context),
          ] else if (prep != null) ...[
            _buildMappingCard(context, prep),
            const SizedBox(height: 12),
            _buildOptionsCard(context),
            const SizedBox(height: 12),
            _buildRowsPreview(context, prep),
            const SizedBox(height: 14),
            _buildImportButton(context, prep),
          ] else ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'لم تُستخرج صفوف — تأكد أن الملف يحتوي جدول بيانات.',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// بطاقة اختيار قالب الترحيل من الأنظمة المعروفة (دفترة...).
  ///
  /// اختياري: إن اختار المستخدم قالباً يُطبَّق كطبقة override على
  /// تعيين الأعمدة — للأنظمة المعروفة الأسماء ثابتة فيُعتمد عليها.
  Widget _buildPresetSelector(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final available = kMigrationPresets
        .where((p) => p.supports(_target))
        .toList(growable: false);
    if (available.isEmpty) return const SizedBox.shrink();
    final selected = _selectedPresetId == null
        ? null
        : findPresetById(_selectedPresetId!);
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
                Icon(Icons.swap_horiz_rounded, color: _kMint, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'قالب الترحيل (اختياري)',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'إن كنت ترحّل من نظام محاسبي معروف، اختر قالباً ليُعين '
              'الأعمدة تلقائياً بدل التخمين.',
              style: TextStyle(
                fontSize: 11.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _presetChip(
                  context,
                  label: 'تلقائي',
                  selected: selected == null,
                  onTap: () {
                    setState(() {
                      _selectedPresetId = null;
                      _refreshPreparation();
                    });
                  },
                ),
                for (final p in available)
                  _presetChip(
                    context,
                    label: p.name,
                    selected: selected?.id == p.id,
                    onTap: () {
                      setState(() {
                        _selectedPresetId = p.id;
                        _refreshPreparation();
                      });
                    },
                  ),
              ],
            ),
            if (selected != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      selected.description,
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final c in selected.sampleColumns)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: _kTeal.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              c,
                              style: TextStyle(
                                fontSize: 10.5,
                                color: _kTeal,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _presetChip(
    BuildContext context, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: selected ? _kTeal : Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? _kTeal : _kMint.withValues(alpha: 0.4),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : _kTeal,
            ),
          ),
        ),
      ),
    );
  }

  /// بطاقة مراجعة الفاتورة المستخرجة من الملف.
  Widget _buildInvoiceReviewCard(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final inv = _invoice;

    // الرفض المبرر.
    if (inv == null || !inv.ok) {
      return Card(
        color: scheme.errorContainer.withValues(alpha: 0.35),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              IconBadge(
                icon: Icons.block_rounded,
                color: scheme.error,
                size: 40,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  inv?.rejection ?? 'لم يُستخرج جدول بعد — اختر ملفاً أولاً.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: scheme.onErrorContainer,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final d = inv.draft!;
    String headerRow(String label, String value) =>
        value.isEmpty ? '' : '$label: $value';
    final headers = [
      headerRow('العميل', d.clientName),
      headerRow('التاريخ', d.dateIso),
      headerRow('رقم الفاتورة', d.docNumber),
      headerRow('العملة', d.currency),
      if (d.vatRate != null) 'الضريبة: ${_fmtRate(d.vatRate!)}%',
      if (d.vatAmount != null) 'الضريبة: ${_fmtMoney(d.vatAmount!)}',
      if (d.discount > 0) 'الخصم: ${_fmtMoney(d.discount)}',
      'المجموع الفرعي: ${_fmtMoney(d.computedSubtotal)}',
      'الإجمالي المحسوب: ${_fmtMoney(d.computedTotal)}',
    ].where((s) => s.isNotEmpty).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SoftCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IconBadge(
                    icon: Icons.receipt_long_rounded,
                    color: scheme.primary,
                    size: 40,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'فاتورة مكتشفة في الملف',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5,
                          ),
                        ),
                        Text(
                          '${d.lines.length} سطر • ثقة الاستخراج '
                          '${(d.confidence * 100).round()}%',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const Divider(height: 18),
              for (final h in headers)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(h, style: const TextStyle(fontSize: 12.5)),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        for (final w in d.warnings) ...[
          InfoBanner(
            message: w,
            icon: Icons.warning_amber_rounded,
            color: const Color(0xFFD97706),
          ),
          const SizedBox(height: 8),
        ],
        for (final n in d.notes) ...[
          InfoBanner(message: n),
          const SizedBox(height: 8),
        ],
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                for (final l in d.lines)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            l.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ),
                        Text(
                          '${_fmtQty(l.quantity)} × '
                          '${l.unitPrice == null ? '—' : _fmtMoney(l.unitPrice!)}'
                          '${l.unit.isEmpty ? '' : ' ${l.unit}'} = '
                          '${_fmtMoney(l.effectiveTotal)}',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (d.lines.isEmpty)
                  const Text('لا أسطر', style: TextStyle(fontSize: 12)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  String _fmtRate(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  String _fmtMoney(double v) {
    final s = v.toStringAsFixed(2);
    return s.endsWith('.00') ? s.substring(0, s.length - 3) : s;
  }

  String _fmtQty(double? q) => q == null
      ? '—'
      : (q == q.roundToDouble() ? q.toStringAsFixed(0) : q.toString());

  /// زر تأكيد الفاتورة المستخرجة — فتح المحرر بمسودة محقونة.
  Widget _buildInvoiceConfirmButton(BuildContext context) {
    final inv = _invoice;
    final enabled = inv != null && inv.ok && inv.draft!.isValid;
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 14),
      ),
      onPressed: enabled ? _confirmInvoice : null,
      icon: const Icon(Icons.edit_note_rounded),
      label: const Text('فتح في المحرر كمسودة للمراجعة'),
    );
  }

  /// حقن المسودة في المحرر عبر نقطة التفتيش المركزية openEditor —
  /// نفس مسار المسح الضوئي، والمراجعة النهائية بيد المستخدم في المحرر.
  Future<void> _confirmInvoice() async {
    final d = _invoice?.draft;
    if (d == null || !d.isValid) return;
    await openEditor(
      context,
      type: DocType.invoice,
      clientName: d.clientName.isEmpty ? null : d.clientName,
      presetDateIso: d.dateIso.isEmpty ? null : d.dateIso,
      presetDocNumber: d.docNumber.isEmpty ? null : d.docNumber,
      presetCurrency: d.currency.isEmpty ? null : d.currency,
      presetVatRate: d.vatRate,
      presetDiscount: d.discount > 0 ? d.discount : null,
      presetItems: [
        for (final l in d.lines)
          InvoiceItem(
            id: InvoiceItem.newId(),
            type: l.name,
            quantity: l.quantity,
            unitPrice: l.unitPrice,
            unit: l.unit,
          ),
      ],
      startAsDraft: true,
    );
  }

  /// بطاقة تعيين الأعمدة المكتشفة.
  Widget _buildMappingCard(BuildContext context, ImportPreparation prep) {
    final theme = Theme.of(context);
    final mapping = prep.mapping;
    final chips = <Widget>[];
    for (var i = 0; i < mapping.fields.length; i++) {
      final f = mapping.fields[i];
      final header = i < _analysis!.table.headers.length
          ? _analysis!.table.headers[i]
          : 'عمود ${i + 1}';
      if (f == ImportField.none) continue;
      chips.add(
        Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            '$header ← ${fieldLabel(f)}',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.onSurface,
            ),
          ),
        ),
      );
    }
    final unmapped = mapping.fields.where((f) => f == ImportField.none).length;
    return SoftCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.rule_rounded,
                size: 18,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Text(
                'تعيين الأعمدة (تلقائي)',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              Text(
                'ثقة ${(mapping.confidence * 100).round()}%',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          chips.isEmpty
              ? Text(
                  'لم يُتعرف على ترويسة معروفة — سيُستخدم العمود النصي '
                  'كاسم والعمود العشري كسعر.',
                  style: theme.textTheme.bodySmall,
                )
              : Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [for (final c in chips) c],
                ),
          if (unmapped > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '$unmapped عمود غير مستخدم',
                style: TextStyle(
                  fontSize: 10,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildOptionsCard(BuildContext context) {
    return SoftCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      child: Column(
        children: [
          SwitchListTile(
            value: _skipDuplicates,
            onChanged: (v) {
              setState(() {
                _skipDuplicates = v;
                _refreshPreparation();
              });
            },
            title: const Text(
              'تخطي المكررات',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'السجلات الموجودة مسبقاً لن تُستورد مجدداً',
              style: TextStyle(fontSize: 10.5),
            ),
            dense: true,
          ),
          SwitchListTile(
            value: _updateExisting,
            onChanged: (v) {
              setState(() {
                _updateExisting = v;
                _refreshPreparation();
              });
            },
            title: const Text(
              'تحديث الموجود بالبيانات الجديدة',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'دمج الأسعار والأكواد الجديدة مع السجلات الحالية',
              style: TextStyle(fontSize: 10.5),
            ),
            dense: true,
          ),
        ],
      ),
    );
  }

  Widget _buildRowsPreview(BuildContext context, ImportPreparation prep) {
    final theme = Theme.of(context);
    final rows = prep.rows;
    final previewCount = rows.length < 30 ? rows.length : 30;
    return SoftCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.table_rows_rounded,
                size: 18,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Text(
                'معاينة الصفوف',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              Text(
                'جاهز ${_importCount} • مكرر ${prep.duplicateCount} '
                '• أخطاء ${prep.errorCount}',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (rows.isEmpty)
            Text('لا صفوف للعرض', style: theme.textTheme.bodySmall)
          else
            for (var i = 0; i < previewCount; i++) _rowTile(context, rows[i]),
          if (rows.length > previewCount)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '... و${rows.length - previewCount} صف آخر',
                style: TextStyle(
                  fontSize: 10.5,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _rowTile(BuildContext context, ValidatedRow row) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name =
        '${row.values[ImportField.name] ?? (row.cells.isEmpty ? '' : row.cells.first)}';
    final price = row.values[ImportField.price];
    final unit = row.values[ImportField.unit];
    IconData icon;
    Color color;
    switch (row.severity) {
      case RowSeverity.ok:
        icon = Icons.check_circle_rounded;
        color = const Color(0xFF16A34A);
        break;
      case RowSeverity.warning:
        icon = Icons.warning_amber_rounded;
        color = const Color(0xFFD97706);
        break;
      case RowSeverity.error:
        icon = Icons.cancel_rounded;
        color = scheme.error;
        break;
    }
    final details = <String>[
      if (price != null) 'سعر: $price',
      if (unit != null && '$unit'.isNotEmpty) 'وحدة: $unit',
      if (row.duplicateOf.isNotEmpty) row.duplicateOf,
    ];
    final issueText = row.issues.isEmpty
        ? null
        : row.issues.map((i) => i.message).join(' • ');
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, size: 20, color: color),
      title: Text(
        name,
        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (details.isNotEmpty)
            Text(
              details.join(' • '),
              style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          if (issueText != null)
            Text(
              issueText,
              style: TextStyle(
                fontSize: 10,
                color: row.severity == RowSeverity.error
                    ? scheme.error
                    : const Color(0xFFB45309),
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
    );
  }

  Widget _buildImportButton(BuildContext context, ImportPreparation prep) {
    final count = _importCount;
    return FilledButton.icon(
      onPressed: count == 0 ? null : _importNow,
      icon: const Icon(Icons.download_for_offline_rounded),
      label: Text(
        count == 0
            ? 'لا صفوف صالحة للاستيراد'
            : 'استيراد $count سجل إلى ${fieldLabelOfTarget(prep.target)}',
      ),
    );
  }

  String fieldLabelOfTarget(ImportTarget t) {
    switch (t) {
      case ImportTarget.items:
        return 'الأصناف';
      case ImportTarget.customers:
        return 'العملاء';
      case ImportTarget.invoice:
        return 'الفاتورة الكاملة';
      case ImportTarget.auto:
        return 'الوجهة الذاتية';
    }
  }
}
