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

part 'import_center/picker_section.dart';
part 'import_center/mapping_section.dart';
part 'import_center/preview_section.dart';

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
        allowedExtensions: const [
          'xlsx',
          'csv',
          'tsv',
          'txt',
          'json',
          'pdf',
          'docx',
        ],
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

  /// غلاف استدعاء [setState] لاستخدامه من امتدادات بناء الواجهة
  /// في ملفات part (تجنّب invalid_use_of_protected_member).
  void _setState(VoidCallback fn) => setState(fn);
}
