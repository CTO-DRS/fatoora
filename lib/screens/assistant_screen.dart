/// شاشة المساعد الذكي: محادثة بالعربية تبدأ بصورة المنتج وتنتهي ببطاقة جاهزة.
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../ai/ai_studio_service.dart';
import '../assistant/assistant_engine.dart';
import '../commerce/product_card_composer.dart';
import '../commerce/product_card_templates.dart';
import '../services/brand_identity_service.dart';
import '../services/card_save_service.dart';
import '../services/file_service.dart';
import '../services/settings_provider.dart';

class _Bubble {
  _Bubble({required this.fromUser, this.text = '', this.image, this.card});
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
    setState(() {
      _bubbles.add(_Bubble(fromUser: true, image: bytes));
      _busy = true;
    });
    _toEnd();
    final replies = await _engine.onPhoto(bytes);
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
          imageBytes: d.photo,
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
          quantity: d.pack,
          offerText: d.offer,
        ),
      );
      return composed.bytes;
    } catch (_) {
      return null;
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
