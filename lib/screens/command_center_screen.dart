import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../intelligence/arabic_invoice_parser.dart';
import '../models/invoice.dart';
import '../models/invoice_item.dart';
import '../intelligence/search_engine.dart';
import '../intelligence/search_index.dart';
import '../services/invoices_provider.dart';
import '../services/settings_provider.dart';
import '../screens/open_editor.dart';
import '../voice/voice_service.dart';
import '../voice/wake_word_engine.dart';
import '../security/access_control.dart';
import '../security/access_gate.dart';

/// مركز الأوامر الموحد: ابحث في كل شيء أو نفّذ أوامر عربية من مكان واحد.
///
/// - كتابة جملة فاتورة (أنشئ فاتورة لمحمد، 10 كراتين سكر...) تحلل وتفتح
///   المحرر معبأً — دون حفظ تلقائي.
/// - البحث يشمل المستندات والأصناف والعملاء والموردين والدفعات.
/// - نتائج قابلة للفتح مباشرة.
class CommandCenterScreen extends StatefulWidget {
  const CommandCenterScreen({super.key});

  @override
  State<CommandCenterScreen> createState() => _CommandCenterScreenState();
}

class _CommandCenterScreenState extends State<CommandCenterScreen> {
  final TextEditingController _query = TextEditingController();
  List<SearchResult> _results = [];
  ParsedIntent? _intent;
  bool _showCommandHint = false;

  // ---------- فهرس البحث المسبق (بند 14 — أداء) ----------
  /// فهرس بحث مسبق البناء — يُعاد بناؤه عند تغير عدد المستندات فقط،
  /// لا عند كل ضغطة مفتاح. يطبّع النصوص مرة واحدة عند البناء بدل
  /// إعادة تطبيعها في كل استعلام.
  SearchIndex? _searchIndex;
  int _indexedDocCount = -1;

  // ---------- الصوت (جديد 2.1.1) ----------
  final VoiceCommandService _voice = VoiceCommandService();
  VoiceState _voiceState = VoiceState.idle;
  String _partial = '';
  bool _continuousVoice = false;
  bool _voiceEnabled = true;

  // ---------- بوابة كلمة السحرية (v0.3.15) ----------
  /// محرك البوابة النقي — يُبنى بالعبارة المحفوظة (v0.3.16: تخصيص
  /// العبارة من الإعدادات)، ويُعاد بناؤه فور تغيّر العبارة أو المفتاح.
  WakeWordEngine _wake = WakeWordEngine();
  bool _wakeWordEnabled = false;

  /// حالة موجهة للمستخدم بعد أمر صوتي رفضته البوابة أو مرّ منها
  /// بأمر فارغ — تظهر تحت حقل البحث لحظة واحدة بدل الصمت التام.
  String _wakeHint = '';

  @override
  void initState() {
    super.initState();
    _query.addListener(_onQuery);
    final settings = context.read<SettingsProvider>();
    _voiceEnabled = settings.voiceCommandsEnabled;
    _continuousVoice = settings.voiceContinuous;
    _wakeWordEnabled = settings.voiceWakeWord;
    _wake = WakeWordEngine(wakePhrase: settings.voiceWakePhrase);
    // مركز الأوامر يبقى مفتوحاً أثناء تعديل الإعدادات في نفس الشجرة:
    // أي تغيير للعبارة أو المفتاح يعيد بناء البوابة فوراً.
    settings.addListener(_onSettingsChanged);
  }

  @override
  void dispose() {
    context.read<SettingsProvider>().removeListener(_onSettingsChanged);
    _query.removeListener(_onQuery);
    _query.dispose();
    _voice.stop();
    super.dispose();
  }

  /// إعادة بناء البوابة عند تغيّر التفضيلات بينما الشاشة مفتوحة.
  void _onSettingsChanged() {
    if (!mounted) return;
    final s = context.read<SettingsProvider>();
    if (s.voiceWakePhrase != _wake.wakePhrase) {
      setState(() {
        _wake = WakeWordEngine(wakePhrase: s.voiceWakePhrase);
        _wakeHint = '';
      });
    }
    if (s.voiceWakeWord != _wakeWordEnabled) {
      setState(() {
        _wakeWordEnabled = s.voiceWakeWord;
        if (!_wakeWordEnabled) _wakeHint = '';
      });
    }
    if (s.voiceCommandsEnabled != _voiceEnabled) {
      setState(() => _voiceEnabled = s.voiceCommandsEnabled);
    }
    if (s.voiceContinuous != _continuousVoice) {
      setState(() => _continuousVoice = s.voiceContinuous);
    }
  }

