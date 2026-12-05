/// خدمة روابط المشاركة الآمنة (cto-drs.com/f/<رمز>#<مفتاح>).
///
/// التدفق: تشفير على الجهاز ← رفع النص المشفر ← رابط يحمل المفتاح في جزئه.
/// الإلغاء بسر محلي لا يغادر الجهاز إلا مجزّأً SHA-256 عند الرفع.
/// النقل قابل للحقن (اختبارات بلا شبكة). كل خطأ يرجع رسالة عربية صريحة.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import 'share_link_crypto.dart';

const String kShareBaseUrl = 'https://cto-drs.com';

/// سقف حجم الملف قبل التشفير (الخادم يحدّ النص المشفر عند 1 ميجابايت).
const int kShareMaxPdfBytes = 700 * 1024;

class ShareLinkException implements Exception {
  const ShareLinkException(this.message);
  final String message;
  @override
  String toString() => message;
}

class ShareLinkRecord {
  const ShareLinkRecord({
    required this.id,
    required this.url,
    required this.label,
    required this.createdMs,
    required this.expMs,
    required this.revokeSecret,
  });

  final String id;
  final String url;
  final String label;
  final int createdMs;
  final int expMs;
  final String revokeSecret;

  bool isExpired(DateTime now) => now.millisecondsSinceEpoch >= expMs;

  Map<String, Object?> toJson() => {
    'id': id,
    'url': url,
    'label': label,
    'created': createdMs,
    'exp': expMs,
    'rs': revokeSecret,
  };

  static ShareLinkRecord? fromJson(Object? o) {
    if (o is! Map) return null;
    final id = o['id'];
    final url = o['url'];
    final rs = o['rs'];
    final created = o['created'];
    final exp = o['exp'];
    if (id is! String || url is! String || rs is! String) return null;
    if (created is! int || exp is! int) return null;
    return ShareLinkRecord(
      id: id,
      url: url,
      label: o['label'] is String ? o['label'] as String : '',
      createdMs: created,
      expMs: exp,
      revokeSecret: rs,
    );
  }
}

class UploadResult {
  const UploadResult({required this.id, required this.expSeconds});
  final String id;
  final int expSeconds;
}

abstract class ShareTransport {
  Future<UploadResult> upload({
    required Uint8List blob,
    required String revokeHash,
    required int days,
  });

  /// true عند الإلغاء، وfalse إن كان الرابط غير موجود أصلاً (404).
  Future<bool> revoke({required String id, required String secret});
}

/// نقل HTTPS عبر dart:io (بلا تبعيات جديدة).
class HttpShareTransport implements ShareTransport {
  HttpShareTransport({this.baseUrl = kShareBaseUrl, HttpClient? client})
    : _client = client ?? _newClient();

  static HttpClient _newClient() =>
      HttpClient()..connectionTimeout = const Duration(seconds: 15);

  final String baseUrl;
  final HttpClient _client;

