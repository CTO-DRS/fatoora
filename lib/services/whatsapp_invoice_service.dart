/// خدمة فاتورة واتساب — تركيب رسالة نصية بملخص الفاتورة + صور بطاقات
/// المنتجات (للأصناف ذات الصور) ومشاركتها عبر واتساب بضغطة.
///
/// تستخدم:
/// - ProductCardComposer (الدفعة 2) لتركيب صور البطاقات بهوية المتجر.
/// - ProductImageService لحل صور المنتجات.
/// - FileService لحفظ ملفات PNG المؤقتة.
/// - share_plus للمشاركة.
library;

import '../branding.dart';
import 'dart:typed_data';

import '../commerce/product_card_composer.dart';
import '../models/catalog_item.dart';
import '../models/invoice.dart';
import '../services/file_service.dart';
import '../services/product_image_service.dart';
import '../utils/formatters.dart';

/// نتيجة تركيب فاتورة واتساب.
class WhatsAppInvoiceResult {
  const WhatsAppInvoiceResult({required this.text, required this.imagePaths});

  /// نص ملخص الفاتورة (جاهز للإرسال كرسالة واتساب).
  final String text;

  /// مسارات ملفات صور بطاقات المنتجات (PNG).
  final List<String> imagePaths;
}

class WhatsAppInvoiceService {
  WhatsAppInvoiceService._();

  /// يركّب رسالة واتساب للفاتورة: نص ملخص + صور بطاقات المنتجات ذات الصور.
  ///
  /// [doc] الفاتورة. [catalog] سجلات الكتالوج (للبحث عن الصور والأسعار).
  /// [store] هوية المتجر (اسم/هاتف/شعار/ألوان). [maxImages] الحد الأقصى
  /// لعدد صور المنتجات (افتراضي 5 لتجنب إغراق واتساب).
  static Future<WhatsAppInvoiceResult> compose({
    required InvoiceDoc doc,
    required List<CatalogItemRecord> catalog,
    required StoreCardIdentity store,
    int maxImages = 5,
  }) async {
    final text = _buildText(doc, store);
    final imagePaths = <String>[];

    // نجمع الأصناف الفريدة ذات الصور (حتى maxImages).
    final seen = <String>{};
    final itemsWithImages = <CatalogItemRecord>[];
    for (final line in doc.items) {
      if (line.isEmpty) continue;
      final name = line.type.trim();
      if (name.isEmpty || !seen.add(name.toLowerCase())) continue;
      // نبحث عن السجل في الكتالوج.
      CatalogItemRecord? rec;
      for (final c in catalog) {
        if (c.name.trim().toLowerCase() == name.toLowerCase()) {
          rec = c;
          break;
        }
      }
      if (rec != null && rec.imagePath.isNotEmpty) {
        itemsWithImages.add(rec);
        if (itemsWithImages.length >= maxImages) break;
      }
    }

    // نركّب بطاقة لكل صنف ذي صورة.
    for (final rec in itemsWithImages) {
      try {
        Uint8List? productImage;
        final file = await ProductImageService.resolveFile(rec.imagePath);
        if (file != null && await file.exists()) {
          productImage = await file.readAsBytes();
        }
        final price = rec.defaultPrice;
        final product = ProductCardData(
          name: rec.name,
          code: rec.code,
          category: rec.category,
          price: price,
          currency: doc.currency,
          imageBytes: productImage,
        );
        final composed = await ProductCardComposer.compose(
          product: product,
          store: store,
          width: 720,
          height: 900,
        );
        final path = await FileService.saveBytes(
          composed.bytes,
          'wa_item_${DateTime.now().microsecondsSinceEpoch}_${rec.id ?? rec.name.hashCode}.png',
          folder: 'Fatoora_WhatsApp',
        );
        imagePaths.add(path);
      } catch (_) {
        // تجاهل فشل تركيب صورة واحدة — لا يوقف الباقي.
      }
    }

    return WhatsAppInvoiceResult(text: text, imagePaths: imagePaths);
  }

  /// يبني نص ملخص الفاتورة بصيغة واتساب واضحة (RTL عربي).
  static String _buildText(InvoiceDoc doc, StoreCardIdentity store) {
    final lines = <String>[];
    final storeName = store.name.trim().isNotEmpty
        ? store.name.trim()
        : 'فاتورة';
    lines.add('*$storeName*');
    if (store.phone.trim().isNotEmpty) {
      lines.add('هاتف: ${store.phone.trim()}');
    }
    lines.add('');
    lines.add('فاتورة رقم: ${doc.docNumber}');
    lines.add('التاريخ: ${_formatDate(doc.dateIso)}');
    if (doc.clientName.trim().isNotEmpty) {
      lines.add('العميل: ${doc.clientName.trim()}');
    }
    lines.add('');
    lines.add('--- الأصناف ---');
    for (final item in doc.items) {
      if (item.isEmpty) continue;
      final name = item.type.trim().isNotEmpty ? item.type.trim() : 'صنف';
      final qty = item.quantity ?? 0;
      final price = item.unitPrice ?? 0;
      final total = item.effectiveTotal;
      final lineStr = StringBuffer('• $name');
      if (qty > 0) {
        lineStr.write(' × ${fmtQty(qty)}');
      }
      if (price > 0) {
        lineStr.write(' @ ${fmtMoney(price)}');
      }
      lineStr.write(' = ${fmtMoney(total)}');
      lines.add(lineStr.toString());
    }
    lines.add('');
    if (doc.discount > 0) {
      lines.add('الخصم: ${fmtMoney(doc.discount)}');
    }
    if (doc.vatRate > 0) {
      lines.add(
        'الضريبة (${doc.vatRate.toStringAsFixed(0)}%): ${fmtMoney(doc.vatAmount)}',
      );
    }
    lines.add('*الإجمالي: ${fmtMoney(doc.grandTotal)} ${doc.currency}*');
    if (doc.paidAmount > 0 && doc.paidAmount < doc.grandTotal) {
      lines.add('المدفوع: ${fmtMoney(doc.paidAmount)}');
      lines.add('المتبقي: ${fmtMoney(doc.remaining)}');
    } else if (doc.paidAmount >= doc.grandTotal) {
      lines.add('مدفوعة بالكامل');
    }
    lines.add('');
    lines.add('شكراً لتعاملكم معنا');
    lines.add('');
    lines.add(kInvoiceSignatureLine1);
    lines.add(kInvoiceSignatureLine2);
    return lines.join('\n');
  }

  static String _formatDate(String iso) {
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    return '${d.day}/${d.month}/${d.year}';
  }
}
