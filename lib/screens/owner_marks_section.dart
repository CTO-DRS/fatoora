/// إعدادات التوقيع والختم: رسم أو رفع صورة، واختيار قالب تخطيط يُطبع تلقائياً
/// على كل المستندات. توقيع العلامة الثابت يبقى كما هو.
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/owner_marks_service.dart';
import 'customer_signature_sheet.dart';

/// معاينة قالب بنفس نِسَب كتلة الـPDF.
class OwnerMarksPreview extends StatelessWidget {
  const OwnerMarksPreview({
    super.key,
    required this.layout,
    this.signature,
    this.stamp,
  });
  final OwnerMarkLayout layout;
  final Uint8List? signature;
  final Uint8List? stamp;

  Widget _img(Uint8List? b, double h, IconData fallback) => b != null
      ? Image.memory(b, height: h, fit: BoxFit.contain)
      : SizedBox(
          height: h,
          child: Icon(fallback, size: h * .8, color: Colors.black26),
        );

  @override
  Widget build(BuildContext context) {
    Widget sig(Uint8List? b, double h) => _img(b, h, Icons.draw_rounded);
    Widget st(Uint8List? b, double h) => _img(b, h, Icons.verified_outlined);
    Widget cap(String t) => Text(t, style: const TextStyle(fontSize: 8));
    Widget line(double w) => Container(
      width: w,
      height: 0.8,
      color: Colors.grey,
      margin: const EdgeInsets.symmetric(vertical: 2),
    );
    final w = switch (layout) {
      OwnerMarkLayout.sideBySide => Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [st(stamp, 42), const SizedBox(width: 8), sig(signature, 42)],
      ),
      OwnerMarkLayout.overlap => SizedBox(
        width: 96,
        height: 52,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Opacity(opacity: .8, child: st(stamp, 50)),
            Transform.translate(
              offset: const Offset(10, 4),
              child: sig(signature, 30),
            ),
          ],
        ),
      ),
      OwnerMarkLayout.stacked => Column(
        mainAxisSize: MainAxisSize.min,
        children: [sig(signature, 26), st(stamp, 34)],
      ),
      OwnerMarkLayout.captioned => Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [st(stamp, 36), line(54), cap('الختم')],
          ),
          const SizedBox(width: 8),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [sig(signature, 30), line(70), cap('التوقيع')],
          ),
        ],
      ),
      OwnerMarkLayout.bigStamp => Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [st(stamp, 56), const SizedBox(width: 4), sig(signature, 22)],
      ),
    };
    return Directionality(textDirection: TextDirection.ltr, child: w);
  }
}

class OwnerMarksSection extends StatefulWidget {
  const OwnerMarksSection({super.key});
  @override
  State<OwnerMarksSection> createState() => _OwnerMarksSectionState();
}

class _OwnerMarksSectionState extends State<OwnerMarksSection> {
  OwnerMarksState? _s;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final s = await OwnerMarksService.load();
    if (mounted) setState(() => _s = s);
  }

  void _msg(String t) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _draw(bool stamp) async {
    final bytes = await showCustomerSignatureSheet(
      context,
      customerName: stamp ? 'الختم' : 'صاحب المنشأة',
    );
    if (bytes == null) return;
    await _store(bytes, stamp);
  }

  Future<void> _upload(bool stamp) async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (x == null) return;
      await _store(await x.readAsBytes(), stamp);
    } catch (_) {
      _msg('تعذر اختيار الصورة');
    }
  }

  Future<void> _store(Uint8List raw, bool stamp) async {
    final ok = stamp
        ? await OwnerMarksService.saveStamp(raw)
        : await OwnerMarksService.saveSignature(raw);
    if (!ok) {
      _msg('تعذر قراءة الصورة');
      return;
    }
    await _reload();
  }

  Widget _slot({
    required String title,
    required Uint8List? bytes,
    required bool stamp,
    required Key key,
  }) => Expanded(
    child: Card(
      key: key,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Container(
              height: 64,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: Colors.black12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: bytes == null
                  ? const Text('لا يوجد', style: TextStyle(fontSize: 11))
                  : Image.memory(bytes, height: 56, fit: BoxFit.contain),
            ),
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                TextButton(
                  key: Key(stamp ? 'mark_draw_stamp' : 'mark_draw_sig'),
                  onPressed: () => _draw(stamp),
                  child: const Text('رسم'),
                ),
                TextButton(
                  key: Key(stamp ? 'mark_upload_stamp' : 'mark_upload_sig'),
                  onPressed: () => _upload(stamp),
                  child: const Text('رفع صورة'),
                ),
                if (bytes != null)
                  TextButton(
                    onPressed: () async {
                      stamp
                          ? await OwnerMarksService.clearStamp()
                          : await OwnerMarksService.clearSignature();
                      await _reload();
                    },
                    child: const Text('حذف'),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = _s;
    if (s == null) return const Center(child: CircularProgressIndicator());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          key: const Key('marks_enabled'),
          contentPadding: EdgeInsets.zero,
          title: const Text('طباعة التوقيع والختم على المستندات'),
          subtitle: const Text('فواتير، سندات، كشوف، وتقارير.'),
          value: s.enabled,
          onChanged: (v) async {
            await OwnerMarksService.setEnabled(v);
            await _reload();
          },
        ),
        Row(
          children: [
            _slot(
              title: 'توقيعي',
              bytes: s.signature,
              stamp: false,
              key: const Key('slot_signature'),
            ),
            _slot(
              title: 'ختم المنشأة',
              bytes: s.stamp,
              stamp: true,
              key: const Key('slot_stamp'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Text(
          'اختر القالب',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final l in OwnerMarkLayout.values)
              InkWell(
                key: Key('layout_${l.name}'),
                borderRadius: BorderRadius.circular(10),
                onTap: () async {
                  await OwnerMarksService.setLayout(l);
                  await _reload();
                },
                child: Container(
                  width: 150,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: l == s.layout
                          ? Theme.of(context).colorScheme.primary
                          : Colors.black12,
                      width: l == s.layout ? 2 : 1,
                    ),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: SizedBox(
                          height: 62,
                          child: FittedBox(
                            child: OwnerMarksPreview(
                              layout: l,
                              signature: s.signature,
                              stamp: s.stamp,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l.label,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        const Text(
          'توقيع العلامة الثابت أسفل المستندات يبقى كما هو دائماً.',
          style: TextStyle(fontSize: 11),
        ),
      ],
    );
  }
}
