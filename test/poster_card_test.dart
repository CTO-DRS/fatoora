/// اختبارات قوالب البوستر: السجل، دورة JSON للحقول الجديدة، تسامح مع التلف،
/// تركيب PNG صالح لكل قالب، وآخر قالب مستخدم.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fatoora/commerce/product_card_composer.dart';
import 'package:fatoora/commerce/product_card_templates.dart';
import 'package:fatoora/services/card_prefs_service.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  deviceRegressionTests();

  test('فك صورة البوستر لا يكبّر الصور الصغيرة (نسيج فاسد على Android)', () {
    final src = File(
      'lib/commerce/poster_card_composer.dart',
    ).readAsStringSync();
    expect(src, contains('allowUpscaling: false'));
  });

  for (final id in [
    ProductCardTemplates.royalPosterId,
    ProductCardTemplates.marblePosterId,
  ]) {
    test('$id مع صورة 768 مربعة JPEG (شكل ناتج الذكاء): تركيب سليم', () async {
      final im = img.Image(width: 768, height: 768);
      for (var y = 0; y < 768; y++) {
        for (var x = 0; x < 768; x++) {
          im.setPixelRgb(x, y, (x * 255) ~/ 768, (y * 255) ~/ 768, 120);
        }
      }
      final jpg = Uint8List.fromList(img.encodeJpg(im, quality: 88));
      final card = await ProductCardComposer.compose(
        product: ProductCardData(
          name: 'مطارات',
          code: '316',
          category: '',
          price: 10,
          currency: 'SAR',
          imageBytes: jpg,
        ),
        store: const StoreCardIdentity(name: 'متجر', phone: '05'),
        options: ProductCardOptions(templateId: id),
      );
      final codec = await ui.instantiateImageCodec(card.bytes);
      final out = (await codec.getNextFrame()).image;
      expect(out.width, card.width);
      final rgba = (await out.toByteData())!.buffer.asUint8List();
      // ضوضاء = اختلاف كبير بين بكسلات متجاورة في كل مكان.
      var noisy = 0, n = 0;
      for (var i = 0; i + 8 < rgba.length; i += 4 * 997) {
        n++;
        final d =
            (rgba[i] - rgba[i + 4]).abs() +
            (rgba[i + 1] - rgba[i + 5]).abs() +
            (rgba[i + 2] - rgba[i + 6]).abs();
        if (d > 90) noisy++;
      }
      expect(noisy / n, lessThan(0.15));
    });
  }

  test('شارة العرض والخلفية الحيّة تُحفظان وتُستعادان', () {
    final o = ProductCardOptions(offerText: 'خصم 20%', livingBg: false);
    final back = ProductCardOptions.fromJson(
      jsonDecode(jsonEncode(o.toJson())),
    );
    expect(back.offerText, 'خصم 20%');
    expect(back.livingBg, isFalse);
    final d = ProductCardOptions.fromJson({});
    expect(d.offerText, '');
    expect(d.livingBg, isTrue);
  });

  for (final id in [
    ProductCardTemplates.mintLightId,
    'dark_luxe',
    'price_badge',
    'minimal',
    ProductCardTemplates.royalPosterId,
  ]) {
    test('$id مع شارة عرض وخلفية حيّة: PNG سليم وأطول بالشريط', () async {
      final card = await ProductCardComposer.compose(
        product: const ProductCardData(
          name: 'منتج',
          code: '1',
          category: 'ت',
          price: 5,
          currency: 'SAR',
        ),
        store: const StoreCardIdentity(name: 'متجر', phone: '05'),
        options: ProductCardOptions(templateId: id, offerText: 'جديد'),
      );
      final codec = await ui.instantiateImageCodec(card.bytes);
      final out = (await codec.getNextFrame()).image;
      expect(out.height, card.height);
      expect(card.height, greaterThan(ProductCardComposer.defaultHeight));
    });
  }

  test('طبقات التحسين بلا blur/saveLayer (Impeller)', () {
    final s = File('lib/commerce/card_layers.dart').readAsStringSync();
    expect(s, isNot(contains('MaskFilter')));
    expect(s, isNot(contains('saveLayer')));
    expect(s, isNot(contains('ImageFilter')));
  });

  test('قوالب البوستر مسجلة ومعرّفة كبوستر', () {
    final ids = ProductCardTemplates.all.map((t) => t.id).toList();
    expect(ids, contains(ProductCardTemplates.royalPosterId));
    expect(ids, contains(ProductCardTemplates.marblePosterId));
    expect(
      ProductCardTemplates.isPoster(ProductCardTemplates.royalPosterId),
      isTrue,
    );
    expect(ProductCardTemplates.isPoster(ids.first), isFalse);
  });

  test('دورة JSON للحقول الجديدة', () {
    final o = ProductCardOptions(
      templateId: ProductCardTemplates.royalPosterId,
      quantity: '12 حبة',
      tagline: 'جودة',
      badgeText: 'الأفضل',
      highlights: const ['أ', 'ب'],
      features: const ['ج', 'د', 'هـ'],
    );
    final back = ProductCardOptions.fromJson(
      jsonDecode(jsonEncode(o.toJson())),
    );
    expect(back.quantity, '12 حبة');
    expect(back.tagline, 'جودة');
    expect(back.badgeText, 'الأفضل');
    expect(back.highlights, ['أ', 'ب']);
    expect(back.features, ['ج', 'د', 'هـ']);
  });

  test('JSON تالف لا يكسر والحقول تُقيَّد بالسقف', () {
    final bad = ProductCardOptions.fromJson({
      'q': 5,
      'hl': 'ليست قائمة',
      'ft': ['1', '2', '3', '4', '5', '6'],
    });
    expect(bad.highlights, isEmpty);
    expect(bad.features.length, lessThanOrEqualTo(4));
    expect(bad.highlightsOrDefault, isNotEmpty);
    expect(bad.featuresOrDefault, isNotEmpty);
  });

  for (final id in [
    ProductCardTemplates.royalPosterId,
    ProductCardTemplates.marblePosterId,
  ]) {
    test('تركيب $id يعطي PNG صالحاً بدون صورة وبألوان متجر', () async {
      final card = await ProductCardComposer.compose(
        product: const ProductCardData(
          name: 'ترمس',
          code: 'A1',
          category: 'أواني',
          price: 45,
          currency: 'ر.س',
        ),
        store: const StoreCardIdentity(
          name: 'متجر',
          phone: '05',
          accentColor: Color(0xFFD4A62A),
          darkColor: Color(0xFF14285E),
        ),
        options: ProductCardOptions(templateId: id, quantity: '12'),
      );
      final Uint8List b = card.bytes;
      expect(b.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
      expect(b.length, greaterThan(5000));
    });
  }

  test('آخر قالب مستخدم يُحفظ ويُستعاد', () async {
    SharedPreferences.setMockInitialValues({});
    expect(
      await CardPrefsService.lastTemplate(),
      const ProductCardOptions().templateId,
    );
    await CardPrefsService.saveForItem(
      'k1',
      const ProductCardOptions(templateId: ProductCardTemplates.marblePosterId),
    );
    expect(
      await CardPrefsService.lastTemplate(),
      ProductCardTemplates.marblePosterId,
    );
  });
}

