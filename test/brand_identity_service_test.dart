import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

import 'package:fatoora/services/brand_identity_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('اقتراح لوحة ألوان من اللون الغالب في الشعار', () async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawColor(const ui.Color(0xFFE53935), ui.BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(8, 8);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();

    final palette = await BrandIdentityService.analyzeLogo(
      png!.buffer.asUint8List(),
    );

    expect((palette.primary >> 16) & 0xFF, greaterThan(180));
    expect((palette.primary >> 8) & 0xFF, lessThan(100));
    expect(palette.colors, hasLength(3));
    expect(palette.secondary, isNot(palette.primary));
  });

  test('رفض صورة شعار فارغة أو تالفة برسالة تنسيق', () async {
    await expectLater(
      BrandIdentityService.analyzeLogo(Uint8List(0)),
      throwsFormatException,
    );
    await expectLater(
      BrandIdentityService.analyzeLogo(Uint8List.fromList([1, 2, 3])),
      throwsFormatException,
    );
  });
}
