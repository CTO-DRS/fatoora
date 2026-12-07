/// شاشة المساعد الذكي: محادثة بالعربية تبدأ بصورة المنتج وتنتهي ببطاقة جاهزة.
library;

import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../ai/ai_studio_service.dart';
import '../assistant/action_parser.dart';
import '../assistant/assistant_engine.dart';
import '../assistant/query_answerer.dart';
import '../debts/debt_engine.dart';
import '../inventory/stock_engine.dart';
import 'debts_screen.dart' show loadDebts;
import '../database/db_helper.dart';
import '../models/payment_voucher.dart';
import '../models/receipt_voucher.dart';
import '../assistant/catalog_builder.dart';
import '../models/catalog_item.dart';
import '../services/invoices_provider.dart';
import '../services/photo_enhancer.dart';
import '../services/product_image_service.dart';
import '../commerce/product_card_composer.dart';
import '../commerce/product_card_templates.dart';
import '../services/brand_identity_service.dart';
import '../services/card_save_service.dart';
import '../services/file_service.dart';
import '../services/settings_provider.dart';

class _Bubble {
  _Bubble({
    required this.fromUser,
    this.text = '',
    this.image,
    this.card,
    this.before,
    this.after,
  });
  final Uint8List? before;
  final Uint8List? after;
  final bool fromUser;
  final String text;
  final Uint8List? image;
  final Uint8List? card;
}

class AssistantScreen extends StatefulWidget {
  const AssistantScreen({super.key});

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  late final AssistantEngine _engine;
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final List<_Bubble> _bubbles = [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final ai = AiStudioService();
    _engine = AssistantEngine(
      storeId: SettingsProvider.activeStoreId,
      describe: ai.describePhoto,
      chat: ai.chatTurn,
      currency: context.read<SettingsProvider>().defaultCurrency,
      executeAction: _runAction,
      queryAnswer: _answerQuery,
    );
    _bubbles.add(
      _Bubble(
        fromUser: false,
        text:
            'هلا! أرسل لي صورة المنتج وأنا أسألك عن الباقي وأجهّز لك بطاقة جاهزة. '
            'أتعلم من إجاباتك وأحفظ معلومات متجرك، وكل شي تقدر تعدّله.',
      ),
    );
  }

  /// ينفّذ مقترح سند بعد تأكيد التاجر، ويتحقق من الحفظ قبل أن يقول «تم».
  Future<String?> _answerQuery(String text) async {
    final q = QueryAnswerer.parse(text);
    if (q == null) return null;
    final cur = context.read<SettingsProvider>().defaultCurrency;
    final docs = context.read<InvoicesProvider>().allInvoices;
    final db = DbHelper.instance;
    var parties = <PartyDebt>[];
    var stock = <StockStatus>[];
    if (q.kind == QueryKind.stockItem || q.kind == QueryKind.lowStock) {
      stock = StockEngine.compute(
        movements: await db.getStockMovements(),
        docs: docs,
      );
    } else if (q.kind != QueryKind.profit && q.kind != QueryKind.sales) {
      final d = await loadDebts(context);
      parties = d.parties;
    }
    return QueryAnswerer.answer(
      q,
      parties: parties,
      stock: stock,
      docs: docs,
      currency: cur,
    );
  }

  Future<String> _runAction(ActionProposal p) async {
    final db = DbHelper.instance;
    final cur = context.read<SettingsProvider>().defaultCurrency;
    final date = DateTime.now().toIso8601String().substring(0, 10);
    if (p.isReceipt) {
      final v = ReceiptVoucher(
        number: await db.nextReceiptNumber(),
        dateIso: date,
        payerName: p.party,
        amount: p.amount ?? 0,
        currency: cur,
        method: p.method,
        purpose: p.purpose,
      );
      final errs = v.validate();
      if (errs.isNotEmpty) return 'ما قدرت أحفظ السند: ${errs.first}';
      final saved = await db.saveReceiptVoucher(v);
      return 'تم ✓ سند القبض ${saved.number} من ${p.party} بمبلغ ${p.amount} $cur. '
          'تلقاه في قائمة السندات.';
    }
    final v = PaymentVoucher(
      number: await db.nextPaymentVoucherNumber(),
      dateIso: date,
      payeeName: p.party,
      amount: p.amount ?? 0,
      currency: cur,
      method: p.method,
      purpose: p.purpose,
    );
    final errs = v.validate();
    if (errs.isNotEmpty) return 'ما قدرت أحفظ السند: ${errs.first}';
    final saved = await db.savePaymentVoucher(v);
    return 'تم ✓ سند الصرف ${saved.number} إلى ${p.party} بمبلغ ${p.amount} $cur. '
        'تلقاه في قائمة السندات.';
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _pickPhoto(ImageSource source) async {
    if (_busy) return;
    final x = await ImagePicker().pickImage(source: source, imageQuality: 85);
    if (x == null) return;
    final bytes = await x.readAsBytes();
    if (!mounted) return;
    setState(() {
      _bubbles.add(_Bubble(fromUser: true, image: bytes));
      _busy = true;
    });
    _toEnd();
    final replies = await _engine.onPhoto(bytes);
    final enh = await compute(PhotoEnhancer.enhance, bytes);
    if (enh != null) {
      _engine.draft.enhanced = enh;
      if (mounted) {
        setState(() {
          _bubbles.add(
            _Bubble(
              fromUser: false,
              text:
                  'حسّنت لك الصورة (إضاءة وألوان ووضوح). قارن بين الأصلية والمحسّنة:',
              before: bytes,
              after: enh,
            ),
          );
        });
      }
    }
    await _showReplies(replies);
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _busy) return;
    _input.clear();
    setState(() {
      _bubbles.add(_Bubble(fromUser: true, text: text));
      _busy = true;
    });
    _toEnd();
    if (AssistantEngine.isAddToCatalog(text) && _engine.ready) {
      await _addToCatalog();
      return;
    }
    final replies = await _engine.onText(text);
    await _showReplies(replies);
  }

