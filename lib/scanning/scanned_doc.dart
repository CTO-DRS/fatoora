/// نتيجة قراءة مستند (من الخادم الذكي أو المحلي) بنوع وحقول وأصناف.
library;

import 'document_kind.dart';
import 'zatca_qr.dart';

class ScannedItem {
  const ScannedItem({required this.name, this.qty, this.price});
  final String name;
  final double? qty;
  final double? price;
}

class ScannedDoc {
  const ScannedDoc({
    this.kind = DocKind.other,
    this.title = '',
    this.text = '',
    this.vendor = '',
    this.dateIso = '',
    this.invoiceNumber = '',
    this.vatNumber = '',
    this.currency = '',
    this.subtotal,
    this.vat,
    this.total,
    this.items = const [],
  });

  final DocKind kind;
  final String title;
  final String text;
  final String vendor;
  final String dateIso;
  final String invoiceNumber;
  final String vatNumber;
  final String currency;
  final double? subtotal;
  final double? vat;
  final double? total;
  final List<ScannedItem> items;

  bool get hasFinancialFields =>
      total != null || vendor.isNotEmpty || items.isNotEmpty;

  static ScannedDoc fromJson(Map<String, dynamic> m) {
    String s(Object? v) => v is String ? v.trim() : '';
    double? n(Object? v) =>
        v is num && v.isFinite && v >= 0 ? v.toDouble() : null;
    final f = m['fields'] is Map ? (m['fields'] as Map) : const {};
    final items = <ScannedItem>[];
    if (m['items'] is List) {
      for (final i in (m['items'] as List)) {
        if (i is Map && s(i['name']).isNotEmpty) {
          items.add(
            ScannedItem(
              name: s(i['name']),
              qty: n(i['qty']),
              price: n(i['price']),
            ),
          );
        }
      }
    }
    return ScannedDoc(
      kind: DocKindX.fromApi(s(m['doc_type'])),
      title: s(m['title']),
      text: s(m['text']),
      vendor: s(f['vendor']),
      dateIso: s(f['date']),
      invoiceNumber: s(f['invoice_number']),
      vatNumber: s(f['vat_number']),
      currency: s(f['currency']),
      subtotal: n(f['subtotal']),
      vat: n(f['vat']),
      total: n(f['total']),
      items: items,
    );
  }

  /// رمز ZATCA أدق من القراءة الضوئية: يتقدّم عليها في البائع والرقم الضريبي والتاريخ والمجموع.
  ScannedDoc withZatca(ZatcaQr z) => ScannedDoc(
    kind: kind == DocKind.other ? DocKind.invoice : kind,
    title: title,
    text: text,
    vendor: z.seller,
    dateIso: z.dateIso.isNotEmpty ? z.dateIso : dateIso,
    invoiceNumber: invoiceNumber,
    vatNumber: z.vatNumber,
    currency: currency,
    subtotal: z.total != null && z.vat != null ? z.total! - z.vat! : subtotal,
    vat: z.vat ?? vat,
    total: z.total ?? total,
    items: items,
  );

  Map<String, Object?> fieldsMap() => {
    if (vendor.isNotEmpty) 'vendor': vendor,
    if (dateIso.isNotEmpty) 'date': dateIso,
    if (invoiceNumber.isNotEmpty) 'invoice_number': invoiceNumber,
    if (vatNumber.isNotEmpty) 'vat_number': vatNumber,
    if (currency.isNotEmpty) 'currency': currency,
    if (subtotal != null) 'subtotal': subtotal,
    if (vat != null) 'vat': vat,
    if (total != null) 'total': total,
    if (items.isNotEmpty)
      'items': [
        for (final i in items) {'name': i.name, 'qty': i.qty, 'price': i.price},
      ],
  };
}
