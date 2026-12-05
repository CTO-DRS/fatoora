/// اختبارات قوالب البوستر: السجل، دورة JSON للحقول الجديدة، تسامح مع التلف،
/// تركيب PNG صالح لكل قالب، وآخر قالب مستخدم.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:fatoora/commerce/product_card_composer.dart';
import 'package:fatoora/commerce/product_card_templates.dart';
import 'package:fatoora/services/card_prefs_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('قوالب البوستر مسجلة ومعرّفة كبوستر', () {
    final ids = ProductCardTemplates.all.map((t) => t.id).toList();
    expect(ids, contains(ProductCardTemplates.royalPosterId));
    expect(ids, contains(ProductCardTemplates.marblePosterId));
    expect(ProductCardTemplates.isPoster(ProductCardTemplates.royalPosterId),
        isTrue);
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
    final back = ProductCardOptions.fromJson(jsonDecode(jsonEncode(o.toJson())));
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
    expect(await CardPrefsService.lastTemplate(),
        const ProductCardOptions().templateId);
    await CardPrefsService.saveForItem(
      'k1',
      const ProductCardOptions(templateId: ProductCardTemplates.marblePosterId),
    );
    expect(await CardPrefsService.lastTemplate(),
        ProductCardTemplates.marblePosterId);
  });
}
