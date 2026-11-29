import 'package:flutter/material.dart';

import '../models/invoice.dart';
import '../services/editor_provider.dart';
import '../utils/formatters.dart';
import 'common.dart';

/// إحصائية واحدة في الشريط السفلي.
class _Stat extends StatelessWidget {
  const _Stat({
    required this.label,
    required this.value,
    this.emphasized = false,
    this.valueColor,
  });

  final String label;
  final String value;
  final bool emphasized;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: TextStyle(
              fontSize: emphasized ? 15 : 13.5,
              fontWeight: FontWeight.bold,
              color:
                  valueColor ??
                  (emphasized ? scheme.primary : scheme.onSurface),
            ),
          ),
        ),
      ],
    );
  }
}

/// الشريط السفلي الثابت: إجمالي عدد الأصناف، إجمالي القطع، المبلغ الإجمالي
/// النهائي، وصف السداد (المدفوع/المتبقي/الحالة) للفواتير، مع زر معاينة PDF.
class TotalsBar extends StatelessWidget {
  const TotalsBar({
    super.key,
    required this.editor,
    required this.onPreviewPdf,
  });

  final EditorProvider editor;
  final VoidCallback onPreviewPdf;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final doc = editor.doc;
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x14000000),
              blurRadius: 10,
              offset: Offset(0, -3),
            ),
          ],
        ),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                _Stat(label: 'عدد الأصناف', value: fmtInt(doc.itemsCount)),
                const SizedBox(width: 10),
                _Stat(label: 'إجمالي القطع', value: fmtQty(doc.totalQuantity)),
                const SizedBox(width: 10),
                Expanded(
                  child: _Stat(
                    label: 'الإجمالي النهائي',
                    value: '${fmtMoney(doc.grandTotal)}${doc.currencySuffix}',
                    emphasized: true,
                  ),
                ),
                const SizedBox(width: 4),
                IconButton.filledTonal(
                  onPressed: onPreviewPdf,
                  icon: const Icon(Icons.picture_as_pdf),
                  tooltip: 'معاينة وتصدير PDF',
                ),
              ],
            ),
            // تفصيل الحساب عند وجود خصم أو ضريبة.
            if (doc.hasChargesBreakdown) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  _Stat(
                    label: 'قبل الخصم',
                    value: '${fmtMoney(doc.totalAmount)}${doc.currencySuffix}',
                  ),
                  const SizedBox(width: 10),
                  _Stat(
                    label: 'الخصم',
                    value:
                        '-${fmtMoney(doc.discountAmount)}${doc.currencySuffix}',
                    valueColor: statusColor(PaymentStatus.paid),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _Stat(
                      label: 'الضريبة (${plainNum(doc.vatRate)}%)',
                      value: '${fmtMoney(doc.vatAmount)}${doc.currencySuffix}',
                    ),
                  ),
                ],
              ),
            ],
            if (doc.docType == DocType.invoice) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  _Stat(
                    label: 'المدفوع',
                    value: '${fmtMoney(doc.paidAmount)}${doc.currencySuffix}',
                    valueColor: statusColor(PaymentStatus.paid),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _Stat(
                      label: 'المتبقي',
                      value: '${fmtMoney(doc.remaining)}${doc.currencySuffix}',
                      valueColor: doc.remaining > 0
                          ? statusColor(PaymentStatus.unpaid)
                          : statusColor(PaymentStatus.paid),
                    ),
                  ),
                  StatusBadge(status: doc.paymentStatus, compact: true),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
