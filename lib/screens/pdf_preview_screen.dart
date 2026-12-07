import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../models/invoice.dart';
import 'customer_signature_sheet.dart';
import '../database/db_helper.dart';
import '../services/file_service.dart';
import '../services/payment_qr_pdf_service.dart';
import '../services/payment_qr_service.dart';
import '../services/pdf_image_share.dart';
import '../services/pdf_service.dart';
import '../services/signature_service.dart';
import 'voice_note_sheet.dart';
import '../voice/voice_note_engine.dart';
import '../utils/share_message.dart';
import '../services/settings_provider.dart';
import '../sharing/share_link_service.dart';
import '../sharing/share_links_screen.dart';
import 'package:share_plus/share_plus.dart';

/// شاشة معاينة PDF داخل التطبيق — إصدار 2.2.
///
/// إصلاح جذري لمشكلة "تعذر رسم الصفحة" على أندرويد:
/// حزمة printing (الإصدار 5.15.1) تفسّر قائمة pages بفهرسة تبدأ من
/// الصفر على كل المنصات (Android PdfRenderer.openPage، وiOS
/// page(at: pageNum + 1) يحوّل داخلياً، وWindows FPDF_LoadPage)؛
/// النسخة السابقة كانت تمرر [index + 1] فتفشل الصفحة الأخيرة دائماً،
/// وعلى مستند من صفحة واحدة يفشل الرسم كله (IndexOutOfBoundsException
/// غير الملتقطة في الكود الأصلي للحزمة تُغلق المجرّ دون صورة).
///
/// - الترقيم صفر-الأساس: pages: [index] مباشرة.
/// - احتياط آمن: إن أرجعت الحزمة قائمة فارغة نعيد الرسم للمستند كاملاً
///   (pages: null يعني كل الصفحات على كل المنصات) ونتقط الصفحة المطلوبة.
/// - الدقة (DPI) محسوبة من حجم الشاشة بدل الافتراضي 72 لتظهر المعاينة
///   حادة على الهواتف بدل ضبابية.
/// - التحميل الكسول: تُرسم الصفحة المعروضة فقط وتُخزن مؤقتاً، مع ترحيل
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

  // عدّاد لإجبار إعادة تنفيذ رسم الصفحة عند الضغط على إعادة المحاولة.
  int _pageRetryTick = 0;

  // عدد الصفحات الفعلي وصفحة العرض الحالية.
  int _pageCount = 1;
  int _currentPage = 0;

  // عرض الصفحة بالنقاط الـ PDF (72/inch) لحساب دقة الرسم المناسبة.
  double _pageWidthPts = 595.0;

  // ذاكرة مؤقتة لصور الصفحات (PNG) مع حد أقصى للمساحة.
  final Map<int, Uint8List> _pageCache = {};
  static const int _cacheLimit = 6;

  final PageController _pageController = PageController();

  @override
  void initState() {
    super.initState();
    // مرجع المستند المعروض — يُحدَّث بمسار توقيع جديد فقط بعد نجاح
    // الحفظ في القاعدة (ذات المرجع مع الشاشة المستدعية، والحفظ نجح).
    _doc = widget.doc;
    _future = _build();
  }

  /// المستند الفعلي المعروض (قد يتغير بمسار توقيع جديد أثناء الجلسة).
  late InvoiceDoc _doc;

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
    final bytes = await PdfService.buildPdf(_doc, org: org, options: options);
    _bytes = bytes;
    _pageCount = PdfService.extractPageCount(bytes);
    _currentPage = _currentPage.clamp(0, _pageCount - 1);
    // حفظ عرض الصفحة بالنقاط لحساب DPI في _renderPage.
    final format = PdfService.pageFormatFor(
      s.pdfPaperSize,
      doc: _doc,
      org: org,
      options: options,
    );
    if (format.width > 0) _pageWidthPts = format.width;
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

  /// إعادة رسم صفحة فشلت سابقاً (تُمسح من ذاكرة التخزين ويُعاد المستقبل).
  void _retryPage(int index) {
    setState(() {
      _pageCache.remove(index);
      // إجبار FutureBuilder على إعادة التنفيذ بمفتاح مستقبلي جديد.
      _pageRetryTick++;
    });
  }

  /// حساب دقة الرسم (DPI) المناسبة للشاشة الحالية.
  ///
  /// نحاكي منطق ويدجت PdfPreview في الحزمة نفسها: على الأجهزة الصغيرة
  /// نرفع الدقة الافتراضية لتظهر الحروف العربية حادة، مع سقف 240 DPI
  /// حتى لا تتضخم البت-ماب في الأجهزة الضعيفة أو الأجهزة اللوحية.
  /// تُستدعى دائماً قبل أول await في مسار الاستدعاء (استخدام context آمن
  /// أثناء البناء فقط).
  double _dpiForScreen() {
    final mq = MediaQuery.of(context);
    final dpr = mq.devicePixelRatio;
    final shortestPx = mq.size.shortestSide * dpr;
    final factor = shortestPx < 800 ? dpr * 2 : dpr;
    final targetPx = (mq.size.width - 16).clamp(240.0, 1400.0) * factor;
    final dpi = targetPx / _pageWidthPts * 72.0;
    return dpi.clamp(96.0, 240.0);
  }

  /// رسم المستند كاملاً (احتياط عند فشل الرسم المفرد).
  /// pages: null يعني كل الصفحات على كل المنصات — سلوك موثوق وموحد.
  /// الدقة تُخفض حتى لا تتضخم الذاكرة مع عدد الصفحات الكبير.
  Future<List<PdfRaster>> _rasterFullDoc(Uint8List bytes, double dpi) async {
    final capped = dpi.clamp(72.0, 144.0);
    return Printing.raster(bytes, dpi: capped).toList();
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

    // نلتقط DPI الآن (قبل أي await) — استخدام context لا يضمن صلاحيته
    // بعد التعليق إذا أُزيلت الويدجت.
    final dpi = _dpiForScreen();

    List<PdfRaster> rasters;
    try {
      // الترقيم صفر-الأساس: الحزمة تمرر القيمة كما هي إلى
      // PdfRenderer.openPage / FPDF_LoadPage / CGPDFDocument.page(at: +1).
      rasters = await Printing.raster(bytes, pages: [index], dpi: dpi).toList();
    } catch (_) {
      rasters = const <PdfRaster>[];
    }

    // احتياط آمن: إن أعادت الحزمة لا شيء (فشل داخلي صامت مثلًا)، نرسم
    // المستند كاملاً ونلتقط الصفحة المطلوبة — فقط للمستندات القصيرة
    // (<= 12 صفحة) حتى لا يتضخم استهلاك الذاكرة في المستندات الطويلة.
    // وإن لم تصل الصفحة المطلوبة في النتيجة نفشل صراحة بدل إظهار محتوى
    // الصفحة الخطأ — هذا مستند مالي.
    if (rasters.isEmpty && _pageCount <= 12) {
      final all = await _rasterFullDoc(bytes, dpi);
      if (all.length > index) {
        rasters = [all[index]];
      }
    }
    if (rasters.isEmpty) {
      throw StateError('تعذر رسم الصفحة ${index + 1}');
    }

    // خلفية بيضاء معتمة: الـPNG الخام شفاف ويظهر أسود في المعاينات والمشاركة.
    final png = PdfImageShare.frame(
      await rasters.first.toPng(),
      margin: 0,
      maxAspect: 100,
    );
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

  /// توقيع العميل: ورقة رسم بيدي، حفظ PNG بمسار نسبي، تحديث المستند
  /// في القاعدة، ثم إعادة توليد الملف بتوقيعه فوق سطر «توقيع المشتري».
  Future<void> _signCustomer() async {
    if (_doc.id == null) return;
    final bytes = await showCustomerSignatureSheet(
      context,
      customerName: _doc.clientName.isEmpty ? 'العميل' : _doc.clientName,
    );
    if (bytes == null || !mounted) return;
    try {
      final path = await SignatureService.savePng(bytes);
      final previous = _doc.customerSignature.trim();
      try {
        await DbHelper.instance.guardWrite(
          () => DbHelper.instance.saveInvoice(_doc..customerSignature = path),
        );
      } catch (_) {
        // فشل الحفظ: ملف PNG المكتوب صار يتيمًا — تنظيف فوري،
        // والذاكرة تبقى على المسار القديم المتوافق مع القاعدة.
        await SignatureService.deleteIfPossible(path);
        rethrow;
      }
      // الحفظ نجح: الذاكرة والقاعدة متوافقتان على المسار الجديد.
      _doc.customerSignature = path;
      // الصورة السابقة لا تلزم بعد استبدالها — تنظيف صامت.
      if (previous.isNotEmpty && previous != path) {
        await SignatureService.deleteIfPossible(previous);
      }
      if (!mounted) return;
      _regenerate();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('حُفظ توقيع العميل في الفاتورة')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر حفظ التوقيع — حاول مجدداً')),
      );
    }
  }

  Future<void> _share() async {
    final bytes = _bytes;
    if (bytes == null) return;
    try {
      await Printing.sharePdf(
        bytes: bytes,
        filename: PdfService.fileName(widget.doc),
        subject: '${widget.doc.docType.label} ${widget.doc.docNumber}',
        body: invoiceShareMessage(
          widget.doc,
          orgName: (widget.org ?? context.read<SettingsProvider>().org).name,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('تعذر مشاركة الملف')));
    }
  }

  /// مشاركة برابط آمن: تشفير على الجهاز، رفع النص المشفر، المفتاح في الرابط.
  Future<void> _shareSecureLink() async {
    final bytes = _bytes;
    if (bytes == null) return;
    final days = await showModalBottomSheet<int>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text('مشاركة برابط آمن'),
              subtitle: Text(
                'يُشفَّر الملف على جهازك والمفتاح داخل الرابط فقط. حتى الخادم لا يقرأ الفاتورة.',
              ),
            ),
            ListTile(
              leading: const Icon(Icons.timer_outlined),
              title: const Text('ينتهي بعد 7 أيام'),
              onTap: () => Navigator.pop(c, 7),
            ),
            ListTile(
              leading: const Icon(Icons.timer_outlined),
              title: const Text('ينتهي بعد 30 يوماً'),
              onTap: () => Navigator.pop(c, 30),
            ),
          ],
        ),
      ),
    );
    if (days == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final label = '${widget.doc.docType.label} ${widget.doc.docNumber}';
    final orgName = (widget.org ?? context.read<SettingsProvider>().org).name;
    messenger.showSnackBar(
      const SnackBar(content: Text('جارٍ إنشاء الرابط الآمن…')),
    );
    try {
      final rec = await ShareLinkService().createLink(
        pdf: bytes,
        label: label,
        days: days,
      );
      messenger.hideCurrentSnackBar();
      await SharePlus.instance.share(
        ShareParams(
          text: '$label${orgName.isEmpty ? '' : ' من $orgName'}\n${rec.url}',
          subject: label,
        ),
      );
    } on ShareLinkException catch (e) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        const SnackBar(content: Text('تعذر إنشاء الرابط الآمن')),
      );
    }
  }

  /// مشاركة رمز دفع QR (PDF صفحة واحدة) يسهّل على العميل إتمام السداد.
  Future<void> _sharePaymentQr() async {
    final doc = widget.doc;
    if (doc.docType != DocType.invoice && doc.docType != DocType.quotation) {
      return;
    }
    final org = widget.org ?? context.read<SettingsProvider>().org;
    try {
      final bytes = await PaymentQrPdfService.buildPaymentQrPdf(doc, org: org);
      final data = Uint8List.fromList(bytes);
      await Printing.sharePdf(
        bytes: data,
        filename: PaymentQrPdfService.fileName(doc),
        subject: 'رمز دفع ${doc.docNumber}',
        body: PaymentQrService.paymentShareMessage(doc, orgName: org.name),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('تعذر توليد رمز الدفع')));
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('تعذر فتح الطباعة')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text('معاينة ${widget.doc.docType.label} PDF'),
        actions: [
          if (widget.doc.docType == DocType.invoice && widget.doc.id != null)
            IconButton(
              tooltip: _doc.customerSignature.trim().isEmpty
                  ? 'توقيع العميل'
                  : 'إعادة توقيع العميل',
              icon: Icon(
                _doc.customerSignature.trim().isEmpty
                    ? Icons.draw_rounded
                    : Icons.draw_outlined,
              ),
              onPressed: _signCustomer,
            ),
          IconButton(
            tooltip: 'ملاحظات صوتية',
            icon: const Icon(Icons.graphic_eq_rounded),
            onPressed: () => showVoiceNotesSheet(
              context,
              refType: VoiceNoteRefType.invoice,
              refKey: _doc.docNumber,
              refTitle: '${_doc.docType.label} ${_doc.docNumber}',
            ),
          ),
          IconButton(
            tooltip: 'روابط المشاركة الآمنة',
            icon: const Icon(Icons.link_rounded),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const ShareLinksScreen()),
            ),
          ),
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
              // زر رمز الدفع (إضافة — لا تغيّر تصميم زرّي الحفظ والمشاركة).
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _bytes == null ? null : _sharePaymentQr,
                  icon: const Icon(Icons.qr_code_2_rounded),
                  label: const Text('مشاركة رمز دفع QR'),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _bytes == null ? null : _shareSecureLink,
                  icon: const Icon(Icons.lock_outline_rounded),
                  label: const Text('مشاركة برابط آمن'),
                ),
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
              // المفتاح يضم عدّاد الإعادة: تغيّره يعيد تنفيذ المستقبل
              // بدل أن يبقى FutureBuilder على النتيجة الفاشلة المخزنة.
              key: ValueKey('page-$index-$_pageRetryTick'),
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
                      const SizedBox(height: 4),
                      TextButton.icon(
                        onPressed: () => _retryPage(index),
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const Text('إعادة المحاولة'),
                      ),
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
