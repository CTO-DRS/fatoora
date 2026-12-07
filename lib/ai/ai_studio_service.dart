/// خدمة الذكاء الاصطناعي المجانية لبطاقات المنتج (عبر Worker على Cloudflare):
/// تحسين صورة المنتج + اقتراح نصوص عربية. المفتاح الحقيقي لا يوجد في التطبيق؛
/// الوسيط يطبّق حدوداً يومية. أي فشل (بلا نت، حد اليوم) يرجع نتيجة صريحة
/// ويبقى التركيب الحالي بالإطار يعمل.
library;

import '../scanning/scanned_doc.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

const String kAiBaseUrl = 'https://fatoora-ai.nexus-link.workers.dev';

/// مفتاح خفيف لمنع الاستخدام العشوائي؛ الحماية الفعلية هي الحدود اليومية.
const String kAiAppKey = 'zKGu0haq3GYbAbOzx5HWhzbH';

enum AiPhotoMode { scene, studio }

enum AiFailure { offline, quota, unavailable, badInput }

class AiResult<T> {
  const AiResult.ok(this.value) : failure = null;
  const AiResult.fail(this.failure) : value = null;
  final T? value;
  final AiFailure? failure;
  bool get ok => value != null;

  String get messageAr => switch (failure) {
    AiFailure.offline => 'لا يوجد اتصال بالإنترنت — بقيت الصورة الأصلية',
    AiFailure.quota =>
      'انتهى رصيد الذكاء المجاني اليوم — جرّب غداً، الصورة الأصلية باقية',
    AiFailure.badInput => 'تعذر تجهيز الصورة للذكاء الاصطناعي',
    _ => 'الخدمة غير متاحة الآن — بقيت الصورة الأصلية',
  };
}

class AiTextSuggestion {
  const AiTextSuggestion({
    required this.tagline,
    required this.highlights,
    required this.features,
  });
  final String tagline;
  final List<String> highlights;
  final List<String> features;
}

class AiProductGuess {
  const AiProductGuess({
    required this.name,
    required this.category,
    required this.description,
  });
  final String name;
  final String category;
  final String description;
}

class AiChatMessage {
  const AiChatMessage({required this.fromUser, required this.text});
  final bool fromUser;
  final String text;
}

class AiChatTurn {
  const AiChatTurn({
    required this.reply,
    required this.fields,
    this.done = false,
  });
  final String reply;
  final Map<String, Object?> fields;
  final bool done;
}

abstract class AiTransport {
  /// يرجع (رمز الحالة، النص). يرمي SocketException عند انقطاع الشبكة.
  Future<(int, String)> post(
    String path,
    String body,
    Map<String, String> headers,
  );
}

class HttpAiTransport implements AiTransport {
  HttpAiTransport({this.baseUrl = kAiBaseUrl});
  final String baseUrl;

  @override
  Future<(int, String)> post(
    String path,
    String body,
    Map<String, String> headers,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client
          .openUrl('POST', Uri.parse('$baseUrl$path'))
          .timeout(const Duration(seconds: 20));
      headers.forEach(req.headers.set);
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(body));
      final res = await req.close().timeout(const Duration(seconds: 90));
      final text = await res.transform(utf8.decoder).join();
      return (res.statusCode, text);
    } finally {
      client.close(force: true);
    }
  }
}

class AiStudioService {
  AiStudioService({AiTransport? transport, this.installId})
    : _t = transport ?? HttpAiTransport();

  final AiTransport _t;
  String? installId;

  static const String _installKey = 'ai_install_id_v1';

  Future<String> _install() async {
    if (installId != null) return installId!;
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString(_installKey);
    if (id == null || id.length < 8) {
      final r = Random.secure();
      id = List.generate(24, (_) => r.nextInt(36).toRadixString(36)).join();
      await prefs.setString(_installKey, id);
    }
    return installId = id;
  }

