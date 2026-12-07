/// محرك محادثة المساعد الذكي: يستقبل صورة المنتج ثم يسأل بالعربية عن الناقص
/// (السعر، الوحدة/العبوة، العرض) ويتعلم من الإجابات ويحفظها في الذاكرة.
///
/// الأسئلة تُحدَّد محلياً بترتيب ثابت (موثوقة وتعمل بلا إنترنت)، والنموذج
/// السحابي المجاني يُستدعى فقط لفهم إجابة لم نفهمها محلياً (مثل "خمسة وثلاثين").
library;

import 'dart:typed_data';

import 'action_parser.dart';

import '../ai/ai_studio_service.dart';
import 'assistant_memory.dart';

typedef DescribeFn = Future<AiResult<AiProductGuess>> Function(Uint8List photo);
typedef ChatFn =
    Future<AiResult<AiChatTurn>> Function(
      List<AiChatMessage> history,
      Map<String, Object?> draft,
    );

enum AssistantSlot { name, price, unit, offer, done }

class AssistantDraft {
  AssistantDraft();
  String name = '';
  String category = '';
  String description = '';
  double? price;
  String unit = '';
  String pack = '';
  String offer = '';
  bool offerAsked = false;
  Uint8List? photo;

  /// نسخة محسّنة من الصورة (محلياً) وخيار استخدامها في البطاقة والصنف.
  Uint8List? enhanced;
  bool useEnhanced = true;

  Uint8List? get cardPhoto => (useEnhanced ? enhanced : null) ?? photo;

  AssistantSlot get nextSlot {
    if (name.trim().isEmpty) return AssistantSlot.name;
    if (price == null) return AssistantSlot.price;
    if (unit.isEmpty && pack.isEmpty) return AssistantSlot.unit;
    if (!offerAsked) return AssistantSlot.offer;
    return AssistantSlot.done;
  }

  Map<String, Object?> toJson() => {
    'name': name,
    'category': category,
    'price': price,
    'unit': unit,
    'pack': pack,
    'offer': offer,
    'offerAsked': offerAsked,
  };
}

class AssistantEngine {
  AssistantEngine({
    required this.storeId,
    required this.describe,
    required this.chat,
    this.executeAction,
    this.queryAnswer,
    this.currency = 'ر.س',
  });

  /// منفّذ الإجراءات بعد التأكيد (يُحقن من الشاشة؛ null = الإجراءات معطلة).
  final Future<String> Function(ActionProposal)? executeAction;

  /// أسئلة قراءة فقط (ديون، مخزون، أرباح): تُجاب فوراً بلا تأكيد ولا كتابة.
  final Future<String?> Function(String)? queryAnswer;
  final String currency;

  /// إجراء ينتظر تأكيداً صريحاً (نعم/لا) قبل أي كتابة.
  ActionProposal? pending;

  final String storeId;
  final DescribeFn describe;
  final ChatFn chat;
  final AssistantDraft draft = AssistantDraft();
  final List<AiChatMessage> _history = [];

  bool get ready => draft.nextSlot == AssistantSlot.done;

  static const List<String> _units = [
    'حبة',
    'حبه',
    'قطعة',
    'قطعه',
    'كرتون',
    'دزينة',
    'دزينه',
    'كيلو',
    'علبة',
    'علبه',
    'كيس',
    'لتر',
    'متر',
    'زوج',
  ];

  /// يحوّل الأرقام العربية-الهندية إلى لاتينية ويوحّد الفاصلة العشرية.
  static String normDigits(String s) {
    const ar = '٠١٢٣٤٥٦٧٨٩';
    final b = StringBuffer();
    for (final c in s.runes) {
      final ch = String.fromCharCode(c);
      final i = ar.indexOf(ch);
      b.write(i >= 0 ? '$i' : (ch == '٫' || ch == '،' ? '.' : ch));
    }
    return b.toString();
  }

  static double? parsePrice(String text) {
    final m = RegExp(r'\d+(?:\.\d+)?').firstMatch(normDigits(text));
    if (m == null) return null;
    final v = double.tryParse(m.group(0)!);
    return v != null && v > 0 && v < 10000000 ? v : null;
  }

  static String _unitIn(String text) {
    for (final u in _units) {
      if (text.contains(u))
        return u.replaceAll('ه', 'ة').replaceAll('دزينة', 'دزينة');
    }
    return '';
  }

