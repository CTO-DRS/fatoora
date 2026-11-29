import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../models/invoice.dart';
import '../services/file_service.dart';
import '../services/pdf_service.dart';
import '../services/settings_provider.dart';

/// شاشة معاينة PDF داخل التطبيق — إصدار 2.1.
///
/// إصلاح جذري لمشكلة اختفاء المعاينة في المستندات متعددة الصفحات:
/// - لا نعتمد على ويدجت PdfPreview الجاهز (كان يرسم كل الصفحات دفعة
///   واحدة فتختفي أو تتجمد مع المستندات الطويلة)؛ بدلاً منه نبني
///   المعاينة صفحةً-بصفحة عبر Printing.raster بترقيم صفحات فعلي.
/// - التحميل كسول: تُرسم الصفحة المعروضة فقط وتُخزن مؤقتاً، مع ترحيل
///   من ذاكرة مؤقتة محدودة حتى لا تتضخم الذاكرة في مستندات 100+ صفحة.
/// - أزرار الانتقال (الأولى/السابقة/التالية/الأخيرة) وتكبير/تصغير
///   ومشاركة وحفظ وطباعة.
class PdfPreviewScreen extends StatefulWidget {
  const PdfPreviewScreen({super.key, required this.doc, this.org});

  final InvoiceDoc doc;

  /// بيانات المؤسسة للترويسة؛ إن تُركت فارغة تُقرأ من الإعدادات المحفوظة.
  final OrgInfo? org;

  @override
  State<PdfPreviewScreen> createState() => _PdfPreviewScreenState();
}

class _PdfPreviewScreenState extends State<PdfPreviewScreen> {
  Future<Uint8List>? _future;
  Uint8List? _bytes;

  // عدد الصفحات الفعلي وصفحة العرض الحالية.
  int _pageCount = 1;
  int _currentPage = 0;

  // ذاكرة مؤقتة لصور الصفحات (PNG) مع حد أقصى للمساحة.
  final Map<int, Uint8List> _pageCache = {};
  static const int _cacheLimit = 6;

  final PageController _pageController = PageController();

  @override
  void initState() {
    super.initState();
    _future = _build();
  }

  @override
  void dispose() {
    _pageController.dispose();
    _pageCache.clear();
    super.dispose();
  }

  /// بناء بايتات PDF وفق خيارات القالب المحفوظة.
  Future<Uint8List> _build() async {
    final s = context.read<SettingsProvider>();
    final org = widget.org ?? s.org;
    final options = _optionsFor(s);
    final bytes = await PdfService.buildPdf(
      widget.doc,
      org: org,
      options: options,
    );
    _bytes = bytes;
    _pageCount = PdfService.extractPageCount(bytes);
    _currentPage = _currentPage.clamp(0, _pageCount - 1);
    return bytes;
  }

  PdfTemplateOptions _optionsFor(SettingsProvider settings) =>
      PdfTemplateOptions(
        template: settings.pdfTemplate,
        paperSize: settings.pdfPaperSize,
        headerColorInt: settings.headerColor,
        secondaryColorInt: settings.secondaryColor,
        a4MarginMm: settings.a4MarginMm,
        thermalMarginMm: settings.thermalMarginMm,
        fontScale: settings.fontScale,
        logoBytes: settings.logoBytes,
        showUnitColumn: settings.showUnitColumn,
        showWholesaleColumns: settings.showWholesaleColumns,
        showNotesColumn: settings.showNotesColumn,
        showPaymentsTable: settings.showPaymentsTable,
      );

  void _regenerate() {
    setState(() {
      _bytes = null;
      _pageCache.clear();
      _pageCount = 1;
      _currentPage = 0;
      _future = _build();
    });
  }

  Future<void> _goTo(int page) async {
    final target = page.clamp(0, _pageCount - 1);
    if (target == _currentPage) return;
    setState(() => _currentPage = target);
    if (_pageController.hasClients) {
      await _pageController.animateToPage(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
  }

  /// رسم صفحة محددة كسولاً (مع ذاكرة مؤقتة محدودة).
  Future<Uint8List> _renderPage(int index) async {
    final cached = _pageCache[index];
    if (cached != null) return cached;
    final bytes = _bytes;
    if (bytes == null) {
      throw StateError('لم تُبنَ بايتات PDF بعد');
    }
    final rasters = await Printing.raster(bytes, pages: [index + 1]).toList();
    if (rasters.isEmpty) {
      throw StateError('تعذر رسم الصفحة ${index + 1}');
    }
    final png = await rasters.first.toPng();
    _pageCache[index] = png;
    // ترحيل الصفحات البعيدة عن النافذة الحالية.
    if (_pageCache.length > _cacheLimit) {
      final keys = _pageCache.keys.toList()
        ..sort(
          (a, b) =>
              (a - _currentPage).abs().compareTo((b - _currentPage).abs()),
        );
      while (_pageCache.length > _cacheLimit) {
        _pageCache.remove(keys.removeLast());
      }
    }
    return png;
  }

  Future<void> _share() async {
    final bytes = _bytes;
    if (bytes == null) return;
    try {
      await Printing.sharePdf(
        bytes: bytes,
        filename: PdfService.fileName(widget.doc),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('تعذر مشاركة الملف')));
    }
  }

  Future<void> _save() async {
    final bytes = _bytes;
    if (bytes == null) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final path = await FileService.savePdfBytes(
        bytes,
        PdfService.fileName(widget.doc),
      );
      messenger.showSnackBar(
        SnackBar(
          content: Text('تم حفظ الملف في: $path'),
          duration: const Duration(seconds: 5),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('تعذر حفظ الملف على الجهاز')),
      );
    }
  }

