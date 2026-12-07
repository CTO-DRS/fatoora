import 'package:flutter/material.dart';

import '../models/invoice.dart';
import '../utils/formatters.dart';
import 'common.dart';
import 'ui_kit.dart';

/// بطاقة المستند في قائمة المستندات — تصميم 2.0:
/// شارة أيقونة بتدرج حسب النوع، شريط تقدم السداد، المبلغ والعملة،
/// وقائمة إجراءات منسقة.
class InvoiceCard extends StatelessWidget {
  const InvoiceCard({
    super.key,
    required this.doc,
    required this.onOpen,
    required this.onAction,
    this.canCreateDocuments = true,
    this.canDeleteDocuments = true,
    this.onLongPress,
    this.selected = false,
  });

  final InvoiceDoc doc;
  final VoidCallback onOpen;
  final void Function(String action) onAction;

  /// ضغطة مطوّلة تبدأ التحديد المتعدد (اختياري).
  final VoidCallback? onLongPress;
  final bool selected;

  /// هل يملك المستخدم الفعّال صلاحية إنشاء المستندات؟
  /// تخفي إجراءات الإنشاء (نسخة/تحويل/إشعارات/اعتماد/تكرار) من القائمة.
  final bool canCreateDocuments;

  /// هل يملك صلاحية حذف المستندات؟ تخفي إجراء الحذف.
  final bool canDeleteDocuments;

  IconData get _typeIcon {
    switch (doc.docType) {
      case DocType.invoice:
        return Icons.receipt_long_rounded;
      case DocType.quotation:
        return Icons.request_quote_rounded;
      case DocType.inventory:
        return Icons.inventory_2_rounded;
      case DocType.creditNote:
        return Icons.undo_rounded;
      case DocType.debitNote:
        return Icons.add_card_rounded;
    }
  }

