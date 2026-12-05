part of '../intelligence_screen.dart';

/// تبويب المساعد الذكي: تمرير السؤال إلى المحرك
/// [askAssistantQuestionForUi]، حالة الدردشة [_AssistantTabState]،
/// وفقاعات الرسائل — منقول حرفياً من الملف الأصلي.

/// يمرر السؤال إلى المحرك ويستهلك الأمر مرة واحدة حتى تعمل الأسئلة
/// المكتوبة والشرائح السريعة بالطريقة نفسها.
AssistantAction? askAssistantQuestionForUi(
  IntelligenceProvider intelligence,
  String question,
) {
  intelligence.ask(question);
  final action = intelligence.lastAction;
  intelligence.clearLastAction();
  return action;
}

// ==================== تبويب المساعد ====================

class _AssistantTab extends StatefulWidget {
  const _AssistantTab();

  @override
  State<_AssistantTab> createState() => _AssistantTabState();
}

class _AssistantTabState extends State<_AssistantTab> {
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  int _lastCount = 0;
  bool _cloudBusy = false;

  @override
  void dispose() {
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _askAndHandle(String question) {
    final intel = context.read<IntelligenceProvider>();
    final action = askAssistantQuestionForUi(intel, question);
    if (action == null) return;
    // الأوامر التنفيذية للواجهة تنفذ مباشرة بعد رد المساعد.
    if (action.type == AssistantActionType.weeklyReport) {
      _exportWeeklyReport(context);
    } else if (action.type == AssistantActionType.openReports) {
      // فتح مركز التقارير من main.dart.
      // ignore: use_build_context_synchronously
      IntelligenceNavigator.openReports(context);
    } else if (action.type == AssistantActionType.openStatement) {
      // ignore: use_build_context_synchronously
      IntelligenceNavigator.openStatement(context, action.customer);
    }
  }

  void _send() {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty) return;
    _inputCtrl.clear();
    _askAndHandle(text);
  }

  Future<void> _requestCloudExplanation() async {
    final intel = context.read<IntelligenceProvider>();
    final question = intel.lastUserQuestion;
    final localAnswer = intel.lastLocalAnswer;
    if (question.isEmpty || localAnswer.isEmpty) return;

    const vault = AndroidKeystoreApiKeyVault();
    final settings = AiSettingsRepository(vault: vault);
    late final AiProviderKind provider;
    late final String model;
    try {
      provider = await settings.selectedProvider();
      model = await settings.modelFor(provider);
      if (model.trim().isEmpty) {
        _showCloudMessage('أدخل معرّف النموذج من الإعدادات أولاً.');
        return;
      }
      if (!await settings.hasKey(provider)) {
        _showCloudMessage('احفظ مفتاح API لهذا المزود من الإعدادات أولاً.');
        return;
      }
    } catch (_) {
      _showCloudMessage('إعداد المزود غير متاح؛ تحقق من دعم Android Keystore.');
      return;
    }

    final payload = AiCloudService.buildPrompt(
      question: question,
      localAnswer: localAnswer,
    );
    if (payload.length > 6000) {
      _showCloudMessage('النص طويل؛ اختصر السؤال أو الإجابة قبل الإرسال.');
      return;
    }
    final consent = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('إرسال إلى ${provider.label}؟'),
        content: SizedBox(
          width: 520,
          height: 420,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'المزود: ${provider.label} — النموذج: $model\n\n'
                'سيُرسل النص التالي كما هو عبر الإنترنت لشرح الإجابة المحلية. '
                'يتضمن سؤالك والإجابة ومصدرها، وقد تحتوي بياناتك على معلومات '
                'تجارية. لا تُرسل المفتاح ضمن النص، لكنه يُستخدم للتوثيق. '
                'قد يفرض المزود رسوماً.',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(dialogContext).colorScheme.error,
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: Theme.of(dialogContext).colorScheme.outlineVariant,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      payload,
                      textDirection: TextDirection.rtl,
                      style: const TextStyle(fontSize: 11.5, height: 1.4),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('أوافق، أرسل هذا النص'),
          ),
        ],
      ),
    );
    if (consent != true || !mounted) return;

    setState(() => _cloudBusy = true);
    try {
      final explanation = await AiCloudService(vault: vault).explain(
        provider: provider,
        model: model,
        question: question,
        localAnswer: localAnswer,
        userApproved: true,
      );
      if (!mounted) return;
      intel.appendSupplementaryExplanation(provider.label, explanation);
    } on AiProviderException catch (error) {
      _showCloudMessage(error.message);
    } catch (_) {
      _showCloudMessage('تعذر طلب الشرح التكميلي.');
    } finally {
      if (mounted) setState(() => _cloudBusy = false);
    }
  }

  void _showCloudMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtrl.hasClients) return;
      _scrollCtrl.animateTo(
        _scrollCtrl.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final intel = context.watch<IntelligenceProvider>();
    final messages = intel.messages;
    if (messages.length != _lastCount) {
      _lastCount = messages.length;
      _scrollToBottom();
    }
    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            controller: _scrollCtrl,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            itemCount: messages.length,
            itemBuilder: (context, i) => _MessageBubble(message: messages[i]),
          ),
        ),
        // أسئلة سريعة جاهزة.
        SizedBox(
          height: 42,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              for (final q in AssistantEngine.quickQuestions)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: ActionChip(
                    label: Text(q, style: const TextStyle(fontSize: 11.5)),
                    onPressed: () => _askAndHandle(q),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: OutlinedButton.icon(
              onPressed:
                  _cloudBusy ||
                      intel.lastUserQuestion.isEmpty ||
                      intel.lastLocalAnswer.isEmpty
                  ? null
                  : _requestCloudExplanation,
              icon: _cloudBusy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.cloud_outlined, size: 18),
              label: const Text('شرح تكميلي سحابي'),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _inputCtrl,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: AppTheme.fieldOf(
                      context,
                      'اسأل عن مبيعاتك أو التحصيل أو التنبؤ...',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _send,
                  icon: const Icon(Icons.send_rounded),
                  tooltip: 'إرسال السؤال',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message});

  final AssistantMessage message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isUser = message.isUser;
    return Align(
      alignment: isUser
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.82,
        ),
        decoration: BoxDecoration(
          color: isUser ? scheme.primary : scheme.surface,
          borderRadius: BorderRadiusDirectional.only(
            topStart: Radius.circular(isUser ? 16 : 4),
            topEnd: Radius.circular(isUser ? 4 : 16),
            bottomStart: const Radius.circular(16),
            bottomEnd: const Radius.circular(16),
          ),
          border: isUser ? null : Border.all(color: scheme.outlineVariant),
        ),
        child: SelectableText(
          message.text,
          style: TextStyle(
            fontSize: 12.8,
            height: 1.45,
            color: isUser ? Colors.white : scheme.onSurface,
          ),
        ),
      ),
    );
  }
}
