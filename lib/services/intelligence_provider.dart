/// مزود الذكاء: يجسر بين محرك الذكاء (Dart خالص) وواجهة Flutter.
/// يعاد بناء التقرير تلقائياً عند أي تغيير في المستندات عبر
/// ChangeNotifierProxyProvider في main.dart، ويحتفظ بحوار المساعد،
/// وينفذ أوامر المساعد التنفيذية عبر منفذ أوامر تضبطه الواجهة.
library;

import 'package:flutter/foundation.dart';

import '../intelligence/analysis_provenance.dart';
import '../intelligence/assistant_engine.dart';
import '../intelligence/intelligence_engine.dart';
import '../intelligence/models.dart';
import '../intelligence/suggestion_engine.dart';
import '../models/invoice.dart';

/// نوع منفذ الأوامر التنفيذية: يستلم الأمر ويعيد نص النتيجة
/// (يظهر كرسالة من المساعد)، أو null إذا لم ينفذ شيئاً.
typedef AssistantActionExecutor =
    Future<String?> Function(AssistantAction action);

typedef IntelligenceAnalyzer =
    IntelligenceReport Function(List<InvoiceDoc> docs);

/// حالة الذكاء للتطبيق كله.
class IntelligenceProvider extends ChangeNotifier {
  IntelligenceProvider({IntelligenceAnalyzer? analyzer})
    : _analyzer = analyzer ?? _defaultAnalyze;

  static IntelligenceReport _defaultAnalyze(List<InvoiceDoc> docs) =>
      IntelligenceEngine.analyze(docs);

  final IntelligenceAnalyzer _analyzer;

  List<InvoiceDoc> _docs = const [];
  IntelligenceReport? _report;
  SuggestionEngine? _suggestions;
  String _fingerprint = '';
  String? _analysisError;

  /// منفذ الأوامر التنفيذية (يُضبط من main.dart).
  AssistantActionExecutor? actionExecutor;

  /// آخر أمر تنفيذي صدر من المساعد (للأوامر التي تنفذها الواجهة
  /// مباشرة مثل تصدير تقرير PDF).
  AssistantAction? _lastAction;
  AssistantAction? get lastAction => _lastAction;

  String _lastUserQuestion = '';
  String _lastLocalAnswer = '';
  String get lastUserQuestion => _lastUserQuestion;
  String get lastLocalAnswer => _lastLocalAnswer;

  void clearLastAction() {
    _lastAction = null;
  }

  /// حوار المساعد الذكي (يبدأ برسالة ترحيب).
  final List<AssistantMessage> _messages = [
    AssistantMessage(
      role: 'assistant',
      text:
          'مرحباً! أنا مساعدك الذكي في تطبيق فاتورة — أسألني عن '
          'مبيعاتك، التحصيل، التدفق النقدي المتوقع، نقاط عملائك، '
          'الأصناف التي تُباع معاً، توصيات التسعير، أو فجوات الترقيم. '
          'ويمكنك أن تأمرني: "حوّل عرض QTN-0001" أو "صدّر تقرير '
          'الذكاء". كل التحليلات تجري داخل جهازك فقط.',
      at: DateTime.now(),
    ),
  ];

  IntelligenceReport? get report => _report;
  String? get analysisError => _analysisError;
  SuggestionEngine? get suggestionEngine => _suggestions;
  List<AssistantMessage> get messages => List.unmodifiable(_messages);

  /// تصنيف الأصناف ABC الحالي (null قبل توفر البيانات).
  ItemClassReport? get classification => _report?.classification;

  /// النمط الأسبوعي الحالي (null قبل توفر البيانات).
  WeekdayPattern? get weekdayPattern => _report?.weekday;

  /// هل توجد بيانات يُمكن تحليلها؟
  bool get hasData => _docs.isNotEmpty;

  /// إعادة الحساب عند تغيّر المستندات (مع بصمة تمنع الحساب المكرر).
  void sync(List<InvoiceDoc> docs, {bool force = false}) {
    final fp = <String>[
      for (final d in docs) '${d.id}:${d.updatedAtIso ?? d.dateIso}',
    ].join('|');
    if (!force &&
        fp == _fingerprint &&
        (_report != null || _analysisError != null)) {
      return;
    }
    _fingerprint = fp;
    _docs = List<InvoiceDoc>.of(docs);
    try {
      _report = _analyzer(_docs);
      _analysisError = null;
    } catch (_) {
      _report = null;
      _analysisError =
          'تعذر تحليل البيانات المحلية. لم تتغير بياناتك؛ أعد المحاولة بعد قليل.';
    }
    try {
      _suggestions = SuggestionEngine.build(_docs);
    } catch (_) {
      _suggestions = null;
    }
    notifyListeners();
  }

