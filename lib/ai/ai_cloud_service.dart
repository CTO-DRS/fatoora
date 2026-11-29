import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../security/api_key_vault.dart';
import 'ai_provider_kind.dart';

class AiProviderException implements Exception {
  const AiProviderException(this.message);
  final String message;
  @override
  String toString() => message;
}

class AiHttpResponse {
  const AiHttpResponse({required this.statusCode, required this.body});
  final int statusCode;
  final String body;
}

abstract interface class AiHttpTransport {
  Future<AiHttpResponse> post(
    Uri uri, {
    required Map<String, String> headers,
    required String body,
  });
}

/// اتصال HTTPS محدود بزمن وحجم استجابة، ويرفض إعادة التوجيه حتى لا يُرسل
/// ترويسه المفتاح إلى مضيف آخر.
class IoAiHttpTransport implements AiHttpTransport {
  const IoAiHttpTransport();

  static const int _maxResponseBytes = 1024 * 1024;

  @override
  Future<AiHttpResponse> post(
    Uri uri, {
    required Map<String, String> headers,
    required String body,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..idleTimeout = const Duration(seconds: 15);
    try {
      final request = await client
          .postUrl(uri)
          .timeout(const Duration(seconds: 15));
      request.followRedirects = false;
      request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      for (final entry in headers.entries) {
        request.headers.set(entry.key, entry.value);
      }
      request.write(body);
      final response = await request.close().timeout(
        const Duration(seconds: 30),
      );
      if (response.contentLength > _maxResponseBytes) {
        throw const AiProviderException('استجابة المزود أكبر من الحد المسموح');
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 30))) {
        if (bytes.length + chunk.length > _maxResponseBytes) {
          throw const AiProviderException(
            'استجابة المزود أكبر من الحد المسموح',
          );
        }
        bytes.addAll(chunk);
      }
      return AiHttpResponse(
        statusCode: response.statusCode,
        body: utf8.decode(bytes, allowMalformed: true),
      );
    } on TimeoutException {
      throw const AiProviderException('انتهت مهلة اتصال المزود');
    } on AiProviderException {
      rethrow;
    } catch (_) {
      throw const AiProviderException('تعذر الاتصال بالمزود المختار');
    } finally {
      client.close(force: true);
    }
  }
}

/// يستخدم الذكاء السحابي لشرح إجابة حُسبت محلياً فقط؛ لا يحلل قاعدة
/// البيانات ولا يقرر مبالغ أو أسعاراً. يحتاج userApproved=true لكل طلب.
class AiCloudService {
  AiCloudService({required this.vault, AiHttpTransport? transport})
    : _transport = transport ?? const IoAiHttpTransport();

  final ApiKeyVault vault;
  final AiHttpTransport _transport;

  static String buildPrompt({
    required String question,
    required String localAnswer,
  }) {
    return 'أنت مساعد شرح لغوي لدفتر محاسبي محلي. استخدم فقط السؤال والإجابة '
        'المحسوبة أدناه. لا تحسب ولا تعدّل أي مبلغ أو رقم أو تاريخ أو نسبة، '
        'ولا تضف أسماء أو وقائع جديدة. إذا ذكرت الإجابة المحلية نقصاً في '
        'البيانات، فحافظ على هذا النقص. أعد شرحاً عربياً موجزاً بلا أرقام '
        'أو مبالغ أو نسب.\n\n'
        'سؤال المستخدم:\n${question.trim()}\n\n'
        'الإجابة المحسوبة داخل الجهاز:\n${localAnswer.trim()}';
  }

