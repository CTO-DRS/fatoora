import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/invoice.dart';
import '../models/invoice_item.dart';
import '../security/access_control.dart';
import '../security/access_gate.dart';
import '../services/invoices_provider.dart';
import '../services/settings_provider.dart';
import '../utils/formatters.dart';
import 'editor_screen.dart';

/// إجراءات فتح المستندات المشتركة بين لوحة القيادة وشاشة
/// المستندات وشاشات العملاء والأصناف.

/// فتح محرر مستند: مستند موجود للتعديل أو مستند جديد بنوع محدد.
/// المستند الجديد يبدأ بالعملة الافتراضية من الإعدادات.
///
/// [presetItems] أسطر جاهزة تُحقن للمستند الجديد (من المسح الضوئي
/// أو المحلل العربي — مع أسماء وكميات وأسعار ووحدات).
///
/// نقطة تفتيش الصلاحيات المركزية: كل مسارات فتح المحرر (المستندات،
/// لوحة القيادة، العملاء، الأصناف، مركز الأوامر، المسح الضوئي)
/// تمر من هنا — التعديل يحتاج editDocuments والإنشاء يحتاج
/// createDocuments، وبغير ذلك رسالة رفض ولا فتح.
Future<void> openEditor(
  BuildContext context, {
  DocType? type,
  InvoiceDoc? existing,
  String? clientName,
  String? presetCurrency,
  String? presetItemName,
  double? presetItemPrice,
  List<InvoiceItem>? presetItems,
  double? presetVatRate,
  double? presetDiscount,
  String? presetDocNumber,
  String? presetDateIso,
  bool startAsDraft = false,
}) async {
  final session = context.read<AccessSession>();
  final required = existing != null
      ? AppPermission.editDocuments
      : AppPermission.createDocuments;
  if (!session.can(required)) {
    _toast(context, 'لا تملك صلاحية ${required.arabicName}');
    return;
  }
  final provider = context.read<InvoicesProvider>();
  InvoiceDoc doc;
  try {
    if (existing != null) {
      final full = await provider.getFull(existing.id!);
      if (full == null) {
        _toast(context, 'تعذر فتح المستند');
        return;
      }
      doc = full;
    } else {
      doc = InvoiceDoc(
        docNumber: presetDocNumber ?? '',
        docType: type!,
        dateIso: DateTime.tryParse(presetDateIso ?? '') != null
            ? presetDateIso!
            : todayIso(),
        clientName: clientName ?? '',
        currency:
            presetCurrency ?? context.read<SettingsProvider>().defaultCurrency,
        isDraft: startAsDraft,
        discount: presetDiscount ?? 0,
        createdAtIso: nowIso(),
        updatedAtIso: nowIso(),
      );
      // سطر صنف جاهز (من كتالوج الأصناف مثلاً).
      if (presetItemName != null && presetItemName.trim().isNotEmpty) {
        doc.items.add(
          InvoiceItem(
            id: InvoiceItem.newId(),
            type: presetItemName.trim(),
            unitPrice: presetItemPrice != null && presetItemPrice > 0
                ? presetItemPrice
                : null,
          ),
        );
      }
      // أسطر جاهزة من المسح الضوئي أو المحلل العربي.
      if (presetItems != null && presetItems.isNotEmpty) {
        for (final it in presetItems) {
          doc.items.add(it.clone());
        }
      }
      if (presetVatRate != null && presetVatRate > 0) {
        doc.vatRate = presetVatRate;
      }
    }
  } catch (_) {
    _toast(context, 'تعذر الوصول إلى قاعدة البيانات المحلية');
    return;
  }
  if (!context.mounted) return;
  await Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => EditorScreen(doc: doc)));
  // R6 (المرحلة 1): المستند المحفوظ في المحرر هو الكائن نفسه (doc.id
  // يضبط عند الحفظ) — تحديث جزئي لمستند واحد بدل إعادة تحميل كل القائمة.
  if (context.mounted) {
    await context.read<InvoicesProvider>().refreshInvoice(doc.id);
  }
}

/// قائمة اختيار نوع المستند الجديد.
Future<void> showNewDocSheet(BuildContext context) async {
  final defaultCurrency = context.read<SettingsProvider>().defaultCurrency;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (sheetCtx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
              'اختر نوع المستند الجديد',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
          ),
          ListTile(
            leading: IconBadgeX(
              icon: Icons.receipt_long_rounded,
              color: Theme.of(sheetCtx).colorScheme.primary,
            ),
            title: const Text('فاتورة'),
            subtitle: const Text('بيع أو شراء مع الأسعار والإجماليات والسداد'),
            onTap: () {
              Navigator.pop(sheetCtx);
              openEditor(
                sheetCtx,
                type: DocType.invoice,
                presetCurrency: defaultCurrency,
              );
            },
          ),
          ListTile(
            leading: IconBadgeX(
              icon: Icons.request_quote_rounded,
              color: Theme.of(sheetCtx).colorScheme.tertiary,
            ),
            title: const Text('عرض سعر'),
            subtitle: const Text(
              'عرض أسعار للأصناف يمكن تحويله لاحقاً إلى فاتورة',
            ),
            onTap: () {
              Navigator.pop(sheetCtx);
              openEditor(
                sheetCtx,
                type: DocType.quotation,
                presetCurrency: defaultCurrency,
              );
            },
          ),
          ListTile(
            leading: IconBadgeX(
              icon: Icons.inventory_2_rounded,
              color: const Color(0xFFB7791F),
            ),
            title: const Text('جدول جرد'),
            subtitle: const Text('جرد الأصناف والكميات'),
            onTap: () {
              Navigator.pop(sheetCtx);
              openEditor(
                sheetCtx,
                type: DocType.inventory,
                presetCurrency: defaultCurrency,
              );
            },
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

void _toast(BuildContext context, String msg) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}

/// حاوية أيقونة بسيطة للاستخدام داخل هذه الورقة.
class IconBadgeX extends StatelessWidget {
  const IconBadgeX({super.key, required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Icon(icon, color: color, size: 20),
    );
  }
}
