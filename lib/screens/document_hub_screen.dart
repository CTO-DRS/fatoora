/// مركز المستندات: مسح أي مستند (فاتورة، إيصال، سند، عقد، هوية، صفحة عامة)،
/// قص وتنظيف تلقائي، قراءة (محلية أو ذكية بموافقة)، رمز ZATCA، ثم حفظ كملف PDF
/// أو إرفاق بسجل أو إنشاء سند صرف بعد المراجعة.
library;

import '../widgets/confirm_delete.dart';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../ai/ai_studio_service.dart';
import '../database/db_helper.dart';
import '../models/catalog_item.dart';
import '../scanning/barcode_service.dart';
import '../services/invoices_provider.dart';
import '../models/payment_voucher.dart';
import '../models/scan_record.dart';
import '../scanning/doc_image.dart';
import '../scanning/document_kind.dart';
import '../scanning/local_ocr_provider.dart';
import '../scanning/scan_pdf.dart';
import '../scanning/scan_to_purchase.dart';
import '../scanning/scanned_doc.dart';
import 'purchase_edit_screen.dart';
import '../scanning/zatca_qr.dart';
import '../services/file_service.dart';
import '../services/product_image_service.dart';
import '../services/settings_provider.dart';
import 'barcode_scan_page.dart';

class DocumentHubScreen extends StatefulWidget {
  const DocumentHubScreen({super.key, this.ai});

  /// للاختبارات: خدمة ذكاء بديلة.
  final AiStudioService? ai;

  @override
  State<DocumentHubScreen> createState() => _DocumentHubScreenState();
}

class _DocumentHubScreenState extends State<DocumentHubScreen> {
  final List<Uint8List> _pages = [];
  DocScanMode _mode = DocScanMode.color;
  DocKind _kind = DocKind.other;
  final _title = TextEditingController();
  final _vendor = TextEditingController();
  final _date = TextEditingController();
  final _invoiceNo = TextEditingController();
  final _vatNo = TextEditingController();
  final _total = TextEditingController();
  final _vat = TextEditingController();
  String _text = '';
  bool _busy = false;
  bool _cloudOk = false;
  String? _note;
  ZatcaQr? _zatca;
  List<ScanRecord> _saved = [];

  AiStudioService get _ai => widget.ai ?? AiStudioService();

  @override
  void initState() {
    super.initState();
    _loadSaved();
  }