  Future<String> explain({
    required AiProviderKind provider,
    required String model,
    required String question,
    required String localAnswer,
    required bool userApproved,
  }) async {
    if (!userApproved) {
      throw const AiProviderException('يلزم إذن صريح قبل الإرسال الخارجي');
    }
    if (question.trim().isEmpty || localAnswer.trim().isEmpty) {
      throw const AiProviderException('لا توجد إجابة محلية كافية لشرحها');
    }
    final modelId = model.trim();
    final validModel = provider == AiProviderKind.gemini
        ? RegExp(r'^[A-Za-z0-9._-]{1,80}$').hasMatch(modelId)
        : RegExp(r'^[A-Za-z0-9._:/-]{1,160}$').hasMatch(modelId);
    if (!validModel) {
      throw const AiProviderException('معرّف نموذج غير صالح أو غير مضبوط');
    }
    final prompt = buildPrompt(question: question, localAnswer: localAnswer);
    if (prompt.length > 6000) {
      throw const AiProviderException(
        'النص طويل؛ اختصر السؤال أو الإجابة أولاً',
      );
    }

    // تُقرأ بيانات الاعتماد بعد التحقق من الموافقة، ولا تُسجّل أو تحفظ في
    // SharedPreferences. تظل في ذاكرة العملية مدة هذا الطلب فقط.
    final key = await vault.readKey(provider);
    if (key == null || key.trim().isEmpty) {
      throw const AiProviderException('لا يوجد مفتاح محفوظ لهذا المزود');
    }
    if (key.contains('\n') || key.contains('\r')) {
      throw const AiProviderException('مفتاح API المخزن غير صالح؛ أعد إدخاله');
    }

    final uri = provider == AiProviderKind.gemini
        ? Uri.https(
            'generativelanguage.googleapis.com',
            '/v1beta/models/$modelId:generateContent',
          )
        : Uri.https('openrouter.ai', '/api/v1/chat/completions');
    final headers = provider == AiProviderKind.gemini
        ? <String, String>{'x-goog-api-key': key}
        : <String, String>{'Authorization': 'Bearer $key'};
    final requestBody = provider == AiProviderKind.gemini
        ? jsonEncode({
            'contents': [
              {
                'role': 'user',
                'parts': [
                  {'text': prompt},
                ],
              },
            ],
            'generationConfig': {'temperature': 0.1, 'maxOutputTokens': 256},
          })
        : jsonEncode({
            'model': modelId,
            'messages': [
              {'role': 'user', 'content': prompt},
            ],
            'temperature': 0.1,
            'max_tokens': 256,
            'stream': false,
          });

    final response = await _transport.post(
      uri,
      headers: headers,
      body: requestBody,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      // لا نعيد نص خطأ المزود؛ فقد يتضمن تفاصيل الطلب أو اعتماداته.
      throw AiProviderException(
        'رفض المزود الطلب (HTTP ${response.statusCode})؛ تحقق من المفتاح والنموذج وحصة حسابك.',
      );
    }
    final decoded = _decodeJson(response.body);
    final text = provider == AiProviderKind.gemini
        ? _geminiText(decoded)
        : _openRouterText(decoded);
    if (text.isEmpty) {
      throw const AiProviderException('لم يُرجع المزود شرحاً نصياً');
    }
    // تبقى الأرقام والمبالغ المعروضة مرجعاً للإجابة المحلية فقط.
    if (RegExp(r'[0-9٠-٩]').hasMatch(text)) {
      throw const AiProviderException(
        'رُفض الشرح السحابي لأنه أعاد أرقاماً؛ استخدم الإجابة المحلية الدقيقة.',
      );
    }
    return text;
  }

  Object? _decodeJson(String body) {
    try {
      return jsonDecode(body);
    } catch (_) {
      throw const AiProviderException('استجابة غير مفهومة من المزود');
    }
  }

  String _geminiText(Object? decoded) {
    if (decoded is! Map<String, dynamic>) return '';
    final candidates = decoded['candidates'];
    if (candidates is! List || candidates.isEmpty) return '';
    final content = candidates.first is Map
        ? candidates.first['content']
        : null;
    final parts = content is Map ? content['parts'] : null;
    if (parts is! List) return '';
    return parts
        .whereType<Map>()
        .map((part) => part['text'])
        .whereType<String>()
        .join('\n')
        .trim();
  }

  String _openRouterText(Object? decoded) {
    if (decoded is! Map<String, dynamic>) return '';
    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty) return '';
    final message = choices.first is Map ? choices.first['message'] : null;
    final content = message is Map ? message['content'] : null;
    return content is String ? content.trim() : '';
  }
}
