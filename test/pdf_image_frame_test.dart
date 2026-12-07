import 'dart:typed_data';
import 'package:fatoora/services/pdf_image_share.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  test('الإطار: خلفية بيضاء معتمة وهوامش ونسبة لا تتجاوز 1.2', () {
    final src = img.Image(width: 800, height: 566, numChannels: 4); // شفاف
    img.fillRect(
      src,
      x1: 0,
      y1: 0,
      x2: 799,
      y2: 565,
      color: img.ColorRgba8(0, 0, 0, 0),
    );
    img.drawLine(
      src,
      x1: 0,
      y1: 0,
      x2: 799,
      y2: 0,
      color: img.ColorRgba8(0, 150, 100, 255),
      thickness: 4,
    );
    final out = img.decodePng(
      PdfImageShare.frame(Uint8List.fromList(img.encodePng(src))),
    )!;
    expect(out.width / out.height, lessThanOrEqualTo(1.21));
    expect(out.width, greaterThan(800));
    final c = out.getPixel(0, 0);
    expect([c.r, c.g, c.b], [255, 255, 255]);
    final mid = out.getPixel(
      out.width ~/ 2,
      out.height ~/ 2,
    ); // شفاف أصلاً → أبيض
    expect([mid.r, mid.g, mid.b], [255, 255, 255]);
  });
}
