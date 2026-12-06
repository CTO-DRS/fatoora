import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../intelligence/pos_shortcuts.dart';
import '../models/catalog_item.dart';
import '../models/invoice.dart';
import '../models/invoice_item.dart';
import '../models/payment.dart';
import '../database/db_helper.dart';
import '../commerce/coupon_engine.dart';
import '../security/access_control.dart';
import '../services/invoices_provider.dart';
import '../services/settings_provider.dart';
import '../services/store_write_guard.dart';
import '../utils/formatters.dart';
import '../scanning/barcode_service.dart';
import 'barcode_scan_page.dart';
import 'pdf_preview_screen.dart';

/// سطر في سلة الكاشير.
class PosCartLine {
  PosCartLine({
    required this.name,
    required this.price,
    this.code = '',
    this.unit = '',
  });
  final String name;
  final String code;
  final String unit;
  double price;
  double qty = 1;
  double get total => price * qty;
}

/// طريقة الدفع في الكاشير: نقد، شبكة، أو آجل (بلا دفعة).
enum PosPayMode { cash, card, credit }

/// منطق السلة النقي (قابل للاختبار دون واجهة).
class PosCart {
  final List<PosCartLine> lines = [];
  double discount = 0;
  double vatRate = 0;

  void add(String name, double price, {String code = '', String unit = ''}) {
    final i = lines.indexWhere(
      (l) => l.name == name && l.code == code && l.price == price,
    );
    if (i >= 0) {
      lines[i].qty += 1;
    } else {
      lines.add(PosCartLine(name: name, price: price, code: code, unit: unit));
    }
  }

  void changeQty(PosCartLine l, double delta) {
    l.qty += delta;
    if (l.qty <= 0) lines.remove(l);
  }

  double get subtotal => lines.fold(0.0, (s, l) => s + l.total);
  double get discountAmount => discount.clamp(0, subtotal).toDouble();
  double get net => subtotal - discountAmount;
  double get vat => net * vatRate.clamp(0, 100) / 100.0;
  double get grand => net + vat;
  bool get isEmpty => lines.isEmpty;

  /// يبني مستند فاتورة من السلة. الدفع الآجل = بلا دفعة.
  InvoiceDoc toDoc({
    required String currency,
    required PosPayMode mode,
    String client = '',
  }) {
    final now = nowIso();
    final doc = InvoiceDoc(
      docNumber: '',
      docType: DocType.invoice,
      dateIso: todayIso(),
      clientName: client.trim().isEmpty ? 'عميل نقدي' : client.trim(),
      currency: currency,
      discount: discountAmount,
      vatRate: vatRate,
      createdAtIso: now,
      updatedAtIso: now,
    );
    for (final l in lines) {
      doc.items.add(
        InvoiceItem(
          id: InvoiceItem.newId(),
          code: l.code,
          type: l.name,
          unit: l.unit,
          quantity: l.qty,
          unitPrice: l.price,
        ),
      );
    }
    if (mode != PosPayMode.credit) {
      doc.payments.add(
        PaymentRecord(
          amount: grand,
          dateIso: now,
          method: mode == PosPayMode.cash
              ? PaymentMethod.cash
              : PaymentMethod.card,
          note: 'كاشير سريع',
        ),
      );
      doc.paidAmount = grand;
    }
    return doc;
  }
}

