/// ورقة مشاركة فاتورة واتساب بصور المنتجات.
///
/// تركّب رسالة نصية بملخص الفاتورة + صور بطاقات المنتجات (للأصناف ذات
/// الصور)، ثم تفتح نافذة المشاركة لإرسالها عبر واتساب أو غيره.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../commerce/product_card_composer.dart';
import '../models/invoice.dart';
import '../services/file_service.dart';
import '../services/invoices_provider.dart';
import '../services/settings_provider.dart';
import '../services/whatsapp_invoice_service.dart';
import '../utils/formatters.dart';

/// يفتح ورقة مشاركة فاتورة واتساب.
Future<void> showWhatsAppInvoiceSheet(
  BuildContext context,
  InvoiceDoc doc,
) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (sheetCtx) => _WhatsAppInvoiceSheet(doc: doc),
  );
}

class _WhatsAppInvoiceSheet extends StatefulWidget {
  const _WhatsAppInvoiceSheet({required this.doc});

  final InvoiceDoc doc;

  @override
  State<_WhatsAppInvoiceSheet> createState() => _WhatsAppInvoiceSheetState();
}

class _WhatsAppInvoiceSheetState extends State<_WhatsAppInvoiceSheet> {
  WhatsAppInvoiceResult? _result;
  bool _composing = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _compose();
  }

  Future<void> _compose() async {
    try {
      final settings = context.read<SettingsProvider>();
      final provider = context.read<InvoicesProvider>();
      final store = StoreCardIdentity(
        name: settings.org.name,
        phone: settings.org.phone,
        logoBytes: settings.logoBytes,
        accentColor: const Color(0xFF12B886),
        darkColor: const Color(0xFF0F766E),
      );
      final result = await WhatsAppInvoiceService.compose(
        doc: widget.doc,
        catalog: provider.catalogRecords,
        store: store,
      );
      if (mounted) {
        setState(() {
          _result = result;
          _composing = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'تعذر التركيب: $e';
          _composing = false;
        });
      }
    }
  }

  Future<void> _shareWhatsApp() async {
    final result = _result;
    if (result == null) return;
    try {
      final files = [for (final p in result.imagePaths) XFile(p)];
      await SharePlus.instance.share(
        ShareParams(
          text: result.text,
          files: files,
          title: 'فاتورة ${widget.doc.docNumber}',
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر فتح نافذة المشاركة.')),
        );
      }
    }
  }

  Future<void> _saveTextOnly() async {
    final result = _result;
    if (result == null) return;
    try {
      final path = await FileService.saveBytes(
        Uint8List.fromList(utf8.encode(result.text)),
        'invoice_${widget.doc.docNumber}_${DateTime.now().millisecondsSinceEpoch}.txt',
        folder: 'Fatoora_WhatsApp',
      );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('حُفظ النص: $path')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('تعذر الحفظ.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.8,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.chat_rounded, color: Color(0xFF12B886)),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'مشاركة فاتورة واتساب',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const Divider(),
              if (_composing)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Center(
                    child: Column(
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 12),
                        Text('جارٍ تركيب الفاتورة وصور المنتجات...'),
                      ],
                    ),
                  ),
                )
              else if (_error != null)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(_error!, style: TextStyle(color: scheme.error)),
                )
              else ...[
                // ملخص الفاتورة.
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0x140F766E),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'فاتورة ${widget.doc.docNumber}',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            fmtMoney(widget.doc.grandTotal),
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF0F766E),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${widget.doc.items.where((i) => !i.isEmpty).length} صنف'
                        '${_result!.imagePaths.isNotEmpty ? " • ${_result!.imagePaths.length} صورة منتج" : ""}',
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                // معاينة النص.
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      border: Border.all(color: scheme.outlineVariant),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        _result!.text,
                        style: const TextStyle(
                          fontSize: 12,
                          fontFamily: 'NotoSansArabic',
                          height: 1.5,
                        ),
                        textAlign: TextAlign.right,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _shareWhatsApp,
                  icon: const Icon(Icons.chat_rounded),
                  label: Text(
                    _result!.imagePaths.isNotEmpty
                        ? 'إرسال عبر واتساب (نص + ${_result!.imagePaths.length} صورة)'
                        : 'إرسال عبر واتساب (نص)',
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF12B886),
                    minimumSize: const Size.fromHeight(48),
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _saveTextOnly,
                  icon: const Icon(Icons.save_alt_rounded, size: 18),
                  label: const Text('حفظ النص فقط'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF0F766E),
                    side: const BorderSide(color: Color(0xFF0F766E)),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
