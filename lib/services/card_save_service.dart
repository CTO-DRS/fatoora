/// حفظ بطاقة المنتج: نسخة في مجلد التطبيق (للمشاركة) + نسخة في معرض الصور
/// حتى يجدها المستخدم. كان الحفظ سابقاً يكتب في مجلد التطبيق الخاص فقط
/// ويعرض رسالة خلف الحوار، فيبدو كأن شيئاً لم يُحفظ.
library;

import 'dart:typed_data';

import 'package:gal/gal.dart';

import 'file_service.dart';

class CardSaveResult {
  const CardSaveResult({
    required this.path,
    required this.inGallery,
    this.galleryError,
  });

  /// مسار النسخة داخل مجلد التطبيق (null إن فشلت الكتابة كلياً).
  final String? path;
  final bool inGallery;
  final String? galleryError;

  bool get ok => inGallery || path != null;
}

typedef CardFileWriter =
    Future<String> Function(Uint8List bytes, String fileName);
typedef CardGalleryWriter = Future<void> Function(String path);

class CardSaveService {
  CardSaveService._();

  static Future<String> _defaultWriter(Uint8List bytes, String name) =>
      FileService.saveBytes(bytes, name, folder: 'Fatoora_Cards');

  static Future<void> _defaultGallery(String path) =>
      Gal.putImage(path, album: 'Fatoora');

  /// يحفظ البطاقة. لا يرمي أبداً: النتيجة تصف ما نجح.
  static Future<CardSaveResult> save(
    Uint8List bytes, {
    String? fileName,
    CardFileWriter? writer,
    CardGalleryWriter? gallery,
  }) async {
    final name =
        fileName ?? 'product_card_${DateTime.now().millisecondsSinceEpoch}.png';
    String? path;
    try {
      path = await (writer ?? _defaultWriter)(bytes, name);
    } catch (_) {
      path = null;
    }
    if (path == null) {
      return const CardSaveResult(path: null, inGallery: false);
    }
    try {
      await (gallery ?? _defaultGallery)(path);
      return CardSaveResult(path: path, inGallery: true);
    } catch (e) {
      return CardSaveResult(
        path: path,
        inGallery: false,
        galleryError: e.toString(),
      );
    }
  }
}
