/// ورقة الملاحظات الصوتية (البند 13 — إضافات).
///
/// قائمة الملاحظات المحفوظة للمرجع + إضافة جديدة بالإيماء أو
/// الصوت: التعرف عبر speech_to_text بمحرك النظام — يعمل على الجهاز
/// دون إنترنت في معظم الأجهزة، بلا أي خدمة مدفوعة. النص قابل
/// للتحرير قبل الحفظ، والحفظ عبر VoiceNoteService داخل guardWrite.
/// ألوان النعناعي #12B886 والتيل #0F766E فقط، بلا ذهبي.
library;

import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../services/voice_note_service.dart';
import '../voice/voice_note_engine.dart';

/// فتح ورقة ملاحظات مرجع (عميل أو مستند).
Future<void> showVoiceNotesSheet(
  BuildContext context, {
  required VoiceNoteRefType refType,
  required String refKey,
  required String refTitle,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _VoiceNotesSheet(
      refType: refType,
      refKey: refKey,
      refTitle: refTitle,
    ),
  );
}

class _VoiceNotesSheet extends StatefulWidget {
  const _VoiceNotesSheet({
    required this.refType,
    required this.refKey,
    required this.refTitle,
  });

  final VoiceNoteRefType refType;
  final String refKey;
  final String refTitle;

  @override
  State<_VoiceNotesSheet> createState() => _VoiceNotesSheetState();
}

class _VoiceNotesSheetState extends State<_VoiceNotesSheet> {
  static const Color mint = Color(0xFF12B886);
  static const Color teal = Color(0xFF0F766E);

  final VoiceNoteService _service = VoiceNoteService.instance;
  final TextEditingController _textController = TextEditingController();
  final stt.SpeechToText _speech = stt.SpeechToText();

  bool _loading = true;
  bool _saving = false;
  bool _listening = false;
  bool _speechReady = false;
  String? _speechError;
  List<VoiceNoteRecord> _notes = const [];

  @override
  void initState() {
    super.initState();
    // تفعيل زر الحفظ فور وجود نص — الإدخال اليدوي لا يعيد بناء
    // الورقة تلقائياً فيقرأ الزر نصاً فارغاً دائماً بلا هذا المستمع.
    _textController.addListener(() {
      if (mounted) setState(() {});
    });
    _reload();
  }

  @override
  void dispose() {
    _textController.dispose();
    _stopListening();
    super.dispose();
  }

  Future<void> _reload() async {
    final notes = await _service.loadFor(widget.refType, widget.refKey);
    if (!mounted) return;
    setState(() {
      _notes = notes;
      _loading = false;
    });
  }

  /// بدء الاستماع الصوتي — المحرك محلي على الجهاز، وكل فشل يعرض
  /// رسالة عربية واضحة ولا يكسر الورقة.
  Future<void> _startListening() async {
    setState(() {
      _speechError = null;
      _listening = true;
    });
    try {
      _speechReady = await _speech.initialize(
        onError: (e) {
          if (!mounted) return;
          setState(() {
            _listening = false;
            _speechError = 'تعذر الاستماع — أعد المحاولة';
          });
        },
        onStatus: (status) {
          if (!mounted) return;
          if (status == 'done' || status == 'notListening') {
            setState(() => _listening = false);
          }
        },
      );
      if (!_speechReady) {
        if (!mounted) return;
        setState(() {
          _listening = false;
          _speechError =
              'التعرف الصوتي غير متاح على هذا الجهاز — اكتب الملاحظة يدوياً';
        });
        return;
      }
      await _speech.listen(
        onResult: (result) {
          if (!mounted) return;
          setState(() {
            _textController.text = result.recognizedWords;
          });
        },
        localeId: 'ar',
        listenOptions: stt.SpeechListenOptions(
          cancelOnError: true,
          partialResults: true,
          listenMode: stt.ListenMode.dictation,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _listening = false;
        _speechError = 'تعذر تشغيل الميكروفون — تحقق من الإذن أو اكتب يدوياً';
      });
    }
  }

  Future<void> _stopListening() async {
    try {
      await _speech.stop();
    } catch (_) {
      // أمان تام.
    }
  }

  Future<void> _save() async {
    final text = _textController.text.trim();
    if (text.isEmpty) return;
    setState(() => _saving = true);
    await _stopListening();
    // يُلتقط قبل أي انتظار — الشاشة قد تُغلق أثناء الحفظ أو التحديث.
    final messenger = ScaffoldMessenger.of(context);
    final saved = await _service.addText(
      refType: widget.refType,
      refKey: widget.refKey,
      text: text,
    );
    if (!mounted) return;
    if (saved != null) {
      _textController.clear();
      setState(() => _saving = false);
      await _reload();
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(content: Text('حُفظت الملاحظة على هذا الجهاز')),
      );
    } else {
      setState(() => _saving = false);
      messenger.showSnackBar(
        const SnackBar(
          content: Text('تعذر حفظ الملاحظة — تحقق من النص وحاول مجدداً'),
        ),
      );
    }
  }

  Future<void> _delete(VoiceNoteRecord note) async {
    if (note.id == null) return;
    await _service.delete(note.id!);
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        constraints: const BoxConstraints(maxHeight: 560),
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.graphic_eq_rounded,
                  color: mint,
                  size: 22,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'ملاحظات صوتية — ${widget.refTitle}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'التعرف الصوتي على الجهاز بمحرك النظام — بلا إنترنت وبلا '
              'خدمة مدفوعة، ولا يُرسل شيء خارج الهاتف',
              style: TextStyle(
                fontSize: 11,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _textController,
              maxLines: 3,
              decoration: InputDecoration(
                hintText: 'اكتب أو انطق الملاحظة…',
                border: const OutlineInputBorder(),
                suffixIcon: _listening
                    ? IconButton(
                        tooltip: 'إيقاف الاستماع',
                        icon: Icon(Icons.stop_circle_rounded, color: teal),
                        onPressed: () async {
                          await _stopListening();
                          if (mounted) setState(() => _listening = false);
                        },
                      )
                    : IconButton(
                        tooltip: 'استماع',
                        icon: const Icon(Icons.mic_rounded),
                        color: mint,
                        onPressed: _listening ? null : _startListening,
                      ),
              ),
            ),
            if (_speechError != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _speechError!,
                  style: const TextStyle(fontSize: 11.5, color: Color(0xFFD97706)),
                ),
              ),
            if (_listening)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'أستمع إليك… انطق الملاحظة ثم اضغط الإيقاف',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: teal),
                onPressed:
                    _saving || _textController.text.trim().isEmpty
                    ? null
                    : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.check_rounded, size: 18),
                label: const Text('حفظ الملاحظة'),
              ),
            ),
            const Divider(height: 24),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _notes.isEmpty
                  ? Center(
                      child: Text(
                        'لا ملاحظات بعد — أضف أول ملاحظة بالصوت أو بالكتابة',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: _notes.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final note = _notes[index];
                        return Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: mint.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.note_rounded,
                                size: 16,
                                color: teal,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      note.createdAtIso,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    SelectableText(
                                      note.text,
                                      style: const TextStyle(fontSize: 12.5),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'حذف',
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 18,
                                ),
                                onPressed: () => _delete(note),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