  static String _offerIn(String text) {
    final t = normDigits(text);
    final pct = RegExp(r'(\d{1,2})\s*(?:%|٪|بالمية|بالمئة)').firstMatch(t);
    if (pct != null) return 'خصم ${pct.group(1)}%';
    if (t.contains('خصم')) return 'خصم';
    if (t.contains('جديد')) return 'جديد';
    return '';
  }

  /// تحيات ومجاملات لا تُعامل كاسم منتج أو إجابة (مثل «مرحبا» أو «شكراً»).
  static bool isChitchat(String text) {
    final t = text
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[!؟?.،,~ـ]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (t.isEmpty) return false;
    const exact = {
      'مرحبا',
      'مرحبًا',
      'مرحبتين',
      'هلا',
      'هلا والله',
      'اهلا',
      'أهلا',
      'اهلا وسهلا',
      'أهلا وسهلا',
      'هاي',
      'هلو',
      'hi',
      'hello',
      'hey',
      'السلام عليكم',
      'سلام عليكم',
      'سلام',
      'وعليكم السلام',
      'صباح الخير',
      'مساء الخير',
      'صباح النور',
      'مساء النور',
      'شكرا',
      'شكراً',
      'مشكور',
      'يعطيك العافية',
      'الله يعطيك العافية',
      'كيف حالك',
      'كيفك',
      'شلونك',
      'وش اخبارك',
      'وش أخبارك',
      'تمام',
      'اوكي',
      'أوكي',
      'ok',
      'okay',
      'طيب',
      'حسنا',
      'حسناً',
      'ممتاز',
      'تسلم',
      'الله يسلمك',
      'باي',
      'مع السلامة',
    };
    return exact.contains(t);
  }

  /// نص لا يصلح اسم منتج: سؤال، أو رقم فقط، أو طويل جداً.
  static bool _notAName(String text) {
    final t = text.trim();
    if (t.length > 60 || t.length < 2) return true;
    if (t.endsWith('؟') || t.endsWith('?')) return true;
    if (RegExp(r'^[\d\s٠-٩.,٫،%]+$').hasMatch(t)) return true;
    return false;
  }

  /// أمر إضافة المنتج للأصناف («أضف للأصناف»، «احفظ في الأصناف»...).
  static bool isAddToCatalog(String text) {
    final t = text.trim().replaceAll(RegExp(r'[!؟?.،]+'), ' ');
    return RegExp(
      r'(اضف|أضف|ضيف|أضيف|اضيف|احفظ|سجل|سجّل)\s*(?:\S+\s*)?(?:في|الى|إلى|ل|لل)?\s*(?:ال)?(?:اصناف|أصناف|الأصناف|الاصناف|الكتالوج|المخزون)',
    ).hasMatch(t);
  }

  static bool _isNo(String text) {
    final t = text.trim();
    return RegExp(r'^(لا|لأ|لاء|ما فيه|بدون|مافي|لا يوجد|ما في)').hasMatch(t);
  }

  /// أول رسالة بعد استلام الصورة: يتعرف على المنتج ويستحضر ما يعرفه عنه.
  Future<List<String>> onPhoto(Uint8List bytes) async {
    draft.photo = bytes;
    final out = <String>[];
    final g = await describe(bytes);
    if (g.ok) {
      draft.name = g.value!.name;
      draft.category = g.value!.category;
      draft.description = g.value!.description;
      out.add('شكله ${draft.name}. إذا غلطت صحّح لي الاسم.');
    } else {
      out.add('${g.messageAr}\nاكتب لي اسم المنتج وأكمل معك.');
    }
    await _recall(out);
    out.add(_question());
    return out;
  }

