/// حفظ بطاقة المنتج من حوار المعاينة: المسار كاملاً من الضغط على «حفظ»
/// إلى كتابة الملف ونسخه للمعرض، مع رسالة نتيجة ظاهرة داخل الحوار.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:fatoora/screens/catalog_screen.dart';
import 'package:fatoora/services/card_save_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

Widget _host(CardPreviewDialog d) => MaterialApp(home: Scaffold(body: d));

void main() {
  group('CardSaveService', () {
    test('ينجح: يكتب الملف ثم ينسخ للمعرض', () async {
      String? written, galleryPath;
      final r = await CardSaveService.save(
        _png,
        fileName: 'a.png',
        writer: (b, n) async {
          written = n;
          return '/x/$n';
        },
        gallery: (p) async => galleryPath = p,
      );
      expect(written, 'a.png');
      expect(galleryPath, '/x/a.png');
      expect(r.inGallery, isTrue);
      expect(r.ok, isTrue);
    });

    test('فشل المعرض لا يلغي الحفظ داخل التطبيق ويُبلَّغ عنه', () async {
      final r = await CardSaveService.save(
        _png,
        writer: (b, n) async => '/x/$n',
        gallery: (p) async => throw Exception('denied'),
      );
      expect(r.inGallery, isFalse);
      expect(r.path, isNotNull);
      expect(r.ok, isTrue);
      expect(r.galleryError, contains('denied'));
    });

    test('فشل الكتابة لا يرمي ويعطي ok=false', () async {
      final r = await CardSaveService.save(
        _png,
        writer: (b, n) async => throw Exception('disk'),
        gallery: (p) async {},
      );
      expect(r.ok, isFalse);
    });
  });

  group('حوار المعاينة', () {
    testWidgets('الضغط على حفظ ينادي الحفظ ويظهر نجاحه داخل الحوار', (t) async {
      Uint8List? saved;
      await t.pumpWidget(
        _host(
          CardPreviewDialog(
            bytes: _png,
            productName: 'مطارات',
            saver: (b) async {
              saved = b;
              return const CardSaveResult(path: '/x/a.png', inGallery: true);
            },
          ),
        ),
      );
      expect(find.byKey(const Key('card_save_status')), findsNothing);
      await t.tap(find.byKey(const Key('card_save_button')));
      await t.pumpAndSettle();
      expect(saved, _png);
      expect(find.textContaining('تم الحفظ في معرض الصور'), findsOneWidget);
    });

    testWidgets('فشل الحفظ يظهر خطأ واضحاً ولا يبقى صامتاً', (t) async {
      await t.pumpWidget(
        _host(
          CardPreviewDialog(
            bytes: _png,
            productName: 'x',
            saver: (b) async =>
                const CardSaveResult(path: null, inGallery: false),
          ),
        ),
      );
      await t.tap(find.byKey(const Key('card_save_button')));
      await t.pumpAndSettle();
      expect(find.text('تعذر حفظ البطاقة.'), findsOneWidget);
    });

    testWidgets('حفظ داخل التطبيق فقط يُبلَّغ به صراحة', (t) async {
      await t.pumpWidget(
        _host(
          CardPreviewDialog(
            bytes: _png,
            productName: 'x',
            saver: (b) async =>
                const CardSaveResult(path: '/p/a.png', inGallery: false),
          ),
        ),
      );
      await t.tap(find.byKey(const Key('card_save_button')));
      await t.pumpAndSettle();
      expect(find.textContaining('داخل التطبيق فقط'), findsOneWidget);
    });
  });
}