  Future<void> _showReplies(List<String> replies) async {
    Uint8List? card;
    if (_engine.ready) card = await _composeCard();
    if (!mounted) return;
    setState(() {
      for (final r in replies) {
        _bubbles.add(_Bubble(fromUser: false, text: r));
      }
      if (card != null) _bubbles.add(_Bubble(fromUser: false, card: card));
      _busy = false;
    });
    _toEnd();
  }

  Future<Uint8List?> _composeCard() async {
    try {
      final settings = context.read<SettingsProvider>();
      var accent = const Color(0xFF12B886);
      var dark = const Color(0xFF0F766E);
      if (settings.logoBytes != null) {
        try {
          final p = await BrandIdentityService.analyzeLogo(settings.logoBytes!);
          accent = Color(p.primary);
          dark = Color(p.secondary);
        } catch (_) {}
      }
      final d = _engine.draft;
      final composed = await ProductCardComposer.compose(
        product: ProductCardData(
          name: d.name,
          category: d.category,
          price: d.price,
          currency: settings.defaultCurrency,
          imageBytes: d.cardPhoto,
        ),
        store: StoreCardIdentity(
          name: settings.org.name,
          phone: settings.org.phone,
          logoBytes: settings.logoBytes,
          accentColor: accent,
          darkColor: dark,
        ),
        options: ProductCardOptions(
          tagline: d.description,
          quantity: [
            if (d.unit.isNotEmpty) d.unit,
            if (d.pack.isNotEmpty) d.pack,
          ].join(' · '),
          offerText: d.offer,
        ),
      );
      return composed.bytes;
    } catch (_) {
      return null;
    }
  }

  Future<void> _addToCatalog() async {
    final d = _engine.draft;
    final inv = context.read<InvoicesProvider>();
    final key = assistantCatalogKey(d.name);
    CatalogItemRecord? existing;
    for (final c in inv.catalogRecords) {
      if (c.key == key) existing = c;
    }
    final photo = d.cardPhoto;
    var imagePath = '';
    if (photo != null) {
      imagePath = await ProductImageService.saveBytes(photo) ?? '';
    }
    final rec = buildCatalogRecord(d, existing, imagePath);
    final ok = await inv.saveCatalogItem(rec);
    final shown = ok && inv.catalogRecords.any((c) => c.key == key);
    if (!mounted) return;
    setState(() {
      _bubbles.add(
        _Bubble(
          fromUser: false,
          text: shown
              ? '${existing == null ? 'أضفت' : 'حدّثت'} «${d.name}» في الأصناف ✓ '
                    '(السعر ${d.price}${d.unit.isNotEmpty ? '، الوحدة ${d.unit}' : ''}'
                    '${d.pack.isNotEmpty ? '، العبوة ${d.pack}' : ''}'
                    '${d.category.isNotEmpty ? '، القسم ${d.category}' : ''}'
                    '${imagePath.isNotEmpty ? '، مع الصورة' : ''}). تأكدت أنه ظهر في قائمة الأصناف.'
              : 'ما قدرت أحفظ الصنف في الأصناف. جرّب مرة ثانية.',
        ),
      );
      _busy = false;
    });
    _toEnd();
  }

