/// تجهيز صور المستندات الممسوحة: قص حواف تلقائي متحفظ وتنظيف (إضاءة/تباين/حدّة).
/// نقي (حزمة image) ويعمل على isolate عبر compute. لا يكبّر الصورة أبداً.
library;

import 'dart:typed_data';

import 'package:image/image.dart' as img;

enum DocScanMode { color, gray }

class DocImage {
  DocImage._();

  static const int maxSide = 2000;

  /// يعيد (x0,y0,x1,y1) كنسب 0..1 لمنطقة الورقة، أو null إن لم تُكتشف بثقة.
  static (double, double, double, double)? detectPaper(img.Image im) {
    final scale = 200 / (im.width > im.height ? im.width : im.height);
    if (scale >= 1) return null;
    final s = img.copyResize(
      im,
      width: im.width >= im.height ? 200 : null,
      height: im.height > im.width ? 200 : null,
    );
    final w = s.width, h = s.height;
    final lum = List<double>.filled(w * h, 0);
    for (final p in s) {
      final y = 0.299 * p.r + 0.587 * p.g + 0.114 * p.b;
      lum[p.y * w + p.x] = y;
    }
    // عتبة بين الخلفية والورقة: منتصف بين متوسط الحافة والمئين 85.
    final sorted = [...lum]..sort();
    final hi = sorted[(sorted.length * 0.85).floor()];
    var edgeSum = 0.0, edgeN = 0;
    final bw = (w * 0.04).ceil(), bh = (h * 0.04).ceil();
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (x < bw || x >= w - bw || y < bh || y >= h - bh) {
          edgeSum += lum[y * w + x];
          edgeN++;
        }
      }
    }
    final edge = edgeSum / edgeN;
    if (hi - edge < 35) return null; // لا فرق كافٍ بين الورقة والخلفية.
    final thr = (hi + edge) / 2;
    final rows = List<int>.filled(h, 0), cols = List<int>.filled(w, 0);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (lum[y * w + x] > thr) {
          rows[y]++;
          cols[x]++;
        }
      }
    }
    int first(List<int> a, int need) {
      for (var i = 0; i < a.length; i++) {
        if (a[i] >= need) return i;
      }
      return 0;
    }

    int last(List<int> a, int need) {
      for (var i = a.length - 1; i >= 0; i--) {
        if (a[i] >= need) return i;
      }
      return a.length - 1;
    }

    final x0 = first(cols, (h * 0.15).ceil());
    final x1 = last(cols, (h * 0.15).ceil());
    final y0 = first(rows, (w * 0.15).ceil());
    final y1 = last(rows, (w * 0.15).ceil());
    if (x1 <= x0 || y1 <= y0) return null;
    final area = (x1 - x0 + 1) * (y1 - y0 + 1) / (w * h);
    if (area < 0.35 || area > 0.92) return null;
    // إزاحة صغيرة للداخل تُخفي شريط الخلفية الرفيع عند الحافة.
    final mx = -w * 0.006, my = -h * 0.006;
    return (
      ((x0 - mx) / w).clamp(0.0, 1.0),
      ((y0 - my) / h).clamp(0.0, 1.0),
      ((x1 + 1 + mx) / w).clamp(0.0, 1.0),
      ((y1 + 1 + my) / h).clamp(0.0, 1.0),
    );
  }

  /// قص + تنظيف. يعيد JPEG، أو null إن تعذر فك الصورة.
  static Uint8List? prepare(
    Uint8List bytes, {
    DocScanMode mode = DocScanMode.color,
    bool autoCrop = true,
  }) {
    try {
      var im = img.decodeImage(bytes);
      if (im == null || im.width < 16 || im.height < 16) return null;
      im = img.bakeOrientation(im);
      if (autoCrop) {
        final r = detectPaper(im);
        if (r != null) {
          final x = (r.$1 * im.width).round();
          final y = (r.$2 * im.height).round();
          final w = ((r.$3 - r.$1) * im.width).round();
          final h = ((r.$4 - r.$2) * im.height).round();
          im = img.copyCrop(im, x: x, y: y, width: w, height: h);
        }
      }
      final longest = im.width > im.height ? im.width : im.height;
      if (longest > maxSide) {
        im = img.copyResize(
          im,
          width: im.width >= im.height ? maxSide : null,
          height: im.height > im.width ? maxSide : null,
        );
      }
      im = im.convert(numChannels: 3);
      if (mode == DocScanMode.gray) im = img.grayscale(im);
      _stretch(im);
      im = img.convolution(
        im,
        filter: const [0, -1, 0, -1, 5, -1, 0, -1, 0],
        div: 1,
        amount: 0.5,
      );
      return Uint8List.fromList(img.encodeJpg(im, quality: 88));
    } catch (_) {
      return null;
    }
  }

  /// تمديد المستويات: الورقة تقترب من الأبيض والحبر من الأسود (مئين 2/98).
  static void _stretch(img.Image im) {
    final hist = List<int>.filled(256, 0);
    var n = 0;
    for (final p in im) {
      hist[(0.299 * p.r + 0.587 * p.g + 0.114 * p.b).round().clamp(0, 255)]++;
      n++;
    }
    int pct(double q) {
      var acc = 0;
      for (var i = 0; i < 256; i++) {
        acc += hist[i];
        if (acc >= n * q) return i;
      }
      return 255;
    }

    final lo = pct(0.02), hi = pct(0.98);
    if (hi - lo < 30) return;
    final lut = List<int>.generate(
      256,
      (c) => ((c - lo) * 255 / (hi - lo)).round().clamp(0, 255),
    );
    for (final p in im) {
      p.r = lut[p.r.toInt().clamp(0, 255)];
      p.g = lut[p.g.toInt().clamp(0, 255)];
      p.b = lut[p.b.toInt().clamp(0, 255)];
    }
  }
}