  Future<void> _recall(List<String> out) async {
    if (draft.name.isEmpty) return;
    final m = await AssistantMemory.recall(storeId, draft.name);
    if (m == null) return;
    if (m.price != null && draft.price == null) draft.price = m.price;
    if (draft.unit.isEmpty) draft.unit = m.unit;
    if (draft.pack.isEmpty) draft.pack = m.pack;
    if (draft.category.isEmpty) draft.category = m.category;
    final bits = <String>[
      if (m.price != null) 'سعره ${_fmt(m.price!)}',
      if (m.unit.isNotEmpty) 'وحدته ${m.unit}',
      if (m.pack.isNotEmpty) 'عبوته ${m.pack}',
    ];
    if (bits.isNotEmpty) {
      out.add(
        'أعرف هذا المنتج من قبل: ${bits.join('، ')}. إذا تغيّر شي قل لي.',
      );
    }
  }

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  String _question() => switch (draft.nextSlot) {
    AssistantSlot.name => 'وش اسم المنتج؟',
    AssistantSlot.price => 'كم سعر ${draft.name}؟',
    AssistantSlot.unit =>
      'بأي وحدة تبيعه؟ (حبة، كرتون، دزينة...) وكم في العبوة؟',
    AssistantSlot.offer => 'فيه عرض عليه؟ اكتب (جديد) أو (خصم 20%) أو (لا).',
    AssistantSlot.done => 'تمام، بطاقتك جاهزة. تقدر تعدّل أي شي وتقول لي.',
  };

  /// يعالج رسالة التاجر ويرجع ردود المساعد.
  Future<List<String>> onText(String raw) async {
    final text = raw.trim();
    if (text.isEmpty) return const [];
    _history.add(AiChatMessage(fromUser: true, text: text));
    if (_history.length > 8) _history.removeRange(0, _history.length - 8);
    final out = <String>[];
    final slot = draft.nextSlot;

    if (pending == null && queryAnswer != null) {
      final ans = await queryAnswer!(text);
      if (ans != null) {
        out.add(ans);
        return _remember(out);
      }
    }

    // المرحلة ب: أوامر السندات بتأكيد صريح قبل الكتابة.
    final act = await _handleAction(text, out);
    if (act != null) return act;

    // تحية أو مجاملة: نردّ بلطف ولا نبدأ مسار منتج ولا نغيّر المسودة.
    if (isChitchat(text)) {
      out.add(
        slot == AssistantSlot.name && draft.name.isEmpty
            ? 'هلا فيك! أرسل لي صورة المنتج (أو اكتب اسمه) وأجهّز لك بطاقته.'
            : 'هلا فيك! نكمل: ${_question()}',
      );
      return _remember(out);
    }

    // أمر الإضافة للأصناف تتولاه الشاشة (تنفيذ فعلي)؛ نكتفي بتنبيه إن لم تجهز البطاقة.
    if (isAddToCatalog(text)) {
      if (!ready) {
        out.add('أكمل لي بيانات المنتج أولاً. ${_question()}');
        return _remember(out);
      }
      return out;
    }

    // تصحيح الاسم في أي وقت: "الاسم ..." أو "غير الاسم إلى ...".
    final rename = RegExp(
      r'^(?:غيّر|غير)?\s*الاسم\s*(?:إلى|الى|:)?\s*(.+)$',
    ).firstMatch(text);
    if (rename != null && rename.group(1)!.trim().isNotEmpty) {
      draft.name = rename.group(1)!.trim();
      out.add('تمام، الاسم الآن ${draft.name}.');
      await _recall(out);
      return _finish(out);
    }

    var understood = _applyLocal(text, slot);
    if (!understood && slot != AssistantSlot.done) {
      understood = await _applyCloud(slot);
    }
    if (!understood && slot != AssistantSlot.done) {
      out.add('ما فهمت إجابتك. ${_question()}');
      return _remember(out);
    }
    return _finish(out);
  }

  Future<List<String>?> _handleAction(String text, List<String> out) async {
    if (executeAction == null) return null;
    final p = pending;
    if (p != null) {
      if (!p.complete) {
        // نملأ الحقل الناقص من الرد.
        final n = parsePrice(text);
        if ((p.amount ?? 0) <= 0 && n != null) {
          p.amount = n;
        } else if (p.party.trim().isEmpty && !_notAName(text) && n == null) {
          p.party = text.trim();
        } else if (isNo(text)) {
          pending = null;
          out.add('تمام، ألغيت ${p.title}.');
          return _remember(out);
        } else {
          out.add(p.missingQuestion!);
          return _remember(out);
        }
        final q = p.missingQuestion;
        out.add(q ?? 'أنفذ ${p.summary(currency)}؟ (نعم / لا)');
        return _remember(out);
      }
      if (ActionParser.isYes(text)) {
        pending = null;
        String r;
        try {
          r = await executeAction!(p);
        } catch (_) {
          r = 'تعذّر حفظ ${p.title}. ما تغيّر شي.';
        }
        out.add(r);
        return _remember(out);
      }
      if (ActionParser.isNo(text)) {
        pending = null;
        out.add('تمام، ألغيت ${p.title}. ما تغيّر شي.');
        return _remember(out);
      }
    }
    final np = ActionParser.parse(text);
    if (np == null) {
      if (p != null) {
        out.add('عندي ${p.title} بانتظار ردك: نعم للتنفيذ أو لا للإلغاء.');
        return _remember(out);
      }
      return null;
    }
    pending = np;
    out.add(
      np.complete
          ? 'أنفذ ${np.summary(currency)}؟ (نعم / لا)'
          : np.missingQuestion!,
    );
    return _remember(out);
  }

