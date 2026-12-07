import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:fatoora/scanning/image_crop_service.dart';

void main() {
  test('transparent pixels become white after crop', () {
    final src = img.Image(width: 10, height: 10, numChannels: 4); // all alpha 0
    final bytes = Uint8List.fromList(img.encodePng(src));
    final r = cropBytes(bytes, const CropRect(x: 0, y: 0, width: 1, height: 1));
    expect(r, isNotNull);
    final out = img.decodePng(r!.bytes)!;
    final px = out.getPixel(5, 5);
    expect([px.r, px.g, px.b], [255, 255, 255]);
  });
}