/// وضع الكاشير السريع: شبكة أصناف بلمسة، سلة، دفع، وفاتورة فورية.
class PosScreen extends StatefulWidget {
  const PosScreen({super.key});

  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> {
  final PosCart _cart = PosCart();
  final TextEditingController _search = TextEditingController();
  final TextEditingController _client = TextEditingController();
  final TextEditingController _coupon = TextEditingController();
  final FocusNode _clientFocus = FocusNode();
  final FocusNode _searchFocus = FocusNode();
  final FocusNode _cartFocus = FocusNode();
  String _q = '';
  bool _busy = false;
  String _couponHint = '';

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKey);
    _search.dispose();
    _client.dispose();
    _coupon.dispose();
    _clientFocus.dispose();
    _searchFocus.dispose();
    _cartFocus.dispose();
    super.dispose();
  }

  /// معالج اختصارات لوحة المفاتيح — يُستدعى من HardwareKeyboard.
  /// يعود true إن استهلك المفتاح، false ليمرّ للمعالج التالي.
  bool _handleKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    final intent = resolveShortcut(event.logicalKey);
    if (intent == null) return false;
    // تنفيذ الإجراء على الـ main thread بأمان.
    WidgetsBinding.instance.addPostFrameCallback((_) => _runShortcut(intent));
    return true;
  }

  void _runShortcut(PosShortcutIntent intent) {
    if (!mounted) return;
    switch (intent) {
      case PosShortcutIntent.clearSearch:
        _search.clear();
        setState(() => _q = '');
        _searchFocus.requestFocus();
        break;
      case PosShortcutIntent.scanBarcode:
        _scan();
        break;
      case PosShortcutIntent.customItem:
        _customItem();
        break;
      case PosShortcutIntent.focusClient:
        _clientFocus.requestFocus();
        break;
      case PosShortcutIntent.checkoutCash:
        if (!_cart.isEmpty && !_busy) _checkout(PosPayMode.cash);
        break;
      case PosShortcutIntent.checkoutCard:
        if (!_cart.isEmpty && !_busy) _checkout(PosPayMode.card);
        break;
      case PosShortcutIntent.checkoutCredit:
        if (!_cart.isEmpty && !_busy) _checkout(PosPayMode.credit);
        break;
      case PosShortcutIntent.clearCart:
        _clearCart();
        break;
    }
  }

  /// إفراغ السلة مع تأكيد إن لم تكن فارغة.
  void _clearCart() {
    if (_cart.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إفراغ السلة؟'),
        content: const Text('سيُحذف كل ما في السلة. هل أنت متأكد؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('إفراغ'),
          ),
        ],
      ),
    ).then((ok) {
      if (ok == true) {
        setState(() {
          _cart.lines.clear();
          _cart.discount = 0;
          _cart.vatRate = 0;
        });
        _client.clear();
        _coupon.clear();
        _couponHint = '';
        messenger.showSnackBar(const SnackBar(content: Text('أُفرغت السلة')));
      }
    });
  }

  /// حوار مساعدة اختصارات لوحة المفاتيح.
  void _showShortcutsHelp() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: const [
            Icon(Icons.keyboard_rounded, size: 22),
            SizedBox(width: 8),
            Text('اختصارات الكاشير'),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: kShortcutDescriptions.length,
            itemBuilder: (ctx, i) {
              final d = kShortcutDescriptions[i];
              return ListTile(
                leading: Container(
                  width: 42,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFF12B886).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: const Color(0xFF0F766E).withValues(alpha: 0.3),
                    ),
                  ),
                  child: Text(
                    d.keyLabel,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                      color: Color(0xFF0F766E),
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
                title: Text(
                  d.label,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                subtitle: Text(
                  d.description,
                  style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                  ),
                ),
                dense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 2),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('حسناً'),
          ),
        ],
      ),
    );
  }

  Future<void> _checkout(PosPayMode mode) async {
    if (_cart.isEmpty || _busy) return;
    final session = context.read<AccessSession>();
    if (!session.can(AppPermission.createDocuments)) {
      _toast('لا تملك صلاحية إنشاء الفواتير');
      return;
    }
    final settings = context.read<SettingsProvider>();
    final provider = context.read<InvoicesProvider>();
    final nav = Navigator.of(context);
    setState(() => _busy = true);
    try {
      // 1) التحقق من الكوبون بلا استهلاك (لا نزيد used_count قبل الحفظ).
      final couponCode = _coupon.text.trim();
      ({double discount, Coupon coupon})? couponApplied;
      if (couponCode.isNotEmpty) {
        couponApplied = await DbHelper.instance.validateCoupon(
          couponCode,
          _cart.subtotal,
        );
        if (couponApplied == null) {
          _toast('الكوبون «$couponCode» غير صالح أو منتهي');
          return;
        }
        _cart.discount = _cart.discount + couponApplied.discount;
      }
      // 2) حفظ الفاتورة أولاً.
      final doc = _cart.toDoc(
        currency: settings.defaultCurrency,
        mode: mode,
        client: _client.text,
      );
      final id = await guardSaveInvoice(doc);
      doc.id = id;
      // 3) استهلاك الكوبون بعد نجاح الحفظ (لا نستهلك قبل الحفظ). إن فشل
      //    الاستهلاك (تغيّرت صلاحية الكوبون أثناء الحفظ) نترك الخصم في
      //    الفاتورة دون استهلاك — مسار آمن.
      if (couponApplied != null) {
        final consumed = await DbHelper.instance.consumeCoupon(couponCode);
        if (!consumed && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'لم يُستهلك الكوبون (تغيّرت صلاحيته) — الخصم باقٍ في الفاتورة',
              ),
            ),
          );
        }
      }
      // 4) كسب نقاط الولاء من الفاتورة المدفوعة وفق سياسة المتجر.
      if (settings.loyaltyEnabled && doc.clientName.trim().isNotEmpty) {
        await DbHelper.instance.earnLoyaltyFromInvoice(
          doc,
          policy: settings.loyaltyPolicy(),
        );
      }
      // R6 (المرحلة 1): تحديث الفاتورة المحفوظة فقط بدل التحميل الكامل.
      await provider.refreshInvoice(doc.id);
      if (!mounted) return;
      setState(() {
        _cart.lines.clear();
        _cart.discount = 0;
        _client.clear();
        _coupon.clear();
        _couponHint = '';
      });
      await nav.push(
        MaterialPageRoute(
          builder: (_) => PdfPreviewScreen(doc: doc, org: settings.org),
        ),
      );
    } catch (e) {
      _toast('تعذر حفظ الفاتورة');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  /// يضيف صنفاً من باركود/كود: يعيد true إن وُجد في الكتالوج.
  bool _addByCode(String code) {
    final catalog = context.read<InvoicesProvider>().catalogRecords;
    final r = BarcodeService.lookup(code, catalog);
    final item = r.item;
    if (!r.found || item == null || (item.defaultPrice ?? 0) <= 0) {
      return false;
    }
    setState(
      () => _cart.add(
        item.name,
        item.defaultPrice!,
        code: item.code,
        unit: item.saleUnit.isNotEmpty ? item.saleUnit : item.unit,
      ),
    );
    return true;
  }

  Future<void> _scan() async {
    final code = await Navigator.of(
      context,
    ).push<String>(MaterialPageRoute(builder: (_) => const BarcodeScanPage()));
    if (code == null || !mounted) return;
    if (!_addByCode(code)) _toast('لا يوجد صنف بسعر لهذا الباركود: $code');
  }

  Future<void> _discountDialog() async {
    final c = TextEditingController(
      text: _cart.discount > 0 ? plainNum(_cart.discount) : '',
    );
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('خصم على الفاتورة'),
        content: TextField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          autofocus: true,
          decoration: const InputDecoration(labelText: 'مبلغ الخصم'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, parseFlexible(c.text) ?? 0.0),
            child: const Text('تطبيق'),
          ),
        ],
      ),
    );
    if (v != null) setState(() => _cart.discount = v < 0 ? 0 : v);
  }

  Future<void> _customItem() async {
    final n = TextEditingController();
    final p = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('صنف حر'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: n,
              decoration: const InputDecoration(labelText: 'الاسم'),
            ),
            TextField(
              controller: p,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: 'السعر'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('إضافة'),
          ),
        ],
      ),
    );
    final price = parseFlexible(p.text);
    if (ok == true && n.text.trim().isNotEmpty && price != null && price >= 0) {
      setState(() => _cart.add(n.text.trim(), price));
    }
  }

  List<CatalogItemRecord> _filtered(List<CatalogItemRecord> all) {
    final q = _q.trim().toLowerCase();
    final list = all.where((c) => (c.defaultPrice ?? 0) > 0).toList();
    if (q.isEmpty) return list;
    return list
        .where(
          (c) =>
              c.name.toLowerCase().contains(q) ||
              c.code.toLowerCase().contains(q) ||
              (c.barcode.isNotEmpty && c.barcode.contains(q)),
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final settings = context.watch<SettingsProvider>();
    final items = _filtered(context.watch<InvoicesProvider>().catalogRecords);
    final cur = settings.defaultCurrency;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('كاشير سريع'),
          actions: [
            IconButton(
              tooltip: 'مسح باركود (F2)',
              icon: const Icon(Icons.qr_code_scanner_rounded),
              onPressed: _scan,
            ),
            IconButton(
              tooltip: 'صنف حر (F3)',
              icon: const Icon(Icons.add_circle_outline_rounded),
              onPressed: _customItem,
            ),
            IconButton(
              tooltip: 'اختصارات الكاشير',
              icon: const Icon(Icons.keyboard_rounded),
              onPressed: _showShortcutsHelp,
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: TextField(
                controller: _search,
                focusNode: _searchFocus,
                onChanged: (v) => setState(() => _q = v),
                // قارئ باركود خارجي (لوحة مفاتيح) ينهي بـ Enter.
                onSubmitted: (v) {
                  if (v.trim().isNotEmpty && _addByCode(v)) {
                    _search.clear();
                    setState(() => _q = '');
                  }
                },
                decoration: InputDecoration(
                  hintText: 'ابحث بالاسم أو الكود أو الباركود',
                  prefixIcon: const Icon(Icons.search_rounded),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  isDense: true,
                ),
              ),
            ),
            Expanded(
              flex: 5,
              child: items.isEmpty
                  ? const Center(
                      child: Text('لا أصناف بأسعار — أضف أصنافاً في الكتالوج'),
                    )
                  : GridView.builder(
                      padding: const EdgeInsets.all(12),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 150,
                            mainAxisSpacing: 8,
                            crossAxisSpacing: 8,
                            childAspectRatio: 1.15,
                          ),
                      itemCount: items.length,
                      itemBuilder: (_, i) {
                        final c = items[i];
                        return InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => setState(
                            () => _cart.add(
                              c.name,
                              c.defaultPrice!,
                              code: c.code,
                              unit: c.saleUnit.isNotEmpty ? c.saleUnit : c.unit,
                            ),
                          ),
                          child: Ink(
                            decoration: BoxDecoration(
                              color: scheme.primaryContainer.withValues(
                                alpha: 0.45,
                              ),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            padding: const EdgeInsets.all(8),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  c.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  '${fmtMoney(c.defaultPrice)} $cur',
                                  style: TextStyle(color: scheme.primary),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
            const Divider(height: 1),
            Expanded(
              flex: 4,
              child: _cart.isEmpty
                  ? const Center(
                      child: Text('السلة فارغة — المس صنفاً لإضافته'),
                    )
                  : ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      children: [
                        for (final l in List.of(_cart.lines))
                          ListTile(
                            dense: true,
                            title: Text(l.name),
                            subtitle: Text(
                              '${fmtMoney(l.price)} × ${fmtQty(l.qty)}',
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.remove_circle_outline),
                                  onPressed: () =>
                                      setState(() => _cart.changeQty(l, -1)),
                                ),
                                Text(fmtMoney(l.total)),
                                IconButton(
                                  icon: const Icon(Icons.add_circle_outline),
                                  onPressed: () =>
                                      setState(() => _cart.changeQty(l, 1)),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(20),
                ),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: RawAutocomplete<String>(
                            textEditingController: _client,
                            focusNode: _clientFocus,
                            optionsBuilder: (v) {
                              final q = v.text.trim().toLowerCase();
                              if (q.isEmpty)
                                return const Iterable<String>.empty();
                              return context
                                  .read<InvoicesProvider>()
                                  .clientSuggestions
                                  .where((c) => c.toLowerCase().contains(q))
                                  .take(5);
                            },
                            fieldViewBuilder: (ctx, c, f, _) => TextField(
                              controller: c,
                              focusNode: f,
                              decoration: const InputDecoration(
                                hintText: 'اسم العميل (اختياري)',
                                isDense: true,
                              ),
                            ),
                            optionsViewBuilder: (ctx, onSel, opts) => Align(
                              alignment: AlignmentDirectional.bottomStart,
                              child: Material(
                                elevation: 4,
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxHeight: 200,
                                    maxWidth: 260,
                                  ),
                                  child: ListView(
                                    shrinkWrap: true,
                                    children: [
                                      for (final o in opts)
                                        ListTile(
                                          dense: true,
                                          title: Text(o),
                                          onTap: () => onSel(o),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ActionChip(
                          label: Text(
                            _cart.discount > 0
                                ? 'خصم ${fmtMoney(_cart.discount)}'
                                : 'خصم',
                          ),
                          onPressed: _discountDialog,
                        ),
                        const SizedBox(width: 6),
                        FilterChip(
                          label: const Text('ضريبة 15%'),
                          selected: _cart.vatRate > 0,
                          onSelected: (v) =>
                              setState(() => _cart.vatRate = v ? 15 : 0),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'الإجمالي',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          '${fmtMoney(_cart.grand)} $cur',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: scheme.primary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    // حقل كوبون الخصم (إضافة فوق أزرار الدفع).
                    TextField(
                      controller: _coupon,
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'كود الكوبون (اختياري)',
                        prefixIcon: const Icon(
                          Icons.local_offer_outlined,
                          size: 18,
                        ),
                        border: const OutlineInputBorder(),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        suffixText: _couponHint,
                      ),
                      textCapitalization: TextCapitalization.characters,
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        for (final m in PosPayMode.values) ...[
                          Expanded(
                            child: FilledButton.tonal(
                              onPressed: _cart.isEmpty || _busy
                                  ? null
                                  : () => _checkout(m),
                              child: Text(switch (m) {
                                PosPayMode.cash => 'نقداً',
                                PosPayMode.card => 'شبكة',
                                PosPayMode.credit => 'آجل',
                              }),
                            ),
                          ),
                          if (m != PosPayMode.credit) const SizedBox(width: 8),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