  /// يصغّر الصورة إلى 768 بكسل كحد أقصى ويشفّرها JPEG (حد الوسيط 1.5 ميجابايت).
  static Uint8List? prepare(Uint8List bytes) {
    try {
      final decoded = img.decodeImage(bytes);
      if (decoded == null) return null;
      final longest = decoded.width > decoded.height
          ? decoded.width
          : decoded.height;
      final scaled = longest > 768
          ? img.copyResize(
              decoded,
              width: decoded.width >= decoded.height ? 768 : null,
              height: decoded.height > decoded.width ? 768 : null,
            )
          : decoded;
      return Uint8List.fromList(img.encodeJpg(scaled, quality: 88));
    } catch (_) {
      return null;
    }
  }

  Future<AiResult<Uint8List>> enhancePhoto(
    Uint8List photo,
    AiPhotoMode mode,
  ) async {
    final small = prepare(photo);
    if (small == null || small.length > 1400000) {
      return const AiResult.fail(AiFailure.badInput);
    }
    try {
      final (code, text) = await _t.post(
        '/v1/studio',
        jsonEncode({
          'mode': mode == AiPhotoMode.scene ? 'scene' : 'studio',
          'image': base64.encode(small),
          'type': 'jpeg',
        }),
        {'x-app-key': kAiAppKey, 'x-install': await _install()},
      );
      if (code == 429) return const AiResult.fail(AiFailure.quota);
      if (code != 200) return const AiResult.fail(AiFailure.unavailable);
      final m = jsonDecode(text) as Map<String, dynamic>;
      final out = base64.decode(m['image'] as String);
      if (out.length < 100) return const AiResult.fail(AiFailure.unavailable);
      return AiResult.ok(Uint8List.fromList(out));
    } on SocketException {
      return const AiResult.fail(AiFailure.offline);
    } catch (_) {
      return const AiResult.fail(AiFailure.unavailable);
    }
  }

  Future<AiResult<AiTextSuggestion>> suggestText({
    required String name,
    String category = '',
  }) async {
    if (name.trim().isEmpty) return const AiResult.fail(AiFailure.badInput);
    try {
      final (code, text) = await _t.post(
        '/v1/suggest',
        jsonEncode({'name': name.trim(), 'category': category.trim()}),
        {'x-app-key': kAiAppKey, 'x-install': await _install()},
      );
      if (code == 429) return const AiResult.fail(AiFailure.quota);
      if (code != 200) return const AiResult.fail(AiFailure.unavailable);
      final m = jsonDecode(text) as Map<String, dynamic>;
      List<String> list(Object? v, int max) => v is List
          ? v
                .whereType<String>()
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .take(max)
                .toList()
          : <String>[];
      final s = AiTextSuggestion(
        tagline: (m['tagline'] as String? ?? '').trim(),
        highlights: list(m['highlights'], 3),
        features: list(m['features'], 4),
      );
      if (s.tagline.isEmpty && s.highlights.isEmpty && s.features.isEmpty) {
        return const AiResult.fail(AiFailure.unavailable);
      }
      return AiResult.ok(s);
    } on SocketException {
      return const AiResult.fail(AiFailure.offline);
    } catch (_) {
      return const AiResult.fail(AiFailure.unavailable);
    }
  }

  /// يتعرف على المنتج من صورته (نموذج رؤية مجاني): اسم وتصنيف ووصف كاقتراح فقط.
  Future<AiResult<AiProductGuess>> describePhoto(Uint8List photo) async {
    final small = prepare(photo);
    if (small == null || small.length > 1400000) {
      return const AiResult.fail(AiFailure.badInput);
    }
    try {
      final (code, text) = await _t.post(
        '/v1/describe',
        jsonEncode({'image': base64.encode(small), 'type': 'jpeg'}),
        {'x-app-key': kAiAppKey, 'x-install': await _install()},
      );
      if (code == 429) return const AiResult.fail(AiFailure.quota);
      if (code != 200) return const AiResult.fail(AiFailure.unavailable);
      final m = jsonDecode(text) as Map<String, dynamic>;
      String s(Object? v) => v is String ? v.trim() : '';
      final g = AiProductGuess(
        name: s(m['name']),
        category: s(m['category']),
        description: s(m['description']),
      );
      if (g.name.isEmpty) return const AiResult.fail(AiFailure.unavailable);
      return AiResult.ok(g);
    } on SocketException {
      return const AiResult.fail(AiFailure.offline);
    } catch (_) {
      return const AiResult.fail(AiFailure.unavailable);
    }
  }

