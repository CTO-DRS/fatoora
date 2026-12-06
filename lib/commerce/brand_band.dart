/// شريط العلامة السفلي لكل صور البطاقات: الختم ثم التوقيع الثابت تحته
/// (تعليمة المالك). يُلصق أسفل البطاقة بدل رسمه داخلها كي لا يزاحم المحتوى.
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../branding.dart';
import 'card_layers.dart';
import 'product_card_composer.dart';

const String kSealAsset = 'assets/branding/seal.png';

class BrandBand {
  BrandBand._();

  static const int bandHeight = 215;
  static const double _seal = 112;

  static Uint8List? _sealBytes;

  static Future<ui.Image?> _loadSeal() async {
    try {
      _sealBytes ??= (await rootBundle.load(kSealAsset)).buffer.asUint8List();
      final codec = await ui.instantiateImageCodec(
        _sealBytes!,
        allowUpscaling: false,
      );
      final f = await codec.getNextFrame();
      codec.dispose();
      return f.image;
    } catch (_) {
      return null; // بلا ختم يبقى التوقيع النصي
    }
  }

  /// يلصق الشريط أسفل [card] ويرجع بطاقة أطول بـ [bandHeight].
  static Future<ComposedProductCard> wrap(
    ComposedProductCard card, {
    String offerText = '',
    Color accent = const Color(0xFF12B886),
  }) async {
    final codec = await ui.instantiateImageCodec(card.bytes);
    final frame = await codec.getNextFrame();
    codec.dispose();
    final src = frame.image;
    final w = src.width, h = src.height;

    // لون الشريط من متوسط آخر صف في البطاقة.
    final raw = await src.toByteData(format: ui.ImageByteFormat.rawRgba);
    var r = 0, g = 0, b = 0;
    if (raw != null) {
      final row = (h - 1) * w * 4;
      for (var x = 0; x < w; x++) {
        r += raw.getUint8(row + x * 4);
        g += raw.getUint8(row + x * 4 + 1);
        b += raw.getUint8(row + x * 4 + 2);
      }
      r ~/= w;
      g ~/= w;
      b ~/= w;
    }
    final bg = Color.fromARGB(255, r, g, b);
    final dark = bg.computeLuminance() < 0.45;

    final recorder = ui.PictureRecorder();
    final c = Canvas(recorder);
    c.drawImage(src, Offset.zero, Paint()..filterQuality = FilterQuality.high);
    CardLayers.ribbon(c, w.toDouble(), offerText, accent);
    final top = h.toDouble();
    c.drawRect(
      Rect.fromLTWH(0, top, w.toDouble(), bandHeight.toDouble()),
      Paint()..color = bg,
    );
    final seal = await _loadSeal();
    var y = top + 8;
    if (seal != null) {
      // الختم داكن الحبر فيوضع على قرص فاتح عند الخلفية الداكنة.
      final cx = w / 2;
      if (dark) {
        c.drawCircle(
          Offset(cx, y + _seal / 2),
          _seal / 2,
          Paint()..color = Colors.white.withValues(alpha: 0.94),
        );
      }
      c.drawImageRect(
        seal,
        Rect.fromLTWH(0, 0, seal.width.toDouble(), seal.height.toDouble()),
        Rect.fromLTWH(cx - _seal / 2, y, _seal, _seal),
        Paint()..filterQuality = FilterQuality.high,
      );
      seal.dispose();
    }
    y += _seal + 4;
    final lines = const [kCardSignatureLine1, kCardSignatureLine2];
    for (var i = 0; i < lines.length; i++) {
      final first = i == 0;
      final preferred = first
          ? (dark ? const Color(0xFFE8EFF2) : const Color(0xFF12304A))
          : (dark ? const Color(0xFF5FD3C6) : const Color(0xFF0E8C9A));
      final color = _readable(preferred, bg, dark);
      final p = TextPainter(
        text: TextSpan(
          text: lines[i],
          style: TextStyle(
            color: color,
            fontSize: 24,
            letterSpacing: first ? 1.0 : 0.8,
            fontFamily: 'NotoSansArabic',
            fontWeight: first ? FontWeight.w400 : FontWeight.w700,
          ),
        ),
        textDirection: ui.TextDirection.ltr,
        textAlign: TextAlign.center,
        maxLines: 1,
      )..layout(minWidth: w - 80.0, maxWidth: w - 80.0);
      p.paint(c, Offset(40, y));
      y += 30;
    }
    final picture = recorder.endRecording();
    final outH = h + bandHeight;
    final out = await picture.toImage(w, outH);
    final data = await out.toByteData(format: ui.ImageByteFormat.png);
    out.dispose();
    picture.dispose();
    src.dispose();
    return ComposedProductCard(
      bytes: data!.buffer.asUint8List(),
      width: w,
      height: outH,
    );
  }

  static double _contrast(Color a, Color b) {
    final l1 = a.computeLuminance() + 0.05, l2 = b.computeLuminance() + 0.05;
    return l1 > l2 ? l1 / l2 : l2 / l1;
  }

  /// يبقي اللون المفضل إن كان مقروءاً على الخلفية، وإلا كحلي/أبيض بحسب الأوضح.
  static Color _readable(Color preferred, Color bg, bool dark) {
    if (_contrast(preferred, bg) >= 4.0) return preferred;
    const navy = Color(0xFF0B1F33);
    return _contrast(navy, bg) >= _contrast(Colors.white, bg)
        ? navy
        : Colors.white;
  }
}
