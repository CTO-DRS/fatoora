import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../scanning/image_crop_service.dart';

/// شاشة قص صورة الفاتورة قبل القراءة الضوئية: تُظهر الصورة مع أربع مقابض
/// قابلة للسحب تحدّد منطقة القص، وتُعيد [CropRect] كسورٍ من الصورة
/// الأصلية عند التأكيد، أو null عند التخطّي.
class ImageCropScreen extends StatefulWidget {
  const ImageCropScreen({super.key, required this.imagePath});

  final String imagePath;

  @override
  State<ImageCropScreen> createState() => _ImageCropScreenState();
}

class _ImageCropScreenState extends State<ImageCropScreen> {
  // مواضع المقابض الأربع كسورٍ من الصندوق المعروض (0..1).
  double _x1 = 0.05, _y1 = 0.05; // أعلى يسار
  double _x2 = 0.95, _y2 = 0.05; // أعلى يمين
  double _x3 = 0.05, _y3 = 0.95; // أسفل يسار
  double _x4 = 0.95, _y4 = 0.95; // أسفل يمين
  double _aspect = 1.0;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _loadAspect();
  }

  Future<void> _loadAspect() async {
    try {
      final bytes = await File(widget.imagePath).readAsBytes();
      final decoded = img.decodeImage(Uint8List.fromList(bytes));
      if (decoded != null && decoded.width > 0 && decoded.height > 0) {
        setState(() {
          _aspect = decoded.width / decoded.height;
          _ready = true;
        });
        return;
      }
    } catch (_) {
      // نتجاهل ونعرض بنسبة 1:1.
    }
    if (mounted) setState(() => _ready = true);
  }

  CropRect _rect() {
    final left = [_x1, _x3].reduce((a, b) => a < b ? a : b);
    final right = [_x2, _x4].reduce((a, b) => a > b ? a : b);
    final top = [_y1, _y2].reduce((a, b) => a < b ? a : b);
    final bottom = [_y3, _y4].reduce((a, b) => a > b ? a : b);
    return CropRect(
      x: left.clamp(0.0, 0.99),
      y: top.clamp(0.0, 0.99),
      width: (right - left).clamp(0.01, 1.0),
      height: (bottom - top).clamp(0.01, 1.0),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('قص الصورة'),
        backgroundColor: Colors.black87,
        foregroundColor: Colors.white,
        // ثيم التطبيق يلوّن عنوان الشريط بالأخضر الداكن فيضيع على الأسود.
        titleTextStyle: const TextStyle(
          color: Colors.white,
          fontSize: 18,
          fontWeight: FontWeight.bold,
        ),
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: !_ready
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: Column(
                children: [
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, cons) {
                        // صندوق العرض بنفس نسبة الصورة فلا تشوّه محتواها
                        // وتطابق إحداثيات المقابض مع كسور الصورة الأصلية.
                        final boxW = cons.maxWidth;
                        final boxH = cons.maxHeight;
                        final fitAspect = _aspect > 0 ? boxW / boxH : 1.0;
                        double dispW, dispH;
                        if (_aspect > fitAspect) {
                          dispW = boxW;
                          dispH = boxW / (_aspect > 0 ? _aspect : 1);
                        } else {
                          dispH = boxH;
                          dispW = boxH * (_aspect > 0 ? _aspect : 1);
                        }
                        return Center(
                          child: SizedBox(
                            width: dispW,
                            height: dispH,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                ColoredBox(
                                  color: Colors.white,
                                  child: Image.file(
                                    File(widget.imagePath),
                                    fit: BoxFit.fill,
                                  ),
                                ),
                                CustomPaint(
                                  painter: _CropOverlayPainter(
                                    rect: _rect(),
                                    color: const Color(0xFF12B886),
                                  ),
                                ),
                                _handle(dispW: dispW, dispH: dispH, which: 1),
                                _handle(dispW: dispW, dispH: dispH, which: 2),
                                _handle(dispW: dispW, dispH: dispH, which: 3),
                                _handle(dispW: dispW, dispH: dispH, which: 4),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => Navigator.of(context).pop(null),
                            icon: const Icon(Icons.close_rounded),
                            label: const Text('تخطّي القص'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: BorderSide(color: scheme.outline),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () => Navigator.of(context).pop(_rect()),
                            icon: const Icon(Icons.check_rounded),
                            label: const Text('تأكيد القص'),
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF12B886),
                              foregroundColor: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _handle({
    required double dispW,
    required double dispH,
    required int which,
  }) {
    double fx, fy;
    switch (which) {
      case 1:
        fx = _x1;
        fy = _y1;
        break;
      case 2:
        fx = _x2;
        fy = _y2;
        break;
      case 3:
        fx = _x3;
        fy = _y3;
        break;
      default:
        fx = _x4;
        fy = _y4;
    }
    final size = 28.0;
    return Positioned(
      left: fx * dispW - size / 2,
      top: fy * dispH - size / 2,
      child: GestureDetector(
        onPanUpdate: (d) {
          setState(() {
            final nx = ((fx * dispW + d.delta.dx) / dispW).clamp(0.0, 1.0);
            final ny = ((fy * dispH + d.delta.dy) / dispH).clamp(0.0, 1.0);
            switch (which) {
              case 1:
                _x1 = nx;
                _y1 = ny;
                break;
              case 2:
                _x2 = nx;
                _y2 = ny;
                break;
              case 3:
                _x3 = nx;
                _y3 = ny;
                break;
              default:
                _x4 = nx;
                _y4 = ny;
            }
          });
        },
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFF0F766E), width: 2.5),
          ),
        ),
      ),
    );
  }
}

class _CropOverlayPainter extends CustomPainter {
  const _CropOverlayPainter({required this.rect, required this.color});

  final CropRect rect;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final left = rect.x * size.width;
    final top = rect.y * size.height;
    final w = rect.width * size.width;
    final h = rect.height * size.height;
    final dim = Paint()..color = Colors.black.withValues(alpha: 0.45);
    // تعتيم الخارج.
    canvas.drawRect(Offset.zero & size, dim);
    final clear = Paint()
      ..color = const Color(0x00000000)
      ..blendMode = BlendMode.clear;
    canvas.drawRect(Rect.fromLTWH(left, top, w, h), clear);
    // إطار المنطقة.
    final border = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    canvas.drawRect(Rect.fromLTWH(left, top, w, h), border);
  }

  @override
  bool shouldRepaint(covariant _CropOverlayPainter old) =>
      old.rect.x != rect.x ||
      old.rect.y != rect.y ||
      old.rect.width != rect.width ||
      old.rect.height != rect.height;
}
