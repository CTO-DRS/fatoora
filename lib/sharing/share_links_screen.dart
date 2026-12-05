import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import 'share_link_service.dart';

/// إدارة روابط المشاركة الآمنة: نسخ/مشاركة/إلغاء. ألوان الهوية #12B886/#0F766E.
class ShareLinksScreen extends StatefulWidget {
  const ShareLinksScreen({super.key, ShareLinkService? service})
    : _service = service;

  final ShareLinkService? _service;

  @override
  State<ShareLinksScreen> createState() => _ShareLinksScreenState();
}

class _ShareLinksScreenState extends State<ShareLinksScreen> {
  late final ShareLinkService _svc = widget._service ?? ShareLinkService();
  List<ShareLinkRecord> _items = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await _svc.pruneExpired();
    final l = await _svc.list();
    if (!mounted) return;
    setState(() {
      _items = l;
      _loading = false;
    });
  }

  String _date(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  Future<void> _revoke(ShareLinkRecord r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('إلغاء الرابط؟'),
        content: const Text('سيتوقف الرابط عن العمل فوراً لكل من أرسلته إليه.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('تراجع'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('إلغاء الرابط'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _svc.revoke(r);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('أُلغي الرابط')));
      await _load();
    } on ShareLinkException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('روابط المشاركة الآمنة')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'لا توجد روابط بعد. افتح أي مستند واختر «مشاركة برابط آمن».\nالملف يُشفَّر على جهازك والمفتاح داخل الرابط فقط.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: _items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, i) {
                final r = _items[i];
                return Card(
                  child: ListTile(
                    leading: const Icon(
                      Icons.lock_outline_rounded,
                      color: Color(0xFF12B886),
                    ),
                    title: Text(r.label.isEmpty ? 'مستند' : r.label),
                    subtitle: Text('ينتهي في ${_date(r.expMs)}'),
                    trailing: Wrap(
                      spacing: 0,
                      children: [
                        IconButton(
                          tooltip: 'نسخ الرابط',
                          icon: const Icon(Icons.copy_rounded),
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: r.url));
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('نُسخ الرابط')),
                            );
                          },
                        ),
                        IconButton(
                          tooltip: 'مشاركة',
                          icon: const Icon(Icons.share_rounded),
                          onPressed: () => SharePlus.instance.share(
                            ShareParams(text: r.url),
                          ),
                        ),
                        IconButton(
                          tooltip: 'إلغاء الرابط',
                          icon: const Icon(
                            Icons.link_off_rounded,
                            color: Color(0xFFB42318),
                          ),
                          onPressed: () => _revoke(r),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