  /// نص الأمر الصوتي المنجز يُعامل ككتابة حرفية: نفس المحلل ونفس البحث.
  ///
  /// بوابة كلمة السحرية (v0.3.15): عند تفعيلها لا يمرّ إلا النص الذي
  /// يحوي العبارة (مثل «يا فاتورة أنشئ فاتورة لمحمد») — والأمر المسلّم
  /// هو ما بعد العبارة؛ وما لا يحويها يُتجاهل مع توجيه عربي واضح.
  void _onVoiceCommand(String text) {
    if (!mounted) return;
    var commandText = text;
    if (_wakeWordEnabled) {
      final m = _wake.evaluate(text);
      if (!m.matched) {
        setState(() {
          _partial = '';
          _voiceState = VoiceState.idle;
          _wakeHint =
              'تجاهل: قل «${_wake.wakePhrase}» ثم أمرك — '
              'لم أعثر على كلمة السحرية في ما قلته.';
        });
        return;
      }
      commandText = m.commandText;
      if (commandText.isEmpty) {
        setState(() {
          _partial = '';
          _voiceState = VoiceState.idle;
          _wakeHint = 'سمعت كلمة السحرية — قل أمرك الآن.';
        });
        return;
      }
    }
    setState(() {
      _partial = '';
      _voiceState = VoiceState.idle;
      _wakeHint = '';
    });
    _query.text = commandText;
    _query.selection = TextSelection.fromPosition(
      TextPosition(offset: commandText.length),
    );
  }