  Future<(int, String)> _send(
    String method,
    String path, {
    String? body,
    Map<String, String> headers = const {},
  }) async {
    try {
      final req = await _client
          .openUrl(method, Uri.parse('$baseUrl$path'))
          .timeout(const Duration(seconds: 20));
      headers.forEach(req.headers.set);
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.add(utf8.encode(body));
      }
      final res = await req.close().timeout(const Duration(seconds: 30));
      final text = await res.transform(utf8.decoder).join();
      return (res.statusCode, text);
    } on SocketException {
      throw const ShareLinkException('لا يوجد اتصال بالإنترنت');
    } on HttpException {
      throw const ShareLinkException('تعذر الاتصال بخادم المشاركة');
    } on Exception {
      throw const ShareLinkException('انتهت مهلة الاتصال، حاول مجدداً');
    }
  }

  @override
  Future<UploadResult> upload({
    required Uint8List blob,
    required String revokeHash,
    required int days,
  }) async {
    final (code, text) = await _send(
      'POST',
      '/f/api/upload',
      body: jsonEncode({
        'data': base64.encode(blob),
        'rh': revokeHash,
        'days': days,
      }),
    );
    if (code == 429) {
      throw const ShareLinkException(
        'عدد كبير من الروابط خلال ساعة، حاول لاحقاً',
      );
    }
    if (code == 413) {
      throw const ShareLinkException('الملف كبير جداً للمشاركة برابط');
    }
    if (code != 200) {
      throw ShareLinkException('تعذر إنشاء الرابط (رمز $code)');
    }
    try {
      final m = jsonDecode(text) as Map<String, dynamic>;
      return UploadResult(id: m['id'] as String, expSeconds: m['exp'] as int);
    } catch (_) {
      throw const ShareLinkException('رد غير مفهوم من خادم المشاركة');
    }
  }

  @override
  Future<bool> revoke({required String id, required String secret}) async {
    final (code, _) = await _send(
      'POST',
      '/f/api/revoke/${Uri.encodeComponent(id)}',
      headers: {'x-revoke-secret': secret},
    );
    if (code == 200) return true;
    if (code == 404) return false;
    throw ShareLinkException('تعذر إلغاء الرابط (رمز $code)');
  }
}

class ShareLinkService {
  ShareLinkService({ShareTransport? transport, this.baseUrl = kShareBaseUrl})
    : _transport = transport ?? HttpShareTransport(baseUrl: baseUrl);

  final ShareTransport _transport;
  final String baseUrl;

  static const String _prefsKey = 'share_links_v1';

  /// ينشئ رابطاً آمناً لملف PDF ويحفظ سجله محلياً. [days] بين 1 و30.
  Future<ShareLinkRecord> createLink({
    required Uint8List pdf,
    required String label,
    int days = 30,
    DateTime? now,
  }) async {
    if (pdf.isEmpty) {
      throw const ShareLinkException('لا يوجد ملف للمشاركة');
    }
    if (pdf.length > kShareMaxPdfBytes) {
      throw const ShareLinkException(
        'حجم الملف أكبر من حد المشاركة برابط (700 كيلوبايت). استخدم المشاركة العادية.',
      );
    }
    final d = days.clamp(1, 30);
    final enc = await ShareLinkCrypto.encrypt(pdf);
    final secret = ShareLinkCrypto.newRevokeSecret();
    final res = await _transport.upload(
      blob: enc.blob,
      revokeHash: await ShareLinkCrypto.revokeHash(secret),
      days: d,
    );
    final rec = ShareLinkRecord(
      id: res.id,
      url: '$baseUrl/f/${res.id}#${enc.keyB64u}',
      label: label,
      createdMs: (now ?? DateTime.now()).millisecondsSinceEpoch,
      expMs: res.expSeconds * 1000,
      revokeSecret: secret,
    );
    final all = await list();
    await _save([rec, ...all]);
    return rec;
  }

  /// السجلات المحفوظة (الأحدث أولاً)؛ السجل التالف يسقط وحده.
  Future<List<ShareLinkRecord>> list() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final j = jsonDecode(raw);
      if (j is! List) return [];
      return j
          .map(ShareLinkRecord.fromJson)
          .whereType<ShareLinkRecord>()
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _save(List<ShareLinkRecord> all) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefsKey,
      jsonEncode(all.take(200).map((r) => r.toJson()).toList()),
    );
  }

  /// يلغي الرابط على الخادم ثم يزيله محلياً. 404 تعني ملغى/منتهٍ فيُزال محلياً.
  Future<void> revoke(ShareLinkRecord rec) async {
    await _transport.revoke(id: rec.id, secret: rec.revokeSecret);
    final all = await list();
    await _save(all.where((r) => r.id != rec.id).toList());
  }

  /// يزيل المنتهية محلياً فقط (الخادم ينظفها تلقائياً يومياً).
  Future<void> pruneExpired({DateTime? now}) async {
    final t = now ?? DateTime.now();
    final all = await list();
    await _save(all.where((r) => !r.isExpired(t)).toList());
  }
}
