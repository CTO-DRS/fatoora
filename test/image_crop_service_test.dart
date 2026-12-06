/// اختبارات: خدمة قص صورة الفاتورة (البند 8) — دالة نقية بلا جهاز.
library;

import 'dart:typed_data';

import 'package:fatoora/scanning/image_crop_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Uint8List _solidImage(int w, int h, int r, int g, int b) {
  final image = img.Image(width: w, height: h);
  img.fill(image, color: img.ColorUint8.rgb(r, g, b));
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  group('CropRect', () {
    test('full هو الصورة كاملة وصالح', () {
      expect(CropRect.full.isValid, isTrue);
      expect(CropRect.full.x, 0);
      expect(CropRect.full.width, 1);
    });

    test('مستطيل يتجاوز الحدود غير صالح', () {
      expect(
        const CropRect(x: 0.5, y: 0.5, width: 0.8, height: 0.8).isValid,
        isFalse,
      );
      expect(
        const CropRect(x: -0.1, y: 0, width: 0.5, height: 0.5).isValid,
        isFalse,
      );
      expect(
        const CropRect(x: 0, y: 0, width: 0, height: 0.5).isValid,
        isFalse,
      );
    });
  });

  group('cropBytes', () {
    test('قص ربع الصورة يعطي أبعاداً صحيحة', () {
      final src = _solidImage(200, 100, 0x12, 0xB8, 0x86);
      final rect = const CropRect(x: 0, y: 0, width: 0.5, height: 0.5);
      final out = cropBytes(src, rect);
      expect(out, isNotNull);
      expect(out!.width, 100);
      expect(out.height, 50);
    });

    test('القاص الكامل يعيد الأبعاد الأصلية', () {
      final src = _solidImage(80, 60, 0x0F, 0x76, 0x6E);
      final out = cropBytes(src, CropRect.full);
      expect(out, isNotNull);
      expect(out!.width, 80);
      expect(out.height, 60);
    });

    test('مستطيل غير صالح يعيد null', () {
      final src = _solidImage(40, 40, 0xFF, 0xFF, 0xFF);
      final out = cropBytes(
        src,
        const CropRect(x: 0.9, y: 0.9, width: 0.5, height: 0.5),
      );
      expect(out, isNull);
    });

    test('بايتات غير صالحة تعيد null', () {
      final out = cropBytes(Uint8List.fromList([1, 2, 3]), CropRect.full);
      expect(out, isNull);
    });

    test('منطقة وسطى تأخذ الوسط فقط', () {
      // صورة 100×100 بنصف أبيض ونصف أسود — قص الربع الأبيض العلوي.
      final image = img.Image(width: 100, height: 100);
      img.fill(image, color: img.ColorUint8.rgb(255, 255, 255));
      img.fillRect(
        image,
        x1: 0,
        y1: 50,
        x2: 100,
        y2: 100,
        color: img.ColorUint8.rgb(0, 0, 0),
      );
      final src = Uint8List.fromList(img.encodePng(image));
      final out = cropBytes(
        src,
        const CropRect(x: 0, y: 0, width: 1, height: 0.5),
      );
      expect(out, isNotNull);
      expect(out!.height, 50);
    });
  });
}
