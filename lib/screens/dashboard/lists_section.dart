part of '../dashboard_screen.dart';

/// عناصر قوائم لوحة القيادة: بلاطة المستند المصغر وشارة اتجاه
/// التنبؤ ودالة التنسيق المختصر — منقولة حرفياً من الملف الأصلي.

/// شارة اتجاه التنبؤ المصغرة.
class ForecastMiniBadge extends StatelessWidget {
  const ForecastMiniBadge({super.key, this.trendPct});

  final double? trendPct;

  @override
  Widget build(BuildContext context) {
    final t = trendPct;
    final up = (t ?? 0) >= 0;
    final color = t == null
        ? const Color(0xFF64748B)
        : up
        ? const Color(0xFF16A34A)
        : const Color(0xFFDC2626);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            t == null
                ? Icons.remove
                : up
                ? Icons.trending_up
                : Icons.trending_down,
            size: 14,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(
            t == null ? '—' : '${t.abs().round()}%',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// بلاطة مستند مصغرة في لوحة القيادة (آخر المستندات).
class DashboardDocTile extends StatelessWidget {
  const DashboardDocTile({super.key, required this.doc, required this.onTap});

  final InvoiceDoc doc;
  final VoidCallback onTap;

  IconData get _icon {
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

  Color get _color {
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
    return SoftCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          IconBadge(icon: _icon, color: _color, size: 42),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  doc.clientName.trim().isEmpty
                      ? doc.docNumber
                      : doc.clientName,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13.5,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Text(
                  '${doc.docType.label} • ${doc.docNumber} • ${fmtDate(doc.dateIso)}',
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 5),
                PaymentProgressBar(progress: doc.paymentProgress, height: 4),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              MoneyText(
                amount: doc.grandTotal,
                currency: doc.currency,
                fontSize: 13,
                color: scheme.primary,
              ),
              const SizedBox(height: 4),
              StatusBadge(status: doc.paymentStatus, compact: true),
            ],
          ),
        ],
      ),
    );
  }
}

/// تنسيق مختصر داخلي.
String fmtCompact(double v) => fmtMoney(v);
