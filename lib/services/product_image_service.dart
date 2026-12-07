/// خدمة صور المنتجات — حفظ صور الكتالوج محلياً بمسارات نسبية.
///
/// تختار صورة من المعرض أو الكاميرا (عبر image_picker)، تنسخها إلى
/// مجلد صور المنتجات داخل ذاكرة التطبيق، وتعيد مساراً نسبياً يُخزَّن
/// في قاعدة البيانات. المسار النسبي يضمن بقاء الصورة صالحة عند نقل
/// قاعدة البيانات بين الأجهزة أو استعادتها من نسخة احتياطية — كل ما
/// يحتاجه التطبيق على الجهاز الجديد هو إعادة إنشاء المجلد ووضع الصور
/// فيه (يُنسخ مجلد الصور ضمن النسخة الاحتياطية الكاملة).
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// اسم مجلد صور المنتجات داخل ذاكرة التطبيق.
const String kProductImagesFolder = 'product_images';

/// بادئة أسماء ملفات صور المنتجات.
const String _kFilePrefix = 'prod_';

class ProductImageService {
  ProductImageService._();

  /// مجلد صور المنتجات داخل مجلد مستندات التطبيق (أو دعم التطبيق
  /// الخارجي على أندرويد إن توفر). يُنشأ إن لم يكن موجوداً.
  static Future<Directory> imagesDirectory() async {
    Directory baseDir;
    try {
      if (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS) {
        baseDir =
            (await getExternalStorageDirectory()) ??
            (await getApplicationDocumentsDirectory());
      } else {
        baseDir = await getApplicationDocumentsDirectory();
      }
    } catch (_) {
      baseDir = await getApplicationDocumentsDirectory();
    }
    final dir = Directory(p.join(baseDir.path, kProductImagesFolder));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// المسار الكامل لصورة من مسارها النسبي المُخزَّن في قاعدة البيانات.
  /// إن كان المسار فارغاً أو الصورة غير موجودة يعود null.
  static Future<File?> resolveFile(String relativePath) async {
    final trimmed = relativePath.trim();
    if (trimmed.isEmpty) return null;
    // مسار مطلق أصلاً (حالات الترقية التجريبية) — نعيده كما هو إن وُجد.
    if (p.isAbsolute(trimmed)) {
      final f = File(trimmed);
      return await f.exists() ? f : null;
    }
    final dir = await imagesDirectory();
    final f = File(p.join(dir.path, trimmed));
    return await f.exists() ? f : null;
  }

  /// اختيار صورة من المعرض وحفظها بمسار نسبي. يعود null إن ألغى
  /// المستخدم أو فشل الحفظ.
  static Future<String?> pickFromGallery({
    double maxWidth = 1024,
    int imageQuality = 85,
  }) => _pickAndSave(
    ImageSource.gallery,
    maxWidth: maxWidth,
    imageQuality: imageQuality,
  );

  /// التقاط صورة بالكاميرا وحفظها بمسار نسبي.
  static Future<String?> pickFromCamera({
    double maxWidth = 1024,
    int imageQuality = 85,
  }) => _pickAndSave(
    ImageSource.camera,
    maxWidth: maxWidth,
    imageQuality: imageQuality,
  );

  static Future<String?> _pickAndSave(
    ImageSource source, {
    required double maxWidth,
    required int imageQuality,
  }) async {
    try {
      final picker = ImagePicker();
      final xfile = await picker.pickImage(
        source: source,
        maxWidth: maxWidth,
        imageQuality: imageQuality,
        requestFullMetadata: false,
      );
      if (xfile == null) return null; // ألغى المستخدم.
      return await _savePickedFile(xfile);
    } catch (_) {
      return null;
    }
  }

  /// نسخ ملف صورة مُلتقط إلى مجلد صور المنتجات بإسم فريد وإعادة
  /// مساره النسبي.
  static Future<String?> _savePickedFile(XFile xfile) async {
    try {
      final dir = await imagesDirectory();
      final ext = _safeExtension(xfile.path);
      final name = '$_kFilePrefix${DateTime.now().microsecondsSinceEpoch}$ext';
      final dest = File(p.join(dir.path, name));
      // نسخ بدل النقل حتى لا نؤثر على المصدر (قد يكون كاش الكاميرا).
      final bytes = await xfile.readAsBytes();
      await dest.writeAsBytes(bytes, flush: true);
      // مسار نسبي فقط — يُحل عبر imagesDirectory() عند العرض.
      return name;
    } catch (_) {
      return null;
    }
  }

  /// حفظ بايتات صورة (مثلاً محسّنة) بمسار نسبي. null عند الفشل.
  static Future<String?> saveBytes(Uint8List bytes) async {
    try {
      final dir = await imagesDirectory();
      final name = '$_kFilePrefix${DateTime.now().microsecondsSinceEpoch}.jpg';
      await File(p.join(dir.path, name)).writeAsBytes(bytes, flush: true);
      return name;
    } catch (_) {
      return null;
    }
  }

  /// امتداد آمن (lowercase مع النقطة) أو سلسلة فارغة.
  static String _safeExtension(String path) {
    final ext = p.extension(path).toLowerCase();
    // نقبل امتدادات الصور الشائعة فقط؛ غير ذلك نحفظ بلا امتداد.
    const allowed = {'.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp'};
    return allowed.contains(ext) ? ext : '.jpg';
  }

  /// حذف صورة من مسارها النسبي. فشل الحذف لا يرمي (اجتهادي) — يُستخدم
  /// عند حذف صنف من الكتالوج أو استبدال صورته.
  static Future<void> deleteIfPossible(String relativePath) async {
    final trimmed = relativePath.trim();
    if (trimmed.isEmpty) return;
    try {
      final f = await resolveFile(trimmed);
      if (f != null && await f.exists()) await f.delete();
    } catch (_) {
      // تجاهل.
    }
  }

  /// هل مسار صورة نسبي يملك ملفاً فعلياً على القرص؟
  static Future<bool> exists(String relativePath) async {
    final f = await resolveFile(relativePath);
    return f != null;
  }
}
