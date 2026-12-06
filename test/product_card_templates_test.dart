/// اختبارات قوالب بطاقة المنتج: سجل القوالب، دورة JSON للخيارات،
/// تركيب كل قالب إلى PNG صالح، اختلاف الداكن عن الفاتح بصرياً،
/// وتفضيلات البطاقة لكل صنف (دورة، تسامح مع التلف، السقف).
library;

import 'package:fatoora/commerce/brand_band.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fatoora/commerce/product_card_composer.dart';
import 'package:fatoora/commerce/product_card_templates.dart';
import 'package:fatoora/services/card_prefs_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

ProductCardData _product() => const ProductCardData(
  name: 'ترمس حراري 800 مل',
  code: 'NQ-800',
  category: 'أواني',
  price: 150,
  currency: 'ر.س',
);

StoreCardIdentity _store() =>
    const StoreCardIdentity(name: 'متجر التجربة', phone: '0500000000');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('سجل القوالب', () {
    test('ستة قوالب بمعرفات فريدة وأسماء عربية غير فارغة', () {
      expect(ProductCardTemplates.all.length, 6);
      final ids = ProductCardTemplates.all.map((t) => t.id).toSet();
      expect(ids.length, 6);
      for (final t in ProductCardTemplates.all) {
        expect(t.nameAr, isNotEmpty);
        expect(t.taglineAr, isNotEmpty);
      }
    });

    test('byId يعيد القالب الصحيح والافتراضي عند مجهول/فارغ', () {
      expect(ProductCardTemplates.byId('dark_luxe').id, 'dark_luxe');
      expect(ProductCardTemplates.byId('price_badge').id, 'price_badge');
      expect(ProductCardTemplates.byId('minimal').id, 'minimal');
      expect(ProductCardTemplates.byId('mint_light').id, 'mint_light');
      expect(ProductCardTemplates.byId('nope').id, 'mint_light');
      expect(ProductCardTemplates.byId(null).id, 'mint_light');
    });
  });

  group('ProductCardOptions', () {
    test('الافتراضيات: القالب الفاتح وكل العناصر ظاهرة بلا تحسين', () {
      const o = ProductCardOptions();
      expect(o.templateId, 'mint_light');
      expect(o.showPrice, isTrue);
      expect(o.showCode, isTrue);
      expect(o.showCategory, isTrue);
      expect(o.showPhone, isTrue);
      expect(o.enhanceImage, isFalse);
    });

    test('JSON يدور ويبقي القيم', () {
      const o = ProductCardOptions(
        templateId: 'dark_luxe',
        showPrice: false,
        showCode: true,
        showCategory: false,
        showPhone: true,
        enhanceImage: true,
      );
      final back = ProductCardOptions.fromJson(o.toJson());
      expect(back.templateId, 'dark_luxe');
      expect(back.showPrice, isFalse);
      expect(back.showCategory, isFalse);
      expect(back.enhanceImage, isTrue);
    });

    test('fromJson يتسامح مع القيم الغريبة ويرجع الافتراضيات', () {
      expect(ProductCardOptions.fromJson(null).templateId, 'mint_light');
      expect(ProductCardOptions.fromJson('x').showPrice, isTrue);
      expect(
        ProductCardOptions.fromJson({'t': 5, 'p': 'لا'}).showPrice,
        isTrue,
      );
    });

    test('encodeMap/decodeMap: دورة كاملة وسجل تالف يسقط وحده', () {
      final m = {
        'a': const ProductCardOptions(templateId: 'minimal'),
        'b': const ProductCardOptions(
          templateId: 'dark_luxe',
          enhanceImage: true,
        ),
      };
      final raw = ProductCardOptions.encodeMap(m);
      final back = ProductCardOptions.decodeMap(raw);
      expect(back['a']!.templateId, 'minimal');
      expect(back['b']!.enhanceImage, isTrue);

      // تالف بالكامل → خريطة فارغة.
      expect(ProductCardOptions.decodeMap('not json'), isEmpty);
      expect(ProductCardOptions.decodeMap(null), isEmpty);

      // سجل تالف واحد وسط سليمة.
      final j = jsonDecode(raw) as Map<String, dynamic>;
      j['b'] = 'garbage';
      final mixed = ProductCardOptions.decodeMap(jsonEncode(j));
      expect(mixed.containsKey('a'), isTrue);
      expect(mixed.containsKey('b'), isFalse);
    });

    test('copyWith يبدل المطلوب فقط', () {
      const o = ProductCardOptions();
      final o2 = o.copyWith(templateId: 'minimal', enhanceImage: true);
      expect(o2.templateId, 'minimal');
      expect(o2.enhanceImage, isTrue);
      expect(o2.showPrice, isTrue);
    });
  });

  group('التركيب بالقوالب', () {
    test('كل قالب ينتج PNG غير فارغ بالأبعاد الافتراضية', () async {
      for (final t in ProductCardTemplates.all) {
        final card = await ProductCardComposer.compose(
          product: _product(),
          store: _store(),
          options: ProductCardOptions(templateId: t.id),
        );
        expect(card.bytes.length, greaterThan(1000), reason: t.id);
        expect(card.width, ProductCardComposer.defaultWidth);
        expect(
          card.height,
          ProductCardComposer.defaultHeight + BrandBand.bandHeight,
        );
        // ختم PNG.
        expect(card.bytes[0], 0x89);
        expect(card.bytes[1], 0x50);
      }
    });

    test('القالب الداكن تختلف خلفيته عن الفاتح (فحص بكسل)', () async {
      final light = await ProductCardComposer.compose(
        product: _product(),
        store: _store(),
        options: const ProductCardOptions(templateId: 'mint_light'),
      );
      final dark = await ProductCardComposer.compose(
        product: _product(),
        store: _store(),
        options: const ProductCardOptions(templateId: 'dark_luxe'),
      );
      final lc = await _pngCorner(light.bytes);
      final dc = await _pngCorner(dark.bytes);
      // الفاتح أبيض تقريباً والداكن قريب من #0D1117.
      expect(lc.red, greaterThan(200));
      expect(dc.red, lessThan(60));
    });

    test('إخفاء السعر والكود والتصنيف لا يكسر التركيب', () async {
      for (final t in ProductCardTemplates.all) {
        final card = await ProductCardComposer.compose(
          product: _product(),
          store: _store(),
          options: ProductCardOptions(
            templateId: t.id,
            showPrice: false,
            showCode: false,
            showCategory: false,
            showPhone: false,
          ),
        );
        expect(card.bytes.length, greaterThan(500), reason: t.id);
      }
    });

    test('تحسين الصورة يعمل مع كل قالب', () async {
      for (final t in ProductCardTemplates.all) {
        final card = await ProductCardComposer.compose(
          product: _product(),
          store: _store(),
          options: ProductCardOptions(templateId: t.id, enhanceImage: true),
        );
        expect(card.bytes.length, greaterThan(500), reason: t.id);
      }
    });

    test('الافتراضي بلا options يبقى يعمل (توافق رجعي)', () async {
      final card = await ProductCardComposer.compose(
        product: _product(),
        store: _store(),
      );
      expect(card.bytes.length, greaterThan(1000));
    });
  });

  group('CardPrefsService', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
    });

    test('غير المحفوظ يرجع الافتراضيات', () async {
      final o = await CardPrefsService.forItem('t:x');
      expect(o.templateId, 'mint_light');
    });

    test('حفظ ثم قراءة يدور القيم', () async {
      await CardPrefsService.saveForItem(
        't:ترمس',
        const ProductCardOptions(templateId: 'dark_luxe', enhanceImage: true),
      );
      final o = await CardPrefsService.forItem('t:ترمس');
      expect(o.templateId, 'dark_luxe');
      expect(o.enhanceImage, isTrue);
    });

    test('المفتاح الفارغ لا يُحفظ', () async {
      await CardPrefsService.saveForItem(
        '',
        const ProductCardOptions(templateId: 'minimal'),
      );
      expect((await CardPrefsService.forItem('')).templateId, 'mint_light');
    });

    test('removeForItem يزيل السجل', () async {
      await CardPrefsService.saveForItem(
        't:y',
        const ProductCardOptions(templateId: 'minimal'),
      );
      await CardPrefsService.removeForItem('t:y');
      expect((await CardPrefsService.forItem('t:y')).templateId, 'mint_light');
    });

    test('التخزين التالف لا يكسر القراءة', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('card_prefs_v1', '{{{');
      final o = await CardPrefsService.forItem('t:z');
      expect(o.templateId, 'mint_light');
    });

    test('سقف السجلات يُطبَّق', () async {
      for (var i = 0; i < CardPrefsService.maxEntries + 20; i++) {
        await CardPrefsService.saveForItem('k$i', const ProductCardOptions());
      }
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('card_prefs_v1')!;
      final m = ProductCardOptions.decodeMap(raw);
      expect(m.length, CardPrefsService.maxEntries);
      // الأقدم سقط والأحدث بقي.
      expect(m.containsKey('k0'), isFalse);
      expect(m.containsKey('k${CardPrefsService.maxEntries + 19}'), isTrue);
    });
  });
}

/// يفك PNG ويعيد لون البكسل عند (5,5) — لون خلفية البطاقة.
Future<Color> _pngCorner(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  final data = await frame.image.toByteData();
  final i = (5 * frame.image.width + 5) * 4;
  final c = Color.fromARGB(
    data!.getUint8(i + 3),
    data.getUint8(i),
    data.getUint8(i + 1),
    data.getUint8(i + 2),
  );
  frame.image.dispose();
  codec.dispose();
  return c;
}
