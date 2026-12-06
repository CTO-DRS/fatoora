import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fatoora/ai/ai_studio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

class _Fake implements AiTransport {
  _Fake(this.code, this.body, {this.throwSocket = false});
  final int code;
  final String body;
  final bool throwSocket;
  String? lastPath;
  String? lastBody;
  Map<String, String>? lastHeaders;
  @override
  Future<(int, String)> post(
    String path,
    String b,
    Map<String, String> h,
  ) async {
    lastPath = path;
    lastBody = b;
    lastHeaders = h;
    if (throwSocket) throw const SocketException('x');
    return (code, body);
  }
}

Uint8List _photo() =>
    Uint8List.fromList(img.encodePng(img.Image(width: 1600, height: 900)));

void main() {
  test('prepare shrinks to 768 and encodes jpeg', () {
    final out = AiStudioService.prepare(_photo())!;
    final d = img.decodeImage(out)!;
    expect(d.width, 768);
    expect(AiStudioService.prepare(Uint8List.fromList([1, 2, 3])), isNull);
  });

  test('enhancePhoto ok sends key, install and mode', () async {
    final png = base64.encode(List.filled(300, 7));
    final t = _Fake(200, jsonEncode({'image': png}));
    final s = AiStudioService(transport: t, installId: 'abcdefgh12345678');
    final r = await s.enhancePhoto(_photo(), AiPhotoMode.scene);
    expect(r.ok, isTrue);
    expect(t.lastPath, '/v1/studio');
    expect(t.lastHeaders!['x-install'], 'abcdefgh12345678');
    expect(t.lastHeaders!['x-app-key'], kAiAppKey);
    expect(jsonDecode(t.lastBody!)['mode'], 'scene');
  });

  test('failures map to explicit results', () async {
    Future<AiFailure?> f(AiTransport t) async => (await AiStudioService(
      transport: t,
      installId: 'abcdefgh12345678',
    ).enhancePhoto(_photo(), AiPhotoMode.studio)).failure;
    expect(await f(_Fake(429, '{}')), AiFailure.quota);
    expect(await f(_Fake(500, '{}')), AiFailure.unavailable);
    expect(await f(_Fake(0, '', throwSocket: true)), AiFailure.offline);
    expect(await f(_Fake(200, 'not json')), AiFailure.unavailable);
    final bad = await AiStudioService(
      transport: _Fake(200, '{}'),
      installId: 'abcdefgh12345678',
    ).enhancePhoto(Uint8List.fromList([1]), AiPhotoMode.scene);
    expect(bad.failure, AiFailure.badInput);
    expect(bad.messageAr, isNotEmpty);
  });

  test('suggestText parses and trims lists', () async {
    final t = _Fake(
      200,
      jsonEncode({
        'tagline': ' جودة ',
        'highlights': ['a', 'b', 'c', 'd'],
        'features': ['1', '2', '3', '4', '5'],
      }),
    );
    final r = await AiStudioService(
      transport: t,
      installId: 'abcdefgh12345678',
    ).suggestText(name: 'ترمس', category: 'منزل');
    expect(r.value!.tagline, 'جودة');
    expect(r.value!.highlights.length, 3);
    expect(r.value!.features.length, 4);
    expect(jsonDecode(t.lastBody!)['name'], 'ترمس');
  });

  test('suggestText empty name and empty reply fail', () async {
    final s = AiStudioService(
      transport: _Fake(200, '{"tagline":""}'),
      installId: 'abcdefgh12345678',
    );
    expect((await s.suggestText(name: ' ')).failure, AiFailure.badInput);
    expect((await s.suggestText(name: 'x')).failure, AiFailure.unavailable);
  });

  test('describePhoto parses guess, maps failures', () async {
    final ok = _Fake(
      200,
      jsonEncode({
        'name': ' حذاء رياضي أبيض ',
        'category': 'أحذية',
        'description': 'د',
      }),
    );
    final s = AiStudioService(transport: ok, installId: 'abcdefgh12345678');
    final r = await s.describePhoto(_photo());
    expect(r.value!.name, 'حذاء رياضي أبيض');
    expect(r.value!.category, 'أحذية');
    expect(ok.lastPath, '/v1/describe');
    expect(
      (await AiStudioService(
        transport: _Fake(429, '{}'),
        installId: 'abcdefgh12345678',
      ).describePhoto(_photo())).failure,
      AiFailure.quota,
    );
    expect(
      (await AiStudioService(
        transport: _Fake(200, '{"name":""}'),
        installId: 'abcdefgh12345678',
      ).describePhoto(_photo())).failure,
      AiFailure.unavailable,
    );
    expect(
      (await AiStudioService(
        transport: _Fake(0, '', throwSocket: true),
        installId: 'abcdefgh12345678',
      ).describePhoto(_photo())).failure,
      AiFailure.offline,
    );
  });
}
