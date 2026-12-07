/// تحسين صورة المنتج محلياً وبلا إنترنت: توازن أبيض لطيف، تمديد المستويات
/// (إضاءة وتباين)، رفع إضاءة الصور المعتمة، تشبع خفيف، وحدّة (Unsharp).
/// لا يكبّر الصورة أبداً (الحد الأقصى للضلع الأطول يُصغَّر فقط).
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

class PhotoEnhancer {
  PhotoEnhancer._();

  static const int maxSide = 1400;

  /// يعيد JPEG محسّناً، أو null إن تعذر فك الصورة.
  static Uint8List? enhance(Uint8List bytes) {
    try {
      var im = img.decodeImage(bytes);
      if (im == null || im.width < 8 || im.height < 8) return null;
      final longest = im.width > im.height ? im.width : im.height;
      if (longest > maxSide) {
        im = img.copyResize(
          im,
          width: im.width >= im.height ? maxSide : null,
          height: im.height > im.width ? maxSide : null,
        );
      }
      im = im.convert(numChannels: 3);
      _levels(im);
      im = img.adjustColor(im, saturation: 1.08, contrast: 1.04);
      im = img.convolution(
        im,
        filter: const [0, -1, 0, -1, 5, -1, 0, -1, 0],
        div: 1,
        amount: 0.55,
      );
      return Uint8List.fromList(img.encodeJpg(im, quality: 90));
    } catch (_) {
      return null;
    }
  }

  /// متوسط الإضاءة وانحرافها (لقياس أثر التحسين في الاختبارات).
  static (double mean, double std) lumaStats(Uint8List bytes) {
    final im = img.decodeImage(bytes);
    if (im == null) return (0, 0);
    var n = 0;
    var s = 0.0;
    var s2 = 0.0;
    for (final p in im) {
      final y = 0.299 * p.r + 0.587 * p.g + 0.114 * p.b;
      s += y;
      s2 += y * y;
      n++;
    }
    final m = s / n;
    return (
      m,
      math.sqrt((s2 / n - m * m).clamp(0, double.infinity).toDouble()),
    );
  }

  static void _levels(img.Image im) {
    final hist = List<int>.filled(256, 0);
    var sr = 0.0, sg = 0.0, sb = 0.0;
    var n = 0;
    for (final p in im) {
      final y = (0.299 * p.r + 0.587 * p.g + 0.114 * p.b).round().clamp(0, 255);
      hist[y]++;
      sr += p.r;
      sg += p.g;
      sb += p.b;
      n++;
    }
    int pct(double q) {
      final target = n * q;
      var acc = 0;
      for (var i = 0; i < 256; i++) {
        acc += hist[i];
        if (acc >= target) return i;
      }
      return 255;
    }

    var lo = pct(0.01);
    var hi = pct(0.99);
    if (hi - lo < 40) {
      // صورة مسطحة جداً: نوسّع حول المنتصف دون تضخيم الضجيج.
      final mid = (lo + hi) ~/ 2;
      lo = (mid - 20).clamp(0, 255);
      hi = (mid + 20).clamp(lo + 1, 255);
    }
    final mean = (sr + sg + sb) / (3 * n);
    // توازن أبيض بقوة 50% وبحدود آمنة 0.88..1.12.
    double wb(double avg) =>
        (1 + (mean / (avg == 0 ? 1 : avg) - 1) * 0.5).clamp(0.88, 1.12);
    final kr = wb(sr / n), kg = wb(sg / n), kb = wb(sb / n);
    final stretchedMean = ((mean - lo) * 255 / (hi - lo)).clamp(0, 255);
    final gamma = stretchedMean < 105
        ? 0.85
        : (stretchedMean > 170 ? 1.1 : 1.0);
    List<int> lut(double k) => List<int>.generate(256, (c) {
      var v = (c * k - lo) * 255 / (hi - lo);
      v = v.clamp(0, 255);
      v = 255 * _pow(v / 255, gamma);
      return v.round().clamp(0, 255);
    });
    final lr = lut(kr), lg = lut(kg), lb = lut(kb);
    for (final p in im) {
      p.r = lr[p.r.toInt().clamp(0, 255)];
      p.g = lg[p.g.toInt().clamp(0, 255)];
      p.b = lb[p.b.toInt().clamp(0, 255)];
    }
  }

  static double _pow(double x, double e) {
    if (e == 1.0) return x;
    return x <= 0 ? 0 : math.pow(x, e).toDouble();
  }
}
