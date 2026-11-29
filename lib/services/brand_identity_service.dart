import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// ألوان مستخرجة من أكثر الألوان ظهوراً في الشعار مع لونين متناغمين.
class BrandColorPalette {
  const BrandColorPalette({
    required this.primary,
    required this.secondary,
    required this.accent,
  });

  final int primary;
  final int secondary;
  final int accent;

  List<int> get colors => [primary, secondary, accent];
}

class StoredBrandLogo {
  const StoredBrandLogo({required this.path, required this.palette});

  final String path;
  final BrandColorPalette palette;
}

/// أدوات الشعار والهوية. لا ترسل هذه الخدمة الصور أو ألوانها خارج الجهاز.
class BrandIdentityService {
  BrandIdentityService._();

  static const int maxLogoBytes = 3 * 1024 * 1024;
  static const List<String> _extensions = ['.png', '.jpg', '.jpeg'];
  static const int _fallbackPrimary = 0xFF059669;

  /// يقرأ الشعار بحجم أخذ عينة صغير، ثم يقترح اللونين الأكثر بروزاً
  /// ويولّد لوناً ثالثاً متناغماً عند غياب لون ثانٍ واضح.
  static Future<BrandColorPalette> analyzeLogo(Uint8List bytes) async {
    if (bytes.isEmpty || bytes.lengthInBytes > maxLogoBytes) {
      throw const FormatException('حجم صورة الشعار غير صالح');
    }

    ui.Codec? codec;
    ui.Image? image;
    try {
      codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: 64,
        targetHeight: 64,
        allowUpscaling: false,
      );
      final frame = await codec.getNextFrame();
      image = frame.image;
      final pixels = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (pixels == null) {
        throw const FormatException('تعذر قراءة ألوان صورة الشعار');
      }

      final histogram = <int, int>{};
      for (var offset = 0; offset + 3 < pixels.lengthInBytes; offset += 4) {
        final alpha = pixels.getUint8(offset + 3);
        if (alpha < 96) continue;
        final red = pixels.getUint8(offset);
        final green = pixels.getUint8(offset + 1);
        final blue = pixels.getUint8(offset + 2);
        // لا نسمح لخلفية بيضاء شائعة بأن تطغى على لون الشعار.
        if (red > 246 && green > 246 && blue > 246) continue;
        final bucket = ((red >> 3) << 10) | ((green >> 3) << 5) | (blue >> 3);
        histogram.update(bucket, (count) => count + 1, ifAbsent: () => 1);
      }

      final ranked = histogram.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final primary = ranked.isEmpty
          ? _fallbackPrimary
          : _colorFromBucket(ranked.first.key);
      int? secondary;
      for (final entry in ranked.skip(1)) {
        final candidate = _colorFromBucket(entry.key);
        if (_distance(primary, candidate) >= 72) {
          secondary = candidate;
          break;
        }
      }
      secondary ??= _rotateHue(primary, 34, saturation: 0.62, lightness: 0.48);
      final accent = _rotateHue(
        primary,
        178,
        saturation: 0.55,
        lightness: 0.48,
      );
      return BrandColorPalette(
        primary: primary,
        secondary: secondary,
        accent: accent,
      );
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('صيغة صورة الشعار غير مدعومة أو تالفة');
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  /// يتحقق من ملف PNG/JPG، ثم ينسخه إلى مجلد خاص بالتطبيق.
  /// لا يحتفظ بمسار ملف المصدر الذي اختاره المستخدم.
  static Future<StoredBrandLogo> storeLogo(
    String sourcePath, {
    Directory? supportDirectory,
  }) async {
    final source = File(sourcePath);
    if (!await source.exists()) {
      throw const FileSystemException('ملف الشعار غير موجود');
    }
    final extension = p.extension(sourcePath).toLowerCase();
    if (!_extensions.contains(extension)) {
      throw const FormatException('اختر صورة PNG أو JPG');
    }
    final length = await source.length();
    if (length <= 0 || length > maxLogoBytes) {
      throw const FormatException('يجب ألا يتجاوز حجم الشعار 3 ميجابايت');
    }
    final bytes = await source.readAsBytes();
    final palette = await analyzeLogo(bytes);
    final root = supportDirectory ?? await getApplicationSupportDirectory();
    final logoDirectory = Directory(p.join(root.path, 'fatoora', 'brand'));
    await logoDirectory.create(recursive: true);

    final destination = File(
      p.join(
        logoDirectory.path,
        'logo_${DateTime.now().microsecondsSinceEpoch}$extension',
      ),
    );
    final temporary = File('${destination.path}.tmp');
    try {
      await temporary.writeAsBytes(bytes, flush: true);
      await temporary.rename(destination.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }

    // بعد كتابة النسخة الجديدة بنجاح، نحذف نسخ الشعار القديمة التي أنشأها التطبيق.
    await for (final entity in logoDirectory.list()) {
      if (entity is File &&
          entity.path != destination.path &&
          p.basename(entity.path).startsWith('logo_') &&
          _extensions.contains(p.extension(entity.path).toLowerCase())) {
        await entity.delete();
      }
    }
    return StoredBrandLogo(path: destination.path, palette: palette);
  }

  /// يقرأ ملفاً أنشأه التطبيق داخل مجلده المحلي المخصص فقط.
  static Future<Uint8List?> readStoredLogo(
    String? storedPath, {
    Directory? supportDirectory,
  }) async {
    if (storedPath == null || storedPath.trim().isEmpty) return null;
    try {
      final root = supportDirectory ?? await getApplicationSupportDirectory();
      final logoDirectory = p.normalize(
        p.absolute(p.join(root.path, 'fatoora', 'brand')),
      );
      final path = p.normalize(p.absolute(storedPath));
      if (!p.isWithin(logoDirectory, path) ||
          p.dirname(path) != logoDirectory ||
          !p.basename(path).startsWith('logo_') ||
          !_extensions.contains(p.extension(path).toLowerCase())) {
        return null;
      }
      final file = File(path);
      if (!await file.exists()) return null;
      final length = await file.length();
      if (length <= 0 || length > maxLogoBytes) return null;
      final bytes = await file.readAsBytes();
      await analyzeLogo(bytes);
      return bytes;
    } catch (_) {
      return null;
    }
  }

  /// يحذف شعاراً داخل مجلد التطبيق فقط.
  static Future<void> deleteStoredLogo(
    String? storedPath, {
    Directory? supportDirectory,
  }) async {
    final bytes = await readStoredLogo(
      storedPath,
      supportDirectory: supportDirectory,
    );
    if (bytes == null || storedPath == null) return;
    try {
      final root = supportDirectory ?? await getApplicationSupportDirectory();
      final logoDirectory = p.normalize(
        p.absolute(p.join(root.path, 'fatoora', 'brand')),
      );
      final path = p.normalize(p.absolute(storedPath));
      if (p.isWithin(logoDirectory, path) && p.dirname(path) == logoDirectory) {
        await File(path).delete();
      }
    } catch (_) {
      // يبقى حذف الملف أفضل جهد؛ لا يمنع مسح الإعداد المحفوظ.
    }
  }

  static int _colorFromBucket(int bucket) {
    final red = (((bucket >> 10) & 31) * 8 + 4).clamp(0, 255).toInt();
    final green = (((bucket >> 5) & 31) * 8 + 4).clamp(0, 255).toInt();
    final blue = ((bucket & 31) * 8 + 4).clamp(0, 255).toInt();
    return Color.fromARGB(255, red, green, blue).value;
  }

  static int _distance(int first, int second) {
    final r1 = (first >> 16) & 0xFF;
    final g1 = (first >> 8) & 0xFF;
    final b1 = first & 0xFF;
    final r2 = (second >> 16) & 0xFF;
    final g2 = (second >> 8) & 0xFF;
    final b2 = second & 0xFF;
    final dr = r1 - r2;
    final dg = g1 - g2;
    final db = b1 - b2;
    return math.sqrt((dr * dr + dg * dg + db * db).toDouble()).round();
  }

  static int _rotateHue(
    int colorValue,
    double degrees, {
    required double saturation,
    required double lightness,
  }) {
    final color = Color(colorValue);
    final hsl = HSLColor.fromColor(color);
    final hue = (hsl.hue + degrees) % 360;
    return hsl
        .withHue(hue)
        .withSaturation(saturation.clamp(0.25, 0.85).toDouble())
        .withLightness(lightness.clamp(0.30, 0.68).toDouble())
        .toColor()
        .value;
  }
}