  Future<void> _print() async {
    final bytes = _bytes;
    if (bytes == null) return;
    try {
      final settings = context.read<SettingsProvider>();
      final org = widget.org ?? settings.org;
      final format = PdfService.pageFormatFor(
        settings.pdfPaperSize,
        doc: widget.doc,
        org: org,
        options: _optionsFor(settings),
      );
      await Printing.layoutPdf(format: format, onLayout: (_) async => bytes);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('تعذر فتح الطباعة')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text('معاينة ${widget.doc.docType.label} PDF'),
        actions: [
          IconButton(
            tooltip: 'طباعة',
            icon: const Icon(Icons.print_outlined),
            onPressed: _bytes == null ? null : _print,
          ),
        ],
      ),
      body: FutureBuilder<Uint8List>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('جارٍ إنشاء ملف الـ PDF...'),
                ],
              ),
            );
          }
          if (snap.hasError || snap.data == null) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.error_outline,
                    size: 40,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  const SizedBox(height: 12),
                  const Text('تعذر إنشاء الملف'),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: _regenerate,
                    icon: const Icon(Icons.refresh),
                    label: const Text('إعادة المحاولة'),
                  ),
                ],
              ),
            );
          }
          return _previewBody(context);
        },
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          decoration: BoxDecoration(
            color: scheme.surface,
            boxShadow: const [
              BoxShadow(
                color: Color(0x1F000000),
                blurRadius: 8,
                offset: Offset(0, -2),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // شريط التنقل بين الصفحات.
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _navBtn(
                    Icons.first_page,
                    'الصفحة الأولى',
                    () => _goTo(0),
                    _currentPage > 0,
                  ),
                  _navBtn(
                    Icons.chevron_right,
                    'الصفحة السابقة',
                    () => _goTo(_currentPage - 1),
                    _currentPage > 0,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Text(
                      'صفحة ${_currentPage + 1} من $_pageCount',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  _navBtn(
                    Icons.chevron_left,
                    'الصفحة التالية',
                    () => _goTo(_currentPage + 1),
                    _currentPage < _pageCount - 1,
                  ),
                  _navBtn(
                    Icons.last_page,
                    'الصفحة الأخيرة',
                    () => _goTo(_pageCount - 1),
                    _currentPage < _pageCount - 1,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // أزرار الحفظ والمشاركة.
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _bytes == null ? null : _save,
                      icon: const Icon(Icons.save_alt),
                      label: const Text('حفظ في الجهاز'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _bytes == null ? null : _share,
                      icon: const Icon(Icons.share),
                      label: const Text('مشاركة'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _navBtn(
    IconData icon,
    String tooltip,
    VoidCallback? onPressed,
    bool enabled,
  ) {
    return IconButton(
      tooltip: tooltip,
      icon: Icon(icon),
      onPressed: enabled ? onPressed : null,
      visualDensity: VisualDensity.compact,
    );
  }

  /// جسم المعاينة: صفحات قابلة للتصفح مع تكبير.
  Widget _previewBody(BuildContext context) {
    return PageView.builder(
      controller: _pageController,
      itemCount: _pageCount,
      onPageChanged: (i) {
        if (i != _currentPage) {
          setState(() => _currentPage = i);
        }
      },
      itemBuilder: (context, index) {
        return InteractiveViewer(
          maxScale: 4.0,
          minScale: 0.5,
          child: Center(
            child: FutureBuilder<Uint8List>(
              future: _renderPage(index),
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 12),
                      Text('جارٍ رسم الصفحة...'),
                    ],
                  );
                }
                if (snap.hasError || snap.data == null) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.broken_image_outlined, size: 40),
                      const SizedBox(height: 8),
                      Text('تعذر رسم الصفحة ${index + 1}'),
                    ],
                  );
                }
                return Image.memory(
                  snap.data!,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                );
              },
            ),
          ),
        );
      },
    );
  }
}
