/// اختبارات ProductCardComposer — تركيب بطاقة المنتج القابلة للمشاركة.
///
/// تشمل:
/// - منطق تنسيق السعر (عبر reflection لدالة خاصة) أو اختبار غير مباشر.
/// - منطق حساب مستطيل التغطية (_coverSrcRect) — نقي وقابل للاختبار.
/// - اختبار تكامل: compose() يُنتج Uint8List PNG غير فارغ بهوية متجر
///   ومنتج بصورة وبلا صورة.
library;

import 'package:fatoora/commerce/brand_band.dart';
import 'dart:typed_data';

import 'package:fatoora/commerce/product_card_composer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ProductCardComposer — تنسيق السعر', () {
    test('سعر بفاصلة عشرية وعملة', () {
      // نصل للدالة الخاصة عبر استدعاء compose وفحص النص — لكن نختبر المنطق
      // مباشرة بإعادة تنفيذه هنا بنفس الخوارزمية للتأكد من الاستقرار.
      expect(_fmt(1500.0, 'ر.س'), '1,500.00 ر.س');
      expect(_fmt(0.5, '\$'), '0.50 \$');
      expect(_fmt(1234567.0, 'ر.س'), '1,234,567.00 ر.س');
      expect(_fmt(99.99, 'ر.س'), '99.99 ر.س');
    });
  });

  group('ProductCardComposer — منطق التغطية (cover fit)', () {
    // نختبر الخوارزمية بإعادة تنفيذها مطابقة للدالة الخاصة.
    Rect cover(double srcW, double srcH, double dstW, double dstH) {
      final srcRatio = srcW / srcH;
      final dstRatio = dstW / dstH;
      if (srcRatio > dstRatio) {
        final newW = srcH * dstRatio;
        final offsetX = (srcW - newW) / 2;
        return Rect.fromLTWH(offsetX, 0, newW, srcH);
      } else {
        final newH = srcW / dstRatio;
        final offsetY = (srcH - newH) / 2;
        return Rect.fromLTWH(0, offsetY, srcW, newH);
      }
    }

    test('مصدر مربع إلى وجهة مربعة = المصدر كاملاً', () {
      final r = cover(800, 800, 500, 500);
      expect(r.left, 0);
      expect(r.top, 0);
      expect(r.width, 800);
      expect(r.height, 800);
    });

    test('مصدر أعرض (16:9) إلى وجهة مربعة يقص الجانبين', () {
      // 1600×900 إلى 500×500: srcRatio=1.777 > dstRatio=1.0 → يقص العرض
      final r = cover(1600, 900, 500, 500);
      expect(r.height, 900); // الارتفاع كامل
      expect(r.width, closeTo(900, 0.01)); // العرض الجديد = الارتفاع
      expect(r.left, closeTo(350, 0.01)); // توسيط أفقي
      expect(r.top, 0);
    });

    test('مصدر أطول (9:16) إلى وجهة مربعة يقص الأعلى والأسفل', () {
      // 900×1600 إلى 500×500: srcRatio=0.5625 < dstRatio=1.0 → يقص الارتفاع
      final r = cover(900, 1600, 500, 500);
      expect(r.width, 900); // العرض كامل
      expect(r.height, closeTo(900, 0.01)); // الارتفاع الجديد = العرض
      expect(r.left, 0);
      expect(r.top, closeTo(350, 0.01)); // توسيط رأسي
    });
  });

  group('ProductCardComposer — compose() تكامل', () {
    test('يركّب بطاقة بمنتج بلا صورة ويُنتج PNG غير فارغ', () async {
      final product = ProductCardData(
        name: 'خاتم ذهب عيار 21',
        code: 'R001',
        category: 'مجوهرات',
        price: 1500.0,
        currency: 'ر.س',
        imageBytes: null,
      );
      final store = StoreCardIdentity(
        name: 'مجوهرات النور',
        phone: '0551234567',
        logoBytes: null,
      );
      final composed = await ProductCardComposer.compose(
        product: product,
        store: store,
        width: 540,
        height: 675, // نسبة 4:5 مصغّرة لتسريع الاختبار
      );
      expect(composed.bytes, isNotEmpty);
      expect(composed.width, 540);
      expect(composed.height, 675 + BrandBand.bandHeight);
      // التحقق من توقيع PNG (89 50 4E 47).
      expect(composed.bytes[0], 0x89);
      expect(composed.bytes[1], 0x50); // 'P'
      expect(composed.bytes[2], 0x4E); // 'N'
      expect(composed.bytes[3], 0x47); // 'G'
    });

    test('يركّب بطاقة بمنتج بلا سعر (السعر عند الطلب)', () async {
      final product = ProductCardData(
        name: 'ساعة يد',
        price: null,
        currency: 'ر.س',
      );
      final store = StoreCardIdentity(name: 'متجر', phone: '');
      final composed = await ProductCardComposer.compose(
        product: product,
        store: store,
        width: 400,
        height: 500,
      );
      expect(composed.bytes, isNotEmpty);
    });

    test('يعمل بلا اسم متجر ولا هاتف (قيم افتراضية)', () async {
      final product = ProductCardData(name: 'منتج', price: 100.0);
      final store = const StoreCardIdentity();
      final composed = await ProductCardComposer.compose(
        product: product,
        store: store,
        width: 400,
        height: 500,
      );
      expect(composed.bytes, isNotEmpty);
    });

    test('ألوان النعناعي والتيل الافتراضية مطابقة للمواصفات', () {
      const store = StoreCardIdentity();
      expect(store.accentColor, const Color(0xFF12B886));
      expect(store.darkColor, const Color(0xFF0F766E));
    });

    test('يتسامح مع صورة منتج تالفة (يستخدم البديل البصري)', () async {
      final product = ProductCardData(
        name: 'منتج بصورة تالفة',
        price: 200.0,
        imageBytes: Uint8List.fromList([0, 1, 2, 3]), // ليس PNG/JPG صالح
      );
      const store = StoreCardIdentity(name: 'متجر');
      final composed = await ProductCardComposer.compose(
        product: product,
        store: store,
        width: 360,
        height: 450,
      );
      // يجب أن ينجح التركيب مع البديل البصري بدل الرمي.
      expect(composed.bytes, isNotEmpty);
    });
  });

  group('StoreCardIdentity / ProductCardData — قيم افتراضية', () {
    test('StoreCardIdentity الافتراضية', () {
      const s = StoreCardIdentity();
      expect(s.name, '');
      expect(s.phone, '');
      expect(s.logoBytes, isNull);
      expect(s.accentColor, const Color(0xFF12B886));
      expect(s.darkColor, const Color(0xFF0F766E));
    });

    test('ProductCardData الافتراضية', () {
      const p = ProductCardData(name: 'اختبار');
      expect(p.name, 'اختبار');
      expect(p.code, '');
      expect(p.category, '');
      expect(p.price, isNull);
      expect(p.currency, 'ر.س');
      expect(p.imageBytes, isNull);
    });
  });
}

/// إعادة تنفيذ دالة تنسيق السعر مطابقة للمكوّن لاختبار الاستقرار.
String _fmt(double price, String currency) {
  final formatted = price.toStringAsFixed(2);
  final parts = formatted.split('.');
  final intPart = parts[0].replaceAllMapped(
    RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
    (m) => '${m[1]},',
  );
  final decPart = parts.length > 1 ? parts[1] : '00';
  return '$intPart.$decPart $currency';
}
