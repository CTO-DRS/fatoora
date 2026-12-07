/// لوحة توقيع العميل — رسم بالإصبع وتحويله إلى PNG.
///
/// ورقة سفلية بمنطقة رسم بيدي فوق خط أساس، مع مسح وإعادة، والحفظ
/// يرمّز الرسم إلى صورة PNG بيضاء الخلفية ويعيد بايتاتها للمستدعي
/// (شاشة المعاينة تحفظها عبر SignatureService وتحديث المستند).
/// الألوان النعناعي #12B886 والتيل #0F766E فقط.
library;

import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// نقطة وقفزة واحدة في مسار التوقيع.
class _StrokePoint {
  const _StrokePoint(this.offset, this.isStart);
  final Offset offset;
  final bool isStart;
}

/// لوحة التوقيع — تُستدعى عبر `showCustomerSignatureSheet` ويعود
/// المستقبل بايتات PNG أو null عند الإلغاء.
class CustomerSignatureSheet extends StatefulWidget {
  const CustomerSignatureSheet({super.key, required this.customerName});

  /// اسم العميل للعرض في العنوان.
  final String customerName;

  @override
  State<CustomerSignatureSheet> createState() => _CustomerSignatureSheetState();
}

class _CustomerSignatureSheetState extends State<CustomerSignatureSheet> {
  static const Color mint = Color(0xFF12B886);
  static const Color teal = Color(0xFF0F766E);

  final List<_StrokePoint> _points = [];

  /// مفتاح منطقة الرسم — لالتقاط مقاسها الفعلي عند الترميز
  /// (إحداثيات الرسم نسبية لهذه المنطقة لا للورقة كاملة).
  final GlobalKey _canvasKey = GlobalKey();

  bool get _hasInk => _points.isNotEmpty;

  void _onDown(PointerDownEvent d) {
    setState(() {
      _points.add(_StrokePoint(d.localPosition, true));
    });
  }

  void _onMove(PointerMoveEvent d) {
    setState(() {
      _points.add(_StrokePoint(d.localPosition, false));
    });
  }

  void _clear() {
    setState(() => _points.clear());
    HapticFeedback.selectionClick();
  }

  /// ترميز المسار الحالي إلى صورة PNG بخلفية بيضاء وإطار خط أساس.
  Future<Uint8List> _encodePng(Size size, double pixelRatio) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final w = size.width * pixelRatio;
    final h = size.height * pixelRatio;
    canvas.scale(pixelRatio, pixelRatio);

    // خلفية بيضاء — توقيع واضح على أي طابعة.
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height),
      Paint()..color = Colors.white,
    );
    // خط الأساس بنفس موضع الرسم.
    final baselineY = size.height - 14;
    canvas.drawLine(
      Offset(24, baselineY),
      Offset(size.width - 24, baselineY),
      Paint()
        ..color = const Color(0xFFCBD5E1)
        ..strokeWidth = 1.2,
    );
    // الحبر.
    final ink = Paint()
      ..color = const Color(0xFF111827)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    _drawStrokes(canvas, _points, ink);

    final picture = recorder.endRecording();
    final image = await picture.toImage(w.toInt(), h.toInt());
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    return byteData!.buffer.asUint8List();
  }

  Future<void> _save() async {
    final ctx = _canvasKey.currentContext;
    final box = ctx?.findRenderObject() as RenderBox?;
    if (box == null || box.size.isEmpty || !_hasInk) return;
    final bytes = await _encodePng(box.size, 3.0);
    if (!mounted) return;
    Navigator.of(context).pop(bytes);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.draw_rounded, color: mint, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'توقيع العميل — ${widget.customerName}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  tooltip: 'مسح التوقيع',
                  onPressed: _hasInk ? _clear : null,
                  icon: const Icon(Icons.restart_alt_rounded),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'ليت العميل بالإصبع فوق الخط — يُحفظ في PDF فوق سطر '
              '«توقيع المشتري» ويبقى على الجهاز فقط',
              style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Container(
                key: _canvasKey,
                height: 190,
                color: Colors.white,
                // Listener (أحداث لمس خام) بدل GestureDetector: لوحة الرسم داخل
                // ورقة سفلية، وإيماءة السحب العمودي للورقة كانت تسرق اللمس.
                // EagerGestureRecognizer يفوز بساحة الإيماءات فور اللمس فلا تستولي
                // عليه الورقة ولا التمرير، فلا ينقطع الخط في منتصفه على الجهاز.
                child: RawGestureDetector(
                  gestures: {
                    EagerGestureRecognizer:
                        GestureRecognizerFactoryWithHandlers<
                          EagerGestureRecognizer
                        >(EagerGestureRecognizer.new, (_) {}),
                  },
                  behavior: HitTestBehavior.opaque,
                  child: Listener(
                    key: const Key('signature_pad'),
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: _onDown,
                    onPointerMove: _onMove,
                    child: CustomPaint(
                      painter: _SignaturePainter(
                        points: _points,
                        baselineColor: const Color(0xFFCBD5E1),
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(null),
                    child: const Text('إلغاء'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: teal),
                    onPressed: _hasInk ? _save : null,
                    icon: const Icon(Icons.check_rounded, size: 20),
                    label: const Text('حفظ التوقيع'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// يرسم الخطوط قطعاً مستقيمة قصيرة (drawLine) بدل مسار واحد طويل: أثبت على
/// محركات الرسم الأندرويدية، ويظهر الخط فوراً حتى لو كانت نقطة واحدة.
void _drawStrokes(Canvas canvas, List<_StrokePoint> pts, Paint ink) {
  final dot = Paint()
    ..color = ink.color
    ..style = PaintingStyle.fill;
  for (var i = 0; i < pts.length; i++) {
    final pt = pts[i];
    if (pt.isStart) {
      canvas.drawCircle(pt.offset, ink.strokeWidth / 2, dot);
    } else if (i > 0) {
      canvas.drawLine(pts[i - 1].offset, pt.offset, ink);
    }
  }
}

/// رسّام التوقيع داخل المنطقة: المسار + خط الأساس.
class _SignaturePainter extends CustomPainter {
  _SignaturePainter({required this.points, required this.baselineColor});

  final List<_StrokePoint> points;
  final Color baselineColor;

  @override
  void paint(Canvas canvas, Size size) {
    // خط الأساس عند ارتفاع الرسم الفعلي للوحة.
    const baselineY = 176.0;
    canvas.drawLine(
      Offset(12, baselineY),
      Offset(size.width - 12, baselineY),
      Paint()
        ..color = baselineColor
        ..strokeWidth = 1,
    );
    if (points.isEmpty) return;
    final ink = Paint()
      ..color = const Color(0xFF111827)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    _drawStrokes(canvas, points, ink);
  }

  @override
  bool shouldRepaint(covariant _SignaturePainter old) =>
      old.points.length != points.length;
}

/// فتح ورقة التوقيع — يعيد بايتات PNG أو null عند الإلغاء.
Future<Uint8List?> showCustomerSignatureSheet(
  BuildContext context, {
  required String customerName,
}) {
  return showModalBottomSheet<Uint8List>(
    context: context,
    isScrollControlled: true,
    enableDrag: false,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => CustomerSignatureSheet(customerName: customerName),
  );
}