  @override
  void dispose() {
    for (final c in [
      _title,
      _vendor,
      _date,
      _invoiceNo,
      _vatNo,
      _total,
      _vat,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadSaved() async {
    try {
      final s = await DbHelper.instance.getScans(limit: 50);
      if (mounted) setState(() => _saved = s);
    } catch (_) {}
  }

  Future<void> _capture(ImageSource src) async {
    if (_busy) return;
    final x = await ImagePicker().pickImage(source: src, imageQuality: 92);
    if (x == null) return;
    setState(() => _busy = true);
    final raw = await x.readAsBytes();
    final out = await compute(_prep, (raw, _mode.index));
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (out == null) {
        _note = 'تعذر قراءة الصورة، جرّب صورة أخرى.';
      } else {
        _pages.add(out);
        _note = null;
      }
    });
  }

  static Uint8List? _prep((Uint8List, int) a) =>
      DocImage.prepare(a.$1, mode: DocScanMode.values[a.$2]);

  Future<void> _reprocessMode(DocScanMode m) async {
    // تبديل الوضع يطبَّق على الصفحات القادمة؛ الحالية تبقى كما مسحت.
    setState(() => _mode = m);
  }

  Future<bool> _consent() async {
    if (_cloudOk) return true;
    final sensitive = _kind.isSensitive;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('القراءة الذكية'),
          content: Text(
            'ترسل صورة الصفحة إلى خادمك الخاص على Cloudflare لقراءتها بالعربية والإنجليزية، '
            'ولا تُخزَّن هناك.'
            '${sensitive ? '\n\nتنبيه: هذا مستند هوية. الأفضل عدم رفعه.' : ''}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('أوافق'),
            ),
          ],
        ),
      ),
    );
    _cloudOk = ok == true;
    return _cloudOk;
  }

  void _apply(ScannedDoc d) {
    _kind = d.kind == DocKind.other
        ? DocumentClassifier.classify(d.text)
        : d.kind;
    _text = d.text;
    if (d.title.isNotEmpty && _title.text.isEmpty) _title.text = d.title;
    _vendor.text = d.vendor;
    _date.text = d.dateIso;
    _invoiceNo.text = d.invoiceNumber;
    _vatNo.text = d.vatNumber;
    _total.text = d.total?.toString() ?? '';
    _vat.text = d.vat?.toString() ?? '';
  }

  Future<void> _smartRead() async {
    if (_pages.isEmpty || _busy) return;
    if (!await _consent()) return;
    if (!mounted) return;
    setState(() {
      _busy = true;
      _note = null;
    });
    final r = await _ai.scanDocument(_pages.first);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (r.ok) {
        var d = r.value!;
        if (_zatca != null) d = d.withZatca(_zatca!);
        _apply(d);
      } else {
        _note = r.messageAr;
      }
    });
  }

  Future<void> _localRead() async {
    if (_pages.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _note = null;
    });
    String? err;
    try {
      final dir = await getTemporaryDirectory();
      final f = File(
        '${dir.path}/scan_${DateTime.now().microsecondsSinceEpoch}.jpg',
      );
      await f.writeAsBytes(_pages.first);
      final res = await LocalMlkitOcrProvider().recognizePath(f.path);
      await f.delete().catchError((_) => f);
      if (res.ok) {
        _text = res.text;
        _kind = DocumentClassifier.classify(res.text);
      } else {
        err = res.error ?? 'لم يُعثر على نص.';
      }
    } catch (_) {
      err = 'تعذرت القراءة المحلية.';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _note =
          err ??
          'القراءة المحلية تقرأ الإنجليزية والأرقام جيداً. للعربية استخدم القراءة الذكية.';
    });
  }

  Future<void> _scanQr() async {
    final v = await Navigator.of(
      context,
    ).push<String>(MaterialPageRoute(builder: (_) => const BarcodeScanPage()));
    if (v == null || !mounted) return;
    final z = ZatcaQr.decode(v);
    setState(() {
      if (z == null) {
        _note = 'هذا الرمز ليس رمز فاتورة ضريبية سعودية.';
        return;
      }
      _zatca = z;
      _kind = DocKind.invoice;
      _vendor.text = z.seller;
      _vatNo.text = z.vatNumber;
      _date.text = z.dateIso;
      _total.text = z.total?.toString() ?? '';
      _vat.text = z.vat?.toString() ?? '';
      _note = z.vatNumberLooksValid && z.amountsConsistent
          ? 'تم قراءة رمز الفاتورة الضريبية ✓ (الرقم الضريبي والمبالغ متسقة).'
          : 'تم قراءة الرمز، لكن راجع الرقم الضريبي والمبالغ (غير متسقة).';
    });
  }

  /// مسح باركود صنف: يعرض الصنف المطابق، أو ينشئ صنفاً جديداً بالباركود بعد السؤال.
  Future<void> _scanItem() async {
    final code = await Navigator.of(
      context,
    ).push<String>(MaterialPageRoute(builder: (_) => const BarcodeScanPage()));
    if (code == null || !mounted) return;
    final inv = context.read<InvoicesProvider>();
    final cur = context.read<SettingsProvider>().defaultCurrency;
    final r = BarcodeService.lookup(code, inv.catalogRecords);
    if (r.found) {
      setState(() {
        _note =
            'الصنف: ${r.suggestedName}'
            '${r.suggestedPrice != null ? ' · ${r.suggestedPrice} $cur' : ''}'
            '${r.suggestedUnit.isNotEmpty ? ' · ${r.suggestedUnit}' : ''}';
      });
      return;
    }
    final name = TextEditingController();
    final price = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('باركود جديد'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('الرمز: ${BarcodeService.clean(code)}'),
              TextField(
                key: const Key('barcode_name'),
                controller: name,
                decoration: const InputDecoration(labelText: 'اسم الصنف'),
              ),
              TextField(
                key: const Key('barcode_price'),
                controller: price,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: 'السعر (اختياري)'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('أضف للأصناف'),
            ),
          ],
        ),
      ),
    );
    final n = name.text.trim();
    final pr = double.tryParse(price.text.trim());
    name.dispose();
    price.dispose();
    if (ok != true || n.isEmpty) return;
    final saved = await inv.saveCatalogItem(
      CatalogItemRecord(
        key: 't:${n.toLowerCase()}',
        name: n,
        barcode: BarcodeService.clean(code),
        defaultPrice: pr,
      ),
    );
    if (mounted) {
      setState(
        () => _note = saved ? 'أُضيف «$n» للأصناف بباركوده ✓' : 'تعذر الحفظ.',
      );
    }
  }

  double? _num(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '').replaceAll('٫', '.'));

  /// يفتح شاشة المشتريات بمسودة مملوءة من الحقول؛ المستخدم يراجع ويحفظ.
  Future<void> _makePurchase() async {
    final doc = ScanToPurchase.build(
      vendor: _vendor.text,
      dateIso: _date.text,
      invoiceNumber: _invoiceNo.text,
      total: _num(_total),
      vat: _num(_vat),
      currency: context.read<SettingsProvider>().defaultCurrency,
    );
    if (doc == null) {
      setState(() => _note = 'أدخل المورد أو الإجمالي أولاً.');
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => PurchaseEditScreen(existing: doc)),
    );
  }

  Map<String, Object?> _fields() => ScannedDoc(
    vendor: _vendor.text.trim(),
    dateIso: _date.text.trim(),
    invoiceNumber: _invoiceNo.text.trim(),
    vatNumber: _vatNo.text.trim(),
    total: _num(_total),
    vat: _num(_vat),
  ).fieldsMap();

  String get _autoTitle => _title.text.trim().isNotEmpty
      ? _title.text.trim()
      : '${_kind.label}${_vendor.text.trim().isNotEmpty ? ' ${_vendor.text.trim()}' : ''}';

  Future<ScanRecord?> _saveRecord({
    String linkedType = '',
    int? linkedId,
  }) async {
    if (_pages.isEmpty) return null;
    final names = <String>[];
    for (final p in _pages) {
      final n = await ProductImageService.saveBytes(p);
      if (n != null) names.add(n);
    }
    if (names.length != _pages.length) {
      setState(() => _note = 'تعذر حفظ صور المستند.');
      return null;
    }
    return DbHelper.instance.saveScan(
      ScanRecord(
        createdAtIso: DateTime.now().toIso8601String(),
        kind: _kind.apiName,
        title: _autoTitle,
        text: _text,
        fields: _fields(),
        pages: names,
        linkedType: linkedType,
        linkedId: linkedId,
      ),
    );
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final r = await _saveRecord();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (r != null) {
        _note = 'حُفظ المستند ✓ (${r.pages.length} صفحة).';
        _pages.clear();
      }
    });
    _loadSaved();
  }

  Future<void> _sharePdf({List<Uint8List>? pages, String? title}) async {
    final src = pages ?? _pages;
    if (src.isEmpty) return;
    setState(() => _busy = true);
    try {
      final pdf = await ScanPdf.build(src, title: title ?? _autoTitle);
      final path = await FileService.saveBytes(
        pdf,
        'scan_${DateTime.now().millisecondsSinceEpoch}.pdf',
        folder: 'Fatoora_Scans',
      );
      await SharePlus.instance.share(ShareParams(files: [XFile(path)]));
    } catch (_) {
      if (mounted) setState(() => _note = 'تعذر إنشاء ملف PDF.');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _makePaymentVoucher() async {
    final amount = _num(_total);
    final payee = _vendor.text.trim();
    if (amount == null || amount <= 0 || payee.isEmpty) {
      setState(() => _note = 'أدخل اسم المورد والمبلغ الإجمالي أولاً.');
      return;
    }
    final cur = context.read<SettingsProvider>().defaultCurrency;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إنشاء سند صرف؟'),
          content: Text(
            'إلى: $payee\nالمبلغ: $amount $cur'
            '${_invoiceNo.text.trim().isNotEmpty ? '\nالبيان: فاتورة ${_invoiceNo.text.trim()}' : ''}'
            '\n\nيُقيَّد في الحسابات ويُرفق المستند الممسوح به.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('أنشئ'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final db = DbHelper.instance;
      final d = DateTime.tryParse(_date.text.trim());
      final v = PaymentVoucher(
        number: await db.nextPaymentVoucherNumber(),
        dateIso: (d ?? DateTime.now()).toIso8601String().substring(0, 10),
        payeeName: payee,
        amount: amount,
        currency: cur,
        purpose: _invoiceNo.text.trim().isEmpty
            ? 'مستند ممسوح'
            : 'فاتورة ${_invoiceNo.text.trim()}',
      );
      final errs = v.validate();
      if (errs.isNotEmpty) {
        setState(() {
          _busy = false;
          _note = errs.first;
        });
        return;
      }
      final saved = await db.savePaymentVoucher(v);
      await _saveRecord(linkedType: 'payment_voucher', linkedId: saved.id);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _pages.clear();
        _note = 'تم ✓ سند الصرف ${saved.number} وأُرفق به المستند.';
      });
      _loadSaved();
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _note = 'تعذر إنشاء السند. لم يتغير شي.';
        });
      }
    }
  }

  Widget _field(String label, TextEditingController c, {bool number = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: c,
          keyboardType: number
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          decoration: InputDecoration(
            labelText: label,
            isDense: true,
            border: const OutlineInputBorder(),
          ),
        ),
      );

  Future<void> _openSaved(ScanRecord r) async {
    final pages = <Uint8List>[];
    for (final n in r.pages) {
      final f = await ProductImageService.resolveFile(n);
      if (f != null) pages.add(await f.readAsBytes());
    }
    if (!mounted) return;
    showModalBottomSheet<void>(
      context: context,
      builder: (c) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(r.title.isEmpty ? 'مستند' : r.title),
                subtitle: Text(
                  '${DocKindX.fromApi(r.kind).label} · ${r.pages.length} صفحة'
                  '${r.linkedType.isNotEmpty ? ' · مرتبط' : ''}',
                ),
              ),
              ListTile(
                leading: const Icon(Icons.picture_as_pdf_rounded),
                title: const Text('مشاركة كملف PDF'),
                onTap: () {
                  Navigator.pop(c);
                  _sharePdf(pages: pages, title: r.title);
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded),
                title: const Text('حذف'),
                onTap: () async {
                  Navigator.pop(c);
                  if (!await confirmDelete(
                    context,
                    title: 'حذف المستند الممسوح',
                    body: 'ستُحذف صفحاته نهائياً من الجهاز. هل تريد المتابعة؟',
                  )) {
                    return;
                  }
                  for (final n in r.pages) {
                    await ProductImageService.deleteIfPossible(n);
                  }
                  await DbHelper.instance.deleteScan(r.id!);
                  _loadSaved();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasPages = _pages.isNotEmpty;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('مسح المستندات')),
        body: ListView(
          key: const Key('doc_hub_list'),
          padding: const EdgeInsets.all(12),
          children: [
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    key: const Key('doc_camera'),
                    onPressed: _busy
                        ? null
                        : () => _capture(ImageSource.camera),
                    icon: const Icon(Icons.photo_camera_rounded),
                    label: const Text('تصوير'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('doc_gallery'),
                    onPressed: _busy
                        ? null
                        : () => _capture(ImageSource.gallery),
                    icon: const Icon(Icons.photo_library_rounded),
                    label: const Text('من المعرض'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                SegmentedButton<DocScanMode>(
                  segments: const [
                    ButtonSegment(
                      value: DocScanMode.color,
                      label: Text('ألوان'),
                    ),
                    ButtonSegment(
                      value: DocScanMode.gray,
                      label: Text('رمادي'),
                    ),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (s) => _reprocessMode(s.first),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                OutlinedButton.icon(
                  key: const Key('doc_item_barcode'),
                  onPressed: _busy ? null : _scanItem,
                  icon: const Icon(Icons.barcode_reader),
                  label: const Text('باركود صنف'),
                ),
                const SizedBox(width: 6),
                OutlinedButton.icon(
                  key: const Key('doc_qr'),
                  onPressed: _busy ? null : _scanQr,
                  icon: const Icon(Icons.qr_code_scanner_rounded),
                  label: const Text('رمز الفاتورة'),
                ),
              ],
            ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: LinearProgressIndicator(minHeight: 2),
              ),
            if (_note != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_note!, key: const Key('doc_note')),
              ),
            if (hasPages) ...[
              const SizedBox(height: 10),
              SizedBox(
                height: 150,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (var i = 0; i < _pages.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Stack(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.memory(_pages[i], height: 150),
                            ),
                            PositionedDirectional(
                              top: 2,
                              end: 2,
                              child: InkWell(
                                onTap: () => setState(() => _pages.removeAt(i)),
                                child: const CircleAvatar(
                                  radius: 12,
                                  child: Icon(Icons.close, size: 14),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      key: const Key('doc_smart'),
                      onPressed: _busy ? null : _smartRead,
                      icon: const Icon(Icons.auto_awesome_rounded),
                      label: const Text('قراءة ذكية'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('doc_local'),
                      onPressed: _busy ? null : _localRead,
                      icon: const Icon(Icons.offline_bolt_rounded),
                      label: const Text('قراءة محلية'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Text('النوع: '),
                  DropdownButton<DocKind>(
                    key: const Key('doc_kind'),
                    value: _kind,
                    items: [
                      for (final k in DocKind.values)
                        DropdownMenuItem(value: k, child: Text(k.label)),
                    ],
                    onChanged: (k) => setState(() => _kind = k ?? _kind),
                  ),
                ],
              ),
              _field('عنوان المستند', _title),
              if (_kind.isFinancial) ...[
                _field('المورد / البائع', _vendor),
                _field('التاريخ (YYYY-MM-DD)', _date),
                _field('رقم الفاتورة', _invoiceNo),
                _field('الرقم الضريبي', _vatNo),
                _field('الإجمالي', _total, number: true),
                _field('الضريبة', _vat, number: true),
              ],
              if (_text.isNotEmpty)
                ExpansionTile(
                  title: const Text('النص المقروء'),
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: SelectableText(_text),
                    ),
                  ],
                ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    key: const Key('doc_save'),
                    onPressed: _busy ? null : _save,
                    icon: const Icon(Icons.save_rounded),
                    label: const Text('حفظ في المستندات'),
                  ),
                  OutlinedButton.icon(
                    key: const Key('doc_pdf'),
                    onPressed: _busy ? null : () => _sharePdf(),
                    icon: const Icon(Icons.picture_as_pdf_rounded),
                    label: const Text('تصدير PDF'),
                  ),
                  if (_kind.isFinancial)
                    OutlinedButton.icon(
                      key: const Key('doc_purchase'),
                      onPressed: _busy ? null : _makePurchase,
                      icon: const Icon(Icons.shopping_cart_checkout_rounded),
                      label: const Text('إنشاء فاتورة مشتريات'),
                    ),
                  if (_kind.isFinancial)
                    OutlinedButton.icon(
                      key: const Key('doc_voucher'),
                      onPressed: _busy ? null : _makePaymentVoucher,
                      icon: const Icon(Icons.receipt_long_rounded),
                      label: const Text('إنشاء سند صرف'),
                    ),
                ],
              ),
            ],
            if (_saved.isNotEmpty) ...[
              const Divider(height: 28),
              const Text(
                'المستندات المحفوظة',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              for (final r in _saved)
                ListTile(
                  key: Key('doc_saved_${r.id}'),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.description_rounded),
                  title: Text(r.title.isEmpty ? 'مستند' : r.title),
                  subtitle: Text(
                    '${DocKindX.fromApi(r.kind).label} · ${r.pages.length} صفحة'
                    '${r.linkedType.isNotEmpty ? ' · مرتبط بسند' : ''}',
                  ),
                  onTap: () => _openSaved(r),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