  Future<void> _confirmAdd() async {
    final d = _engine.draft;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إضافة إلى الأصناف؟'),
          content: Text(
            'الاسم: ${d.name}\nالسعر: ${d.price ?? '-'}\nالوحدة: ${d.unit.isEmpty ? '-' : d.unit}'
            '\nالعبوة: ${d.pack.isEmpty ? '-' : d.pack}\nالقسم: ${d.category.isEmpty ? '-' : d.category}'
            '\nالصورة: ${d.cardPhoto != null ? 'نعم' : 'لا'}'
            '\n\nإن كان الصنف موجوداً يُحدَّث دون مسح بياناته الأخرى.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              key: const Key('assistant_add_confirm'),
              onPressed: () => Navigator.pop(c, true),
              child: const Text('أضف'),
            ),
          ],
        ),
      ),
    );
    if (yes == true) {
      setState(() => _busy = true);
      await _addToCatalog();
    }
  }

  Future<void> _share(Uint8List bytes) async {
    final path = await FileService.saveBytes(
      bytes,
      'assistant_card_${DateTime.now().millisecondsSinceEpoch}.png',
      folder: 'Fatoora_Cards',
    );
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path)],
        text: 'بطاقة منتج: ${_engine.draft.name}',
      ),
    );
  }

  Future<void> _save(Uint8List bytes) async {
    final r = await CardSaveService.save(bytes);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          r.inGallery ? 'تم حفظ البطاقة في معرض الصور ✓' : 'تم حفظ البطاقة ✓',
        ),
      ),
    );
  }

  Widget _bubble(_Bubble b) {
    final scheme = Theme.of(context).colorScheme;
    Widget child;
    if (b.card != null) {
      child = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.memory(b.card!, fit: BoxFit.contain),
          ),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            key: const Key('assistant_add_catalog'),
            onPressed: _busy ? null : _confirmAdd,
            icon: const Icon(Icons.inventory_2_rounded),
            label: const Text('أضف إلى الأصناف'),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  key: const Key('assistant_share'),
                  onPressed: () => _share(b.card!),
                  icon: const Icon(Icons.share_rounded),
                  label: const Text('مشاركة'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('assistant_save'),
                  onPressed: () => _save(b.card!),
                  icon: const Icon(Icons.download_rounded),
                  label: const Text('حفظ'),
                ),
              ),
            ],
          ),
        ],
      );
    } else if (b.before != null && b.after != null) {
      child = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(b.text, style: const TextStyle(height: 1.4)),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final e in [('قبل', b.before!), ('بعد', b.after!)])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Column(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.memory(
                            e.$2,
                            height: 120,
                            width: double.infinity,
                            fit: BoxFit.cover,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(e.$1, style: const TextStyle(fontSize: 12)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          SwitchListTile(
            key: const Key('assistant_use_enhanced'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text('استخدم المحسّنة في البطاقة'),
            value: _engine.draft.useEnhanced,
            onChanged: (v) async {
              setState(() => _engine.draft.useEnhanced = v);
              if (_engine.ready) {
                final c = await _composeCard();
                if (c != null && mounted) {
                  setState(
                    () => _bubbles.add(_Bubble(fromUser: false, card: c)),
                  );
                  _toEnd();
                }
              }
            },
          ),
        ],
      );
    } else if (b.image != null) {
      child = ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.memory(b.image!, width: 200, fit: BoxFit.cover),
      );
    } else {
      child = Text(b.text, style: const TextStyle(height: 1.4));
    }
    return Align(
      alignment: b.fromUser
          ? AlignmentDirectional.centerStart
          : AlignmentDirectional.centerEnd,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.82,
        ),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: b.fromUser
              ? scheme.primaryContainer
              : scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(16),
        ),
        child: child,
      ),
    );
  }

  void _photoMenu() {
    showModalBottomSheet<void>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_rounded),
              title: const Text('التقاط صورة'),
              onTap: () {
                Navigator.pop(c);
                _pickPhoto(ImageSource.camera);
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_rounded),
              title: const Text('من المعرض'),
              onTap: () {
                Navigator.pop(c);
                _pickPhoto(ImageSource.gallery);
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('المساعد الذكي')),
        body: Column(
          children: [
            Expanded(
              child: ListView(
                key: const Key('assistant_list'),
                controller: _scroll,
                padding: const EdgeInsets.all(12),
                children: [for (final b in _bubbles) _bubble(b)],
              ),
            ),
            if (_busy) const LinearProgressIndicator(minHeight: 2),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                child: Row(
                  children: [
                    IconButton(
                      key: const Key('assistant_photo'),
                      onPressed: _busy ? null : _photoMenu,
                      icon: const Icon(Icons.add_a_photo_rounded),
                    ),
                    Expanded(
                      child: TextField(
                        key: const Key('assistant_input'),
                        controller: _input,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _send(),
                        decoration: const InputDecoration(
                          hintText: 'اكتب هنا...',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    IconButton(
                      key: const Key('assistant_send'),
                      onPressed: _busy ? null : _send,
                      icon: const Icon(Icons.send_rounded),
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