  /// يجهّز صورة مستند للرفع: ضلع أطول 1600 وجودة تنزل حتى يصغر الحجم.
  static Uint8List? prepareDoc(Uint8List bytes) {
    try {
      final decoded = img.decodeImage(bytes);
      if (decoded == null) return null;
      final longest = decoded.width > decoded.height
          ? decoded.width
          : decoded.height;
      final scaled = longest > 1600
          ? img.copyResize(
              decoded,
              width: decoded.width >= decoded.height ? 1600 : null,
              height: decoded.height > decoded.width ? 1600 : null,
            )
          : decoded;
      for (final q in [82, 70, 58, 46]) {
        final out = Uint8List.fromList(img.encodeJpg(scaled, quality: q));
        if (out.length <= 1400000) return out;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// قراءة مستند بالنموذج السحابي (عربي/إنجليزي): نوع وحقول وأصناف ونص كامل.
  /// تُستدعى بموافقة صريحة من المستخدم فقط (الصورة تُرسل لخادمه الخاص).
  Future<AiResult<ScannedDoc>> scanDocument(Uint8List page) async {
    final small = prepareDoc(page);
    if (small == null) return const AiResult.fail(AiFailure.badInput);
    try {
      final (code, text) = await _t.post(
        '/v1/scan',
        jsonEncode({'image': base64.encode(small), 'type': 'jpeg'}),
        {'x-app-key': kAiAppKey, 'x-install': await _install()},
      );
      if (code == 429) return const AiResult.fail(AiFailure.quota);
      if (code != 200) return const AiResult.fail(AiFailure.unavailable);
      final d = ScannedDoc.fromJson(jsonDecode(text) as Map<String, dynamic>);
      if (d.text.isEmpty && !d.hasFinancialFields) {
        return const AiResult.fail(AiFailure.unavailable);
      }
      return AiResult.ok(d);
    } on SocketException {
      return const AiResult.fail(AiFailure.offline);
    } catch (_) {
      return const AiResult.fail(AiFailure.unavailable);
    }
  }

  /// دور محادثة مع المساعد: يفهم إجابة التاجر ويستخرج الحقول (سعر، وحدة، عبوة، عرض).
  Future<AiResult<AiChatTurn>> chatTurn(
    List<AiChatMessage> history,
    Map<String, Object?> draft,
  ) async {
    if (history.isEmpty || !history.last.fromUser) {
      return const AiResult.fail(AiFailure.badInput);
    }
    try {
      final (code, text) = await _t.post(
        '/v1/chat',
        jsonEncode({
          'messages': [
            for (final m in history)
              {'role': m.fromUser ? 'user' : 'assistant', 'content': m.text},
          ],
          'draft': draft,
        }),
        {'x-app-key': kAiAppKey, 'x-install': await _install()},
      );
      if (code == 429) return const AiResult.fail(AiFailure.quota);
      if (code != 200) return const AiResult.fail(AiFailure.unavailable);
      final m = jsonDecode(text) as Map<String, dynamic>;
      final reply = (m['reply'] as String? ?? '').trim();
      final f = m['fields'];
      if (reply.isEmpty || f is! Map) {
        return const AiResult.fail(AiFailure.unavailable);
      }
      return AiResult.ok(
        AiChatTurn(
          reply: reply,
          fields: Map<String, Object?>.from(f),
          done: m['done'] == true,
        ),
      );
    } on SocketException {
      return const AiResult.fail(AiFailure.offline);
    } catch (_) {
      return const AiResult.fail(AiFailure.unavailable);
    }
  }
}