// ── انحدار خلل الجهاز: معاينة فارغة ثم ضوضاء على Android ──
Future<Uint8List> _fakePhoto() async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawRect(
    const Rect.fromLTWH(0, 0, 640, 480),
    Paint()..color = const Color(0xFF3366AA),
  );
  c.drawCircle(const Offset(320, 240), 120, Paint()..color = Colors.orange);
  final img = await rec.endRecording().toImage(640, 480);
  final d = await img.toByteData(format: ui.ImageByteFormat.png);
  return d!.buffer.asUint8List();
}

void deviceRegressionTests() {
  for (final id in [
    ProductCardTemplates.royalPosterId,
    ProductCardTemplates.marblePosterId,
  ]) {
    test('$id مع صورة: بكسلات منظمة لا فارغة ولا ضوضاء', () async {
      final card = await ProductCardComposer.compose(
        product: ProductCardData(
          name: 'مطارات',
          code: 'N1',
          category: 'أواني',
          price: 10,
          currency: 'ر.س',
          imageBytes: await _fakePhoto(),
        ),
        store: const StoreCardIdentity(name: 'متجر', phone: '05'),
        options: ProductCardOptions(templateId: id),
      );
      final codec = await ui.instantiateImageCodec(card.bytes);
      final frame = await codec.getNextFrame();
      expect(frame.image.width, card.width);
      final raw = (await frame.image.toByteData())!;
      final w = frame.image.width;
      var opaque = 0, rough = 0, n = 0;
      // عيّنة من مناطق الخلفية: أزواج بكسلات متجاورة.
      for (var y = 5; y < frame.image.height - 5; y += 7) {
        for (var x = 5; x < w - 6; x += 7) {
          final i = (y * w + x) * 4;
          final j = i + 4;
          n++;
          if (raw.getUint8(i + 3) == 255) opaque++;
          final d =
              (raw.getUint8(i) - raw.getUint8(j)).abs() +
              (raw.getUint8(i + 1) - raw.getUint8(j + 1)).abs() +
              (raw.getUint8(i + 2) - raw.getUint8(j + 2)).abs();
          if (d > 120) rough++;
        }
      }
      expect(opaque / n, greaterThan(0.99), reason: 'البطاقة شفافة/فارغة');
      expect(rough / n, lessThan(0.25), reason: 'ضوضاء عشوائية');
    });
  }

  test('المُركِّب لا يستخدم واجهات رسم غير موثوقة على Impeller', () {
    final src = File(
      'lib/commerce/poster_card_composer.dart',
    ).readAsLinesSync().where((l) => !l.trimLeft().startsWith('//')).join('\n');
    expect(src.contains('MaskFilter.blur'), isFalse);
    expect(src.contains('drawShadow'), isFalse);
    expect(src.contains('saveLayer'), isFalse);
    expect(src.contains('ImageFilter'), isFalse);
    // الصورة لا تُتلف قبل toImage.
    expect(
      src.indexOf('picture.toImage') < src.indexOf('photo?.dispose()'),
      isTrue,
    );
  });
}
