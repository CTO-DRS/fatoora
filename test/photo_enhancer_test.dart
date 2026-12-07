import 'dart:typed_data';

import 'package:fatoora/services/photo_enhancer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// صورة معتمة منخفضة التباين بميل أزرق (تشبه صور الجوال في إضاءة ضعيفة).
Uint8List _dull({int w = 120, int h = 90}) {
  final im = img.Image(width: w, height: h);
  for (final p in im) {
    final v = 50 + ((p.x * 7 + p.y * 3) % 40);
    p
      ..r = v
      ..g = v + 4
      ..b = v + 22;
  }
  return Uint8List.fromList(img.encodePng(im));
}

void main() {
  test('تحسين صورة معتمة: إضاءة وتباين أعلى وإخراج JPEG صالح', () {
    final src = _dull();
    final out = PhotoEnhancer.enhance(src)!;
    expect(out[0], 0xFF);
    expect(out[1], 0xD8);
    final (m0, s0) = PhotoEnhancer.lumaStats(src);
    final (m1, s1) = PhotoEnhancer.lumaStats(out);
    expect(m1, greaterThan(m0 + 15));
    expect(s1, greaterThan(s0 * 1.8));
  });

  test('لا يكبّر الصورة ويصغّر الكبيرة فقط', () {
    final small = img.decodeImage(PhotoEnhancer.enhance(_dull(w: 80, h: 60))!)!;
    expect([small.width, small.height], [80, 60]);
    final big = img.decodeImage(
      PhotoEnhancer.enhance(_dull(w: 2000, h: 1000))!,
    )!;
    expect(big.width, PhotoEnhancer.maxSide);
    expect(big.height, 700);
  });

  test('إدخال تالف أو صغير جداً يعيد null بلا استثناء', () {
    expect(PhotoEnhancer.enhance(Uint8List.fromList([1, 2, 3])), isNull);
    final tiny = Uint8List.fromList(
      img.encodePng(img.Image(width: 4, height: 4)),
    );
    expect(PhotoEnhancer.enhance(tiny), isNull);
  });

  test('صورة سليمة مسبقاً لا تتشوه (المتوسط يبقى قريباً)', () {
    final im = img.Image(width: 100, height: 100);
    for (final p in im) {
      final v = (p.x * 255 / 99).round();
      p
        ..r = v
        ..g = v
        ..b = v;
    }
    final src = Uint8List.fromList(img.encodePng(im));
    final (m0, _) = PhotoEnhancer.lumaStats(src);
    final (m1, _) = PhotoEnhancer.lumaStats(PhotoEnhancer.enhance(src)!);
    expect((m1 - m0).abs(), lessThan(25));
  });
}