  Color get _typeColor {
    switch (doc.docType) {
      case DocType.invoice:
        return const Color(0xFF059669);
      case DocType.quotation:
        return const Color(0xFF0EA5E9);
      case DocType.inventory:
        return const Color(0xFFB7791F);
      case DocType.creditNote:
        return const Color(0xFFDC2626);
      case DocType.debitNote:
        return const Color(0xFF7C3AED);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isQuotation = doc.docType == DocType.quotation;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 12),
      child: SoftCard(
        onTap: onOpen,
        onLongPress: onLongPress,
        borderColor: selected ? scheme.primary : null,
        fillColor: selected
            ? scheme.primaryContainer.withValues(alpha: 0.35)
            : null,
        padding: const EdgeInsets.all(13),
        radius: 18,
        child: Column(
          children: [
            Row(
              children: [
                IconBadge(icon: _typeIcon, color: _typeColor, size: 46),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        doc.clientName.trim().isEmpty
                            ? doc.docNumber
                            : doc.clientName,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14.5,
                          color: scheme.onSurface,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          _typeTag(context),
                          if (doc.isZatcaStamped) ...[
                            const SizedBox(width: 6),
                            _stampTag(context),
                          ],
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              '${doc.docNumber}${doc.isDraft ? ' • مسودة' : ''} • ${fmtDate(doc.dateIso)}',
                              style: TextStyle(
                                fontSize: 11,
                                color: scheme.onSurfaceVariant,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    MoneyText(
                      amount: doc.grandTotal,
                      currency: doc.currency,
                      fontSize: 14,
                      color: scheme.primary,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${fmtQty(doc.totalQuantity)} قطعة',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                PopupMenuButton<String>(
                  icon: Icon(
                    Icons.more_vert_rounded,
                    color: scheme.onSurfaceVariant,
                  ),
                  tooltip: 'خيارات',
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  onSelected: onAction,
                  itemBuilder: (_) => menuItems(
                    isQuotation: isQuotation,
                    isInvoice: doc.docType == DocType.invoice,
                    isDraft: doc.isDraft,
                    canCreateDocuments: canCreateDocuments,
                    canDeleteDocuments: canDeleteDocuments,
                  ),
                ),
              ],
            ),
            if (doc.paymentTracked) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: PaymentProgressBar(
                      progress: doc.paymentProgress,
                      height: 5,
                    ),
                  ),
                  const SizedBox(width: 10),
                  StatusBadge(status: doc.paymentStatus, compact: true),
                  if (doc.remaining > 0) ...[
                    const SizedBox(width: 8),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'المتبقي: ${fmtMoney(doc.remaining)}${doc.currencySuffix}',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: statusColor(PaymentStatus.unpaid),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// وسم نوع المستند الصغير الملون.
  Widget _typeTag(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
      decoration: BoxDecoration(
        color: _typeColor.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        doc.docType.label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.bold,
          color: _typeColor,
        ),
      ),
    );
  }

  /// شارة ختم ZATCA على البطاقة — حالتان:
  /// «مبلّغة» بعد قبول البوابة (تأكيد رسمي)، و«مختومة» عند الختم
  /// المحلي دون إبلاغ. تظهر فقط للمستندات المختومة فعلاً.
  Widget _stampTag(BuildContext context) {
    final reported = doc.isZatcaReported;
    final color = reported ? const Color(0xFF059669) : const Color(0xFF0D9488);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            reported ? Icons.verified_rounded : Icons.verified_outlined,
            size: 11,
            color: color,
          ),
          const SizedBox(width: 3),
          Text(
            reported ? 'مبلّغة' : 'مختومة',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  /// قائمة الإجراءات المنسقة بالأيقونات — مرشّحة حسب صلاحيات
  /// المستخدم الفعّال: إجراءات الإنشاء تحتاج createDocuments
  /// والحذف يحتاج deleteDocuments.
  static List<PopupMenuItem<String>> menuItems({
    required bool isQuotation,
    bool isInvoice = false,
    bool isDraft = false,
    bool canCreateDocuments = true,
    bool canDeleteDocuments = true,
  }) => [
    const PopupMenuItem(
      value: 'pdf',
      child: Row(
        children: [
          Icon(Icons.picture_as_pdf_rounded, size: 18),
          SizedBox(width: 8),
          Text('تصدير ومعاينة PDF'),
        ],
      ),
    ),
    const PopupMenuItem(
      value: 'share',
      child: Row(
        children: [
          Icon(Icons.share_rounded, size: 18),
          SizedBox(width: 8),
          Text('مشاركة PDF'),
        ],
      ),
    ),
    const PopupMenuItem(
      value: 'attachments',
      child: Row(
        children: [
          Icon(Icons.attach_file_rounded, size: 18),
          SizedBox(width: 8),
          Text('المرفقات (مسح مستند)'),
        ],
      ),
    ),
    if (canCreateDocuments)
      const PopupMenuItem(
        value: 'duplicate',
        child: Row(
          children: [
            Icon(Icons.copy_rounded, size: 18),
            SizedBox(width: 8),
            Text('إنشاء نسخة'),
          ],
        ),
      ),
    if (isQuotation && canCreateDocuments)
      const PopupMenuItem(
        value: 'convert',
        child: Row(
          children: [
            Icon(Icons.swap_horiz_rounded, size: 18),
            SizedBox(width: 8),
            Text('تحويل إلى فاتورة'),
          ],
        ),
      ),
    if (isDraft && canCreateDocuments)
      const PopupMenuItem(
        value: 'finalize',
        child: Row(
          children: [
            Icon(Icons.check_circle_outline_rounded, size: 18),
            SizedBox(width: 8),
            Text('اعتماد المسودة'),
          ],
        ),
      ),
    if (isInvoice && canCreateDocuments) ...[
      const PopupMenuItem(
        value: 'credit',
        child: Row(
          children: [
            Icon(Icons.undo_rounded, size: 18),
            SizedBox(width: 8),
            Text('إشعار دائن'),
          ],
        ),
      ),
      const PopupMenuItem(
        value: 'debit',
        child: Row(
          children: [
            Icon(Icons.add_card_rounded, size: 18),
            SizedBox(width: 8),
            Text('إشعار مدين'),
          ],
        ),
      ),
      const PopupMenuItem(
        value: 'recurring',
        child: Row(
          children: [
            Icon(Icons.repeat_rounded, size: 18),
            SizedBox(width: 8),
            Text('جعلها متكررة'),
          ],
        ),
      ),
    ],
    if (canDeleteDocuments)
      const PopupMenuItem(
        value: 'delete',
        child: Row(
          children: [
            Icon(Icons.delete_outline_rounded, size: 18),
            SizedBox(width: 8),
            Text('حذف'),
          ],
        ),
      ),
  ];
}