  static bool isNo(String text) => ActionParser.isNo(text);

  bool _applyLocal(String text, AssistantSlot slot) {
    switch (slot) {
      case AssistantSlot.name:
        if (_notAName(text)) return false;
        draft.name = text;
        return true;
      case AssistantSlot.price:
        final p = parsePrice(text);
        if (p == null) return false;
        // أكثر من رقم (سعر وعبوة معاً): نترك الفهم للنموذج بدل التخمين.
        if (RegExp(r'\d+(?:\.\d+)?').allMatches(normDigits(text)).length > 1) {
          return false;
        }
        draft.price = p;
        final u = _unitIn(text);
        if (u.isNotEmpty) draft.unit = u;
        final o = _offerIn(text);
        if (o.isNotEmpty) {
          draft.offer = o;
          draft.offerAsked = true;
        }
        return true;
      case AssistantSlot.unit:
        final u = _unitIn(text);
        final n = parsePrice(text);
        if (u.isEmpty && n == null) return false;
        if (u.isNotEmpty) draft.unit = u;
        if (n != null && n == n.roundToDouble()) {
          const measured = ['كيلو', 'لتر', 'متر'];
          draft.pack = measured.contains(u)
              ? '${n.toInt()} $u'
              : '${n.toInt()} حبة';
          if (u.isEmpty) draft.unit = 'حبة';
        }
        return true;
      case AssistantSlot.offer:
        draft.offerAsked = true;
        if (_isNo(text)) return true;
        final o = _offerIn(text);
        if (o.isEmpty) {
          draft.offerAsked = false;
          return false;
        }
        draft.offer = o;
        return true;
      case AssistantSlot.done:
        final p = parsePrice(text);
        if (p != null) draft.price = p;
        final o = _offerIn(text);
        if (o.isNotEmpty) draft.offer = o;
        return p != null || o.isNotEmpty;
    }
  }

  Future<bool> _applyCloud(AssistantSlot slot) async {
    final r = await chat(_history, draft.toJson());
    if (!r.ok) return false;
    final f = r.value!.fields;
    var any = false;
    final price = f['price'];
    if (price is num && price > 0 && draft.price == null) {
      draft.price = price.toDouble();
      any = true;
    }
    String s(String k) => (f[k] is String) ? (f[k] as String).trim() : '';
    if (s('unit').isNotEmpty && draft.unit.isEmpty) {
      draft.unit = s('unit');
      any = true;
    }
    if (s('pack').isNotEmpty && draft.pack.isEmpty) {
      draft.pack = s('pack');
      any = true;
    }
    if (s('offer').isNotEmpty) {
      draft.offer = s('offer');
      draft.offerAsked = true;
      any = true;
    }
    if (slot == AssistantSlot.name && s('name').isNotEmpty) {
      draft.name = s('name');
      any = true;
    }
    return any;
  }

  Future<List<String>> _finish(List<String> out) async {
    out.add(_question());
    return _remember(out);
  }

  Future<List<String>> _remember(List<String> out) async {
    if (ready) {
      await AssistantMemory.remember(
        storeId,
        name: draft.name,
        category: draft.category,
        price: draft.price,
        unit: draft.unit,
        pack: draft.pack,
      );
    }
    for (final o in out) {
      _history.add(AiChatMessage(fromUser: false, text: o));
    }
    if (_history.length > 8) _history.removeRange(0, _history.length - 8);
    return out;
  }
}