  /// إعادة تشغيل التحليل يدوياً حتى إن لم تتغير بصمة البيانات.
  void retryAnalysis() => sync(_docs, force: true);

  /// اقتراحات الأصناف الذكية (آمنة دائماً — قائمة فارغة عند الخطأ).
  List<ItemSuggestion> suggestItems(String query, {int limit = 4}) {
    final engine = _suggestions;
    if (engine == null) return const [];
    try {
      return engine.suggestItems(query, limit: limit);
    } catch (_) {
      return const [];
    }
  }

  /// اقتراحات العملاء الذكية.
  List<ClientSuggestion> suggestClients(String query, {int limit = 4}) {
    final engine = _suggestions;
    if (engine == null) return const [];
    try {
      return engine.suggestClients(query, limit: limit);
    } catch (_) {
      return const [];
    }
  }

  /// تنبيه انحراف السعر عن السعر المعتاد للصنف (null = طبيعي).
  String? priceHintFor(String itemType, double enteredPrice) {
    final engine = _suggestions;
    if (engine == null) return null;
    try {
      return engine.priceHint(itemType, enteredPrice);
    } catch (_) {
      return null;
    }
  }

  /// سؤال للمساعد الذكي: يضيف رسالة المستخدم ثم الرد المحسوب محلياً،
  /// وإذا كان الرد يحمل أمراً تنفيذياً يسلمه للمنفذ المضبوط من
  /// main.dart (تحويل عرض إلى فاتورة) أو للواجهة (تصدير التقرير).
  void ask(String question) {
    final text = question.trim();
    if (text.isEmpty) return;
    _messages.add(
      AssistantMessage(role: 'user', text: text, at: DateTime.now()),
    );
    AssistantReply reply;
    try {
      reply = AssistantEngine(_report, _docs).respond(text);
    } catch (_) {
      reply = const AssistantReply(
        text:
            'حدث خطأ غير متوقع أثناء التحليل. حاول إعادة صياغة '
            'السؤال أو حدِّث البيانات من الشاشة الرئيسية.',
      );
    }
    _lastAction = reply.action;
    final responseText = reply.action == null
        ? '${reply.text}\n\n${AnalysisProvenance.fromDocuments(_docs, generatedAt: _report?.generatedAt).sourceNote}'
        : reply.text;
    if (reply.action == null) {
      _lastUserQuestion = text;
      _lastLocalAnswer = responseText;
    }
    _messages.add(
      AssistantMessage(
        role: 'assistant',
        text: responseText,
        at: DateTime.now(),
      ),
    );
    notifyListeners();
    if (reply.action != null) {
      _runAction(reply.action!);
    }
  }

  /// إلحاق شرح سحابي تكميلي كسطر منفصل، مع بقاء الرد المحلي كما هو.
  void appendSupplementaryExplanation(String provider, String text) {
    final explanation = text.trim();
    if (explanation.isEmpty) return;
    _messages.add(
      AssistantMessage(
        role: 'assistant',
        text: 'شرح تكميلي من $provider (غير حسابي):\n$explanation',
        at: DateTime.now(),
      ),
    );
    notifyListeners();
  }

  /// تنفيذ الأمر عبر المنفذ الخارجي وإضافة نتيجته إلى الحوار.
  Future<void> _runAction(AssistantAction action) async {
    if (action.type != AssistantActionType.convertQuote) {
      return; // أوامر الواجهة (تقرير PDF) تنفذ من شاشة الذكاء.
    }
    final exec = actionExecutor;
    if (exec == null) return;
    String? result;
    try {
      result = await exec(action);
    } catch (_) {
      result = null;
    }
    if (result == null || result.isEmpty) return;
    _messages.add(
      AssistantMessage(role: 'assistant', text: result, at: DateTime.now()),
    );
    notifyListeners();
  }
}