  Future<void> _toggleVoice() async {
    if (!_voiceEnabled) return;
    if (_voiceState == VoiceState.listening ||
        _voiceState == VoiceState.processing) {
      await _voice.stop();
      if (!mounted) return;
      setState(() {
        _voiceState = VoiceState.idle;
        _partial = '';
      });
      return;
    }
    _partial = '';
    _wakeHint = '';
    if (_continuousVoice) {
      final ok = await _voice.startContinuous(
        onCommand: _onVoiceCommand,
        onPartial: (p) {
          if (mounted) setState(() => _partial = p);
        },
        onStateChange: (s) {
          if (mounted) setState(() => _voiceState = s);
        },
        onStopped: () {
          if (mounted) {
            setState(() {
              _voiceState = VoiceState.idle;
              _partial = '';
            });
          }
        },
      );
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_voice.lastError ?? 'الميكروفون غير متاح')),
        );
      }
    } else {
      final ok = await _voice.startListening(
        onDone: _onVoiceCommand,
        onPartial: (p) {
          if (mounted) setState(() => _partial = p);
        },
      );
      if (ok) {
        setState(() => _voiceState = VoiceState.listening);
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_voice.lastError ?? 'الميكروفون غير متاح')),
        );
      }
    }
  }

  void _onQuery() {
    final q = _query.text.trim();
    if (q.isEmpty) {
      setState(() {
        _results = const [];
        _intent = null;
        _showCommandHint = false;
      });
      return;
    }
    final provider = context.read<InvoicesProvider>();
    final docs = provider.allInvoices;

    // إعادة بناء الفهرس فقط عند تغير عدد المستندات (لا عند كل ضغطة مفتاح).
    // هذا يطبّع النصوص مرة واحدة بدل إعادة تطبيعها في كل استعلام.
    if (_searchIndex == null || _indexedDocCount != docs.length) {
      _searchIndex = SearchIndex.build(docs);
      _indexedDocCount = docs.length;
    }

    // المحلل العربي: هل هي أمر إنشاء فاتورة أو تكرار فاتورة سابقة؟
    final intent = ArabicInvoiceParser.parse(q);
    final isRepeat =
        intent.kind == IntentKind.repeatLast ||
        intent.kind == IntentKind.repeatLastForClient;
    final isCommand =
        isRepeat ||
        (intent.kind == IntentKind.createInvoice && intent.lines.isNotEmpty);
    setState(() {
      _intent = isCommand ? intent : null;
      _showCommandHint = isCommand;
      // البحث عبر الفهرس المسبق — أسرع من GlobalSearchEngine.search
      // لأن النصوص المطبعة محفوظة مسبقاً.
      _results = _searchIndex!.search(q);
    });
  }

  /// تنفيذ أمر إنشاء الفاتورة المحلل: فتح المحرر معبأً بلا حفظ.
  Future<void> _executeIntent() async {
    final intent = _intent;
    if (intent == null) return;
    if (intent.kind == IntentKind.repeatLast ||
        intent.kind == IntentKind.repeatLastForClient) {
      await _executeRepeat(intent);
      return;
    }
    if (intent.lines.isEmpty) return;
    final items = [
      for (final l in intent.lines)
        InvoiceItem(
          id: InvoiceItem.newId(),
          type: l.itemName,
          quantity: l.quantity,
          unitPrice: l.price,
          unit: l.unit,
        ),
    ];
    if (!mounted) return;
    Navigator.of(context).pop();
    await openEditor(
      context,
      type: intent.raw.contains('عرض سعر')
          ? DocType.quotation
          : DocType.invoice,
      clientName: intent.clientName.isEmpty ? null : intent.clientName,
      presetItems: items,
      presetVatRate: intent.vatRate,
      startAsDraft: true,
    );
  }

  /// تنفيذ أمر «نفس الفاتورة السابقة»: يفتح محرراً بفاتورة جديدة معبّأة
  /// بأسطر آخر فاتورة (أو آخر فاتورة للعميل المذكور) كمسودة بلا حفظ.
  Future<void> _executeRepeat(ParsedIntent intent) async {
    final provider = context.read<InvoicesProvider>();
    final docs = provider.allInvoices;
    if (docs.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لا توجد فاتورة سابقة لتكرارها')),
      );
      return;
    }
    InvoiceDoc source;
    if (intent.kind == IntentKind.repeatLastForClient &&
        intent.clientName.isNotEmpty) {
      final target = ArabicInvoiceParser.normalizeClient(intent.clientName);
      final forClient = docs.where((d) {
        return d.docType == DocType.invoice &&
            ArabicInvoiceParser.normalizeClient(d.clientName) == target;
      }).toList();
      if (forClient.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('لا توجد فاتورة سابقة للعميل «${intent.clientName}»'),
          ),
        );
        return;
      }
      source = forClient.first;
    } else {
      source = docs.firstWhere(
        (d) => d.docType == DocType.invoice,
        orElse: () => docs.first,
      );
    }
    // بناء أسطر جديدة من الفاتورة المصدر (معرّفات جديدة، بلا حفظ).
    final items = [
      for (final it in source.items)
        InvoiceItem(
          id: InvoiceItem.newId(),
          type: it.type,
          quantity: it.quantity,
          unitPrice: it.unitPrice,
          unit: it.unit,
          code: it.code,
          reference: it.reference,
        ),
    ];
    if (!mounted) return;
    Navigator.of(context).pop();
    await openEditor(
      context,
      type: DocType.invoice,
      clientName: source.clientName,
      presetItems: items,
      presetVatRate: source.vatRate,
      presetDiscount: source.discountAmount,
      startAsDraft: true,
    );
  }

  void _openResult(SearchResult r) {
    if (r.docId == null) return;
    final provider = context.read<InvoicesProvider>();
    final doc = provider.allInvoices.firstWhere(
      (d) => d.id == r.docId,
      orElse: () => provider.allInvoices.first,
    );
    openEditor(context, existing: doc);
  }

  /// زر الميكروفون: يبدأ/يوقف الاستماع — ملوّن عند الاستماع الفعال.
  Widget _voiceMicButton() {
    final scheme = Theme.of(context).colorScheme;
    if (!_voiceEnabled) {
      return const IconButton(
        tooltip: 'فعّل الأوامر الصوتية من الإعدادات',
        icon: Icon(Icons.mic_off_outlined),
        onPressed: null,
      );
    }
    final listening =
        _voiceState == VoiceState.listening ||
        _voiceState == VoiceState.processing;
    if (!listening) {
      return IconButton(
        tooltip: 'أمر صوتي',
        icon: const Icon(Icons.mic_none_rounded),
        onPressed: _toggleVoice,
      );
    }
    return IconButton(
      tooltip: 'إيقاف الاستماع',
      icon: Icon(Icons.mic_rounded, color: scheme.primary),
      onPressed: _toggleVoice,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PermissionGate(
      permission: AppPermission.runIntelligence,
      title: 'مركز الأوامر',
      child: Scaffold(
        appBar: AppBar(title: const Text('مركز الأوامر والبحث')),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: TextField(
                controller: _query,
                autofocus: true,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _voiceMicButton(),
                  hintText:
                      'ابحث عن فاتورة/عميل/صنف… أو اكتب: أنشئ فاتورة لمحمد، 10 كراتين سكر بسعر 120',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            ),
            if (!_voiceEnabled)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 3,
                ),
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Text(
                    'الأوامر الصوتية متوقفة — يمكنك تفعيلها من الإعدادات.',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            // شريط حالة الصوت: مؤشر الاستماع + النص الجزئي + الوضع المستمر.
            if (_voiceState == VoiceState.listening ||
                _voiceState == VoiceState.processing ||
                _partial.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 2,
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: scheme.primary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _partial.isEmpty ? 'أستمع… تكلم الآن' : _partial,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
              child: Row(
                children: [
                  Switch(
                    value: _continuousVoice,
                    onChanged: _voiceEnabled
                        ? (v) {
                            setState(() => _continuousVoice = v);
                            context.read<SettingsProvider>().updateVoiceOptions(
                              continuous: v,
                            );
                            if (!v) {
                              _voice.stop();
                              setState(() {
                                _voiceState = VoiceState.idle;
                                _partial = '';
                              });
                            } else if (_voiceState == VoiceState.idle) {
                              _toggleVoice();
                            }
                          }
                        : null,
                  ),
                  const Text('استماع مستمر', style: TextStyle(fontSize: 12)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'يعتمد التعرف على خدمة الكلام وإعدادات جهازك',
                      style: TextStyle(
                        fontSize: 10,
                        color: scheme.onSurfaceVariant,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            // بوابة كلمة السحرية: لا يمرّ أمر إلا إن بدأ بالعبارة —
            // حماية من ملء الحقل بكلام المحيط في الوضع المستمر.
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
              child: Row(
                children: [
                  Switch(
                    value: _wakeWordEnabled,
                    onChanged: _voiceEnabled
                        ? (v) {
                            setState(() {
                              _wakeWordEnabled = v;
                              if (!v) _wakeHint = '';
                            });
                            context.read<SettingsProvider>().updateVoiceOptions(
                              wakeWord: v,
                            );
                          }
                        : null,
                  ),
                  // v0.3.16: العبارة المعروضة هي المخصصة الحالية لا الثابتة.
                  Text(
                    'كلمة السحرية «${_wake.wakePhrase}»',
                    style: const TextStyle(fontSize: 12),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'لا يمرّ أمر إلا إذا بدأ بالعبارة — يحمي الوضع المستمر',
                      style: TextStyle(
                        fontSize: 10,
                        color: scheme.onSurfaceVariant,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            // توجيه البوابة: يظهر عند رفض أمر أو انتظار الأمر بعد العبارة.
            if (_wakeHint.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 2,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.record_voice_over_rounded,
                      size: 14,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _wakeHint,
                        style: TextStyle(fontSize: 11.5, color: scheme.primary),
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                children: [
                  // بطاقة الأمر المقترح.
                  if (_showCommandHint && _intent != null)
                    Card(
                      color: scheme.primaryContainer.withValues(alpha: 0.4),
                      margin: const EdgeInsets.only(bottom: 10),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.auto_awesome_rounded,
                                  size: 18,
                                  color: scheme.primary,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _intent!.kind == IntentKind.repeatLast
                                      ? 'فهمت أمر تكرار آخر فاتورة'
                                      : _intent!.kind ==
                                            IntentKind.repeatLastForClient
                                      ? 'فهمت أمر تكرار فاتورة العميل'
                                      : 'فهمت أمر إنشاء فاتورة',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            if (_intent!.kind == IntentKind.repeatLast ||
                                _intent!.kind ==
                                    IntentKind.repeatLastForClient) ...[
                              if (_intent!.clientName.isNotEmpty)
                                Text('العميل: ${_intent!.clientName}'),
                              const Text(
                                'سأفتح المحرر بأسطر آخر فاتورة كمسودة بلا حفظ.',
                                style: TextStyle(fontSize: 12),
                              ),
                            ] else ...[
                              if (_intent!.clientName.isNotEmpty)
                                Text('العميل: ${_intent!.clientName}'),
                              for (final l in _intent!.lines)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 2,
                                  ),
                                  child: Text(
                                    '• ${l.quantity} ${l.unit.isEmpty ? '' : '${l.unit} من '}${l.itemName}'
                                    '${l.price != null ? ' بسعر ${l.price}' : ''}',
                                  ),
                                ),
                              if (_intent!.vatRate == 0)
                                const Text('• بدون ضريبة'),
                              if (_intent!.discount != null)
                                Text('• خصم ${_intent!.discount}'),
                            ],
                            if (_intent!.hasUncertain &&
                                _intent!.kind == IntentKind.createInvoice)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  'بعض الحقول غير مؤكدة — راجعها في المحرر قبل الحفظ',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: scheme.tertiary,
                                  ),
                                ),
                              ),
                            const SizedBox(height: 10),
                            FilledButton.icon(
                              onPressed: _executeIntent,
                              icon: const Icon(Icons.arrow_back_rounded),
                              label: Text(
                                _intent!.kind == IntentKind.repeatLast ||
                                        _intent!.kind ==
                                            IntentKind.repeatLastForClient
                                    ? 'فتح آخر فاتورة معبأة في المحرر'
                                    : 'فتح الفاتورة معبأة في المحرر',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  // نتائج البحث.
                  if (_results.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                        'نتائج البحث (${_results.length})',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    for (final r in _results.take(20))
                      Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        child: ListTile(
                          dense: true,
                          leading: CircleAvatar(
                            radius: 16,
                            backgroundColor: scheme.primaryContainer.withValues(
                              alpha: 0.6,
                            ),
                            child: Icon(
                              _kindIcon(r.kind),
                              size: 16,
                              color: scheme.primary,
                            ),
                          ),
                          title: Text(r.title),
                          subtitle: Text(
                            '${r.kind.label} — ${r.subtitle}',
                            style: Theme.of(context).textTheme.bodySmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: r.amount != null
                              ? Text(
                                  GlobalSearchEngine.fmtAmount(r.amount!),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                )
                              : null,
                          onTap: () => _openResult(r),
                        ),
                      ),
                  ],
                  // حالات فارغة مفيدة.
                  if (_query.text.trim().isNotEmpty &&
                      _results.isEmpty &&
                      !_showCommandHint)
                    Padding(
                      padding: const EdgeInsets.only(top: 30),
                      child: Column(
                        children: [
                          Icon(
                            Icons.search_off_rounded,
                            size: 44,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'لا نتائج مطابقة',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'جرّب: رقم فاتورة، اسم عميل، اسم صنف، أو اكتب أمراً '
                            'مثل: أنشئ فاتورة لأحمد، 5 كيلو أرز بسعر 20',
                            style: Theme.of(context).textTheme.bodySmall,
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  if (_query.text.trim().isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 30),
                      child: Column(
                        children: [
                          Icon(
                            Icons.terminal_rounded,
                            size: 44,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'مركز الأوامر',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'ابحث في كل بياناتك أو اكتب أوامر عربية طبيعية.\n'
                            'أمثلة:\n'
                            '• FTR-0012\n'
                            '• مؤسسة النور\n'
                            '• سكر\n'
                            '• أنشئ فاتورة لمحمد، 10 كراتين سكر بسعر 120، بدون ضريبة',
                            style: Theme.of(context).textTheme.bodySmall,
                            textAlign: TextAlign.center,
                          ),
                        ],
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

  IconData _kindIcon(SearchKind kind) {
    switch (kind) {
      case SearchKind.doc:
        return Icons.receipt_long_rounded;
      case SearchKind.item:
        return Icons.inventory_2_rounded;
      case SearchKind.client:
        return Icons.person_rounded;
      case SearchKind.supplier:
        return Icons.local_shipping_rounded;
      case SearchKind.payment:
        return Icons.payments_rounded;
      case SearchKind.expense:
        return Icons.money_off_csred_rounded;
      case SearchKind.note:
        return Icons.notes_rounded;
    }
  }
}
