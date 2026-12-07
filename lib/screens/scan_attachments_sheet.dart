/// مرفقات سجل (فاتورة/سند): عرض المستندات الممسوحة المرتبطة وإضافة مسح جديد وفكّ الربط.
library;

import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../database/db_helper.dart';
import '../models/scan_record.dart';
import '../scanning/doc_image.dart';
import '../scanning/document_kind.dart';
import '../services/product_image_service.dart';

Uint8List? _prep(Uint8List b) => DocImage.prepare(b);

Future<void> showScanAttachments(
  BuildContext context, {
  required String linkedType,
  required int linkedId,
  required String label,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _AttachmentsSheet(
      linkedType: linkedType,
      linkedId: linkedId,
      label: label,
    ),
  );
}

class _AttachmentsSheet extends StatefulWidget {
  const _AttachmentsSheet({
    required this.linkedType,
    required this.linkedId,
    required this.label,
  });
  final String linkedType;
  final int linkedId;
  final String label;

  @override
  State<_AttachmentsSheet> createState() => _AttachmentsSheetState();
}

class _AttachmentsSheetState extends State<_AttachmentsSheet> {
  List<ScanRecord> _items = [];
  bool _busy = false;
  String? _note;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await DbHelper.instance.getScans(
        linkedType: widget.linkedType,
        linkedId: widget.linkedId,
      );
      if (mounted) setState(() => _items = r);
    } catch (_) {}
  }

  Future<void> _add(ImageSource src) async {
    if (_busy) return;
    final x = await ImagePicker().pickImage(source: src, imageQuality: 92);
    if (x == null) return;
    setState(() => _busy = true);
    final out = await compute(_prep, await x.readAsBytes());
    final name = out == null ? null : await ProductImageService.saveBytes(out);
    if (name == null) {
      if (mounted) {
        setState(() {
          _busy = false;
          _note = 'تعذر حفظ المرفق.';
        });
      }
      return;
    }
    await DbHelper.instance.saveScan(
      ScanRecord(
        createdAtIso: DateTime.now().toIso8601String(),
        title: 'مرفق ${widget.label}',
        pages: [name],
        linkedType: widget.linkedType,
        linkedId: widget.linkedId,
      ),
    );
    if (mounted) setState(() => _busy = false);
    await _load();
  }

  Future<void> _detach(ScanRecord r) async {
    // فكّ الربط يُبقي المستند في الأرشيف.
    await DbHelper.instance.saveScan(
      ScanRecord(
        id: r.id,
        createdAtIso: r.createdAtIso,
        kind: r.kind,
        title: r.title,
        text: r.text,
        fields: r.fields,
        pages: r.pages,
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'مرفقات ${widget.label}',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 8),
              if (_items.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('لا توجد مرفقات بعد.', key: Key('attach_empty')),
                ),
              for (final r in _items)
                ListTile(
                  key: Key('attach_${r.id}'),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.attach_file_rounded),
                  title: Text(r.title.isEmpty ? 'مستند' : r.title),
                  subtitle: Text(
                    '${DocKindX.fromApi(r.kind).label} · ${r.pages.length} صفحة',
                  ),
                  trailing: IconButton(
                    tooltip: 'فك الربط',
                    icon: const Icon(Icons.link_off_rounded),
                    onPressed: () => _detach(r),
                  ),
                ),
              if (_note != null) Text(_note!),
              if (_busy) const LinearProgressIndicator(minHeight: 2),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      key: const Key('attach_camera'),
                      onPressed: _busy ? null : () => _add(ImageSource.camera),
                      icon: const Icon(Icons.photo_camera_rounded),
                      label: const Text('تصوير'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('attach_gallery'),
                      onPressed: _busy ? null : () => _add(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_rounded),
                      label: const Text('من المعرض'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
