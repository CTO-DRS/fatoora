import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/ai/ai_cloud_service.dart';
import 'package:fatoora/ai/ai_provider_kind.dart';
import 'package:fatoora/security/api_key_vault.dart';

class _FakeVault implements ApiKeyVault {
  String? key = 'test-secret-key';
  int reads = 0;

  @override
  Future<void> deleteKey(AiProviderKind provider) async => key = null;
  @override
  Future<bool> hasKey(AiProviderKind provider) async => key != null;
  @override
  Future<String?> readKey(AiProviderKind provider) async {
    reads++;
    return key;
  }

  @override
  Future<void> writeKey(AiProviderKind provider, String key) async =>
      this.key = key;
}

class _FakeTransport implements AiHttpTransport {
  _FakeTransport(this.response);
  final AiHttpResponse response;
  Uri? uri;
  Map<String, String>? headers;
  String? body;
  int calls = 0;

  @override
  Future<AiHttpResponse> post(
    Uri uri, {
    required Map<String, String> headers,
    required String body,
  }) async {
    this.uri = uri;
    this.headers = headers;
    this.body = body;
    calls++;
    return response;
  }
}

void main() {
  const question = 'ما تفسير اتجاه المبيعات؟';
  const localAnswer =
      'الإجابة المحلية: المصدر SQLite؛ لا يمكن تحديد صافي الربح.';

  test('لا يقرأ المفتاح ولا يرسل شيئاً دون موافقة', () async {
    final vault = _FakeVault();
    final transport = _FakeTransport(
      const AiHttpResponse(statusCode: 200, body: '{}'),
    );
    await expectLater(
      AiCloudService(vault: vault, transport: transport).explain(
        provider: AiProviderKind.gemini,
        model: 'gemini-test',
        question: question,
        localAnswer: localAnswer,
        userApproved: false,
      ),
      throwsA(isA<AiProviderException>()),
    );
    expect(vault.reads, 0);
    expect(transport.calls, 0);
  });

  test(
    'Gemini يستخدم المضيف والمسار والترويسة الرسميين مع النص المعروض',
    () async {
      final vault = _FakeVault();
      final transport = _FakeTransport(
        const AiHttpResponse(
          statusCode: 200,
          body:
              '{"candidates":[{"content":{"parts":[{"text":"شرح موجز بلا أرقام."}]}}]}',
        ),
      );
      final text = await AiCloudService(vault: vault, transport: transport)
          .explain(
            provider: AiProviderKind.gemini,
            model: 'gemini-test',
            question: question,
            localAnswer: localAnswer,
            userApproved: true,
          );
      expect(text, 'شرح موجز بلا أرقام.');
      expect(transport.uri!.scheme, 'https');
      expect(transport.uri!.host, 'generativelanguage.googleapis.com');
      expect(transport.uri!.path, '/v1beta/models/gemini-test:generateContent');
      expect(transport.headers!['x-goog-api-key'], 'test-secret-key');
      final requestJson = jsonDecode(transport.body!) as Map<String, dynamic>;
      final contents = requestJson['contents'] as List;
      final parts = ((contents.single as Map)['parts'] as List);
      expect(
        (parts.single as Map)['text'],
        AiCloudService.buildPrompt(
          question: question,
          localAnswer: localAnswer,
        ),
      );
      expect(transport.body, isNot(contains('test-secret-key')));
    },
  );

  test('OpenRouter يستخدم Chat Completions وBearer token', () async {
    final vault = _FakeVault();
    final transport = _FakeTransport(
      const AiHttpResponse(
        statusCode: 200,
        body: '{"choices":[{"message":{"content":"شرح موجز."}}]}',
      ),
    );
    final text = await AiCloudService(vault: vault, transport: transport)
        .explain(
          provider: AiProviderKind.openRouter,
          model: 'provider/model-test',
          question: question,
          localAnswer: localAnswer,
          userApproved: true,
        );
    expect(text, 'شرح موجز.');
    expect(transport.uri!.host, 'openrouter.ai');
    expect(transport.uri!.path, '/api/v1/chat/completions');
    expect(transport.headers!['Authorization'], 'Bearer test-secret-key');
    final body = jsonDecode(transport.body!) as Map<String, dynamic>;
    expect(body['model'], 'provider/model-test');
    final messages = body['messages'] as List;
    expect(messages, hasLength(1));
    expect((messages.single as Map)['content'], contains(question));
  });

  test('يرفض أرقام الشرح السحابي كي لا يغيّر الحسابات المحلية', () async {
    final transport = _FakeTransport(
      const AiHttpResponse(
        statusCode: 200,
        body:
            '{"candidates":[{"content":{"parts":[{"text":"الإجمالي 120."}]}}]}',
      ),
    );
    await expectLater(
      AiCloudService(vault: _FakeVault(), transport: transport).explain(
        provider: AiProviderKind.gemini,
        model: 'gemini-test',
        question: question,
        localAnswer: localAnswer,
        userApproved: true,
      ),
      throwsA(isA<AiProviderException>()),
    );
  });

  test('لا يعيد نص خطأ المزود الذي قد يحتوي بيانات الطلب', () async {
    const key = 'do-not-leak-this-key';
    final vault = _FakeVault()..key = key;
    final transport = _FakeTransport(
      const AiHttpResponse(statusCode: 401, body: 'secret $key'),
    );
    try {
      await AiCloudService(vault: vault, transport: transport).explain(
        provider: AiProviderKind.openRouter,
        model: 'provider/model',
        question: question,
        localAnswer: localAnswer,
        userApproved: true,
      );
      fail('Expected AiProviderException');
    } on AiProviderException catch (error) {
      expect(error.toString(), isNot(contains(key)));
      expect(error.toString(), contains('HTTP 401'));
    }
  });
}
