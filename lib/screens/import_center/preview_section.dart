part of '../import_center_screen.dart';

/// قسم المعاينة: بطاقة مراجعة الفاتورة المستخرجة ومعاينة الصفوف
/// وصفوفها [_rowTile] مع دوال تنسيق الأرقام — امتداد على حالة
/// الشاشة، منقول حرفياً.

extension _ImportCenterPreviewSection on _ImportCenterScreenState {
  /// بطاقة مراجعة الفاتورة المستخرجة من الملف.
  Widget _buildInvoiceReviewCard(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final inv = _invoice;

    // الرفض المبرر.
    if (inv == null || !inv.ok) {
      return Card(
        color: scheme.errorContainer.withValues(alpha: 0.35),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              IconBadge(
                icon: Icons.block_rounded,
                color: scheme.error,
                size: 40,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  inv?.rejection ?? 'لم يُستخرج جدول بعد — اختر ملفاً أولاً.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: scheme.onErrorContainer,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final d = inv.draft!;
    String headerRow(String label, String value) =>
        value.isEmpty ? '' : '$label: $value';
    final headers = [
      headerRow('العميل', d.clientName),
      headerRow('التاريخ', d.dateIso),
      headerRow('رقم الفاتورة', d.docNumber),
      headerRow('العملة', d.currency),
      if (d.vatRate != null) 'الضريبة: ${_fmtRate(d.vatRate!)}%',
      if (d.vatAmount != null) 'الضريبة: ${_fmtMoney(d.vatAmount!)}',
      if (d.discount > 0) 'الخصم: ${_fmtMoney(d.discount)}',
      'المجموع الفرعي: ${_fmtMoney(d.computedSubtotal)}',
      'الإجمالي المحسوب: ${_fmtMoney(d.computedTotal)}',
    ].where((s) => s.isNotEmpty).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SoftCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IconBadge(
                    icon: Icons.receipt_long_rounded,
                    color: scheme.primary,
                    size: 40,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'فاتورة مكتشفة في الملف',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5,
                          ),
                        ),
                        Text(
                          '${d.lines.length} سطر • ثقة الاستخراج '
                          '${(d.confidence * 100).round()}%',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const Divider(height: 18),
              for (final h in headers)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(h, style: const TextStyle(fontSize: 12.5)),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        for (final w in d.warnings) ...[
          InfoBanner(
            message: w,
            icon: Icons.warning_amber_rounded,
            color: const Color(0xFFD97706),
          ),
          const SizedBox(height: 8),
        ],
        for (final n in d.notes) ...[
          InfoBanner(message: n),
          const SizedBox(height: 8),
        ],
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                for (final l in d.lines)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            l.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ),
                        Text(
                          '${_fmtQty(l.quantity)} × '
                          '${l.unitPrice == null ? '—' : _fmtMoney(l.unitPrice!)}'
                          '${l.unit.isEmpty ? '' : ' ${l.unit}'} = '
                          '${_fmtMoney(l.effectiveTotal)}',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (d.lines.isEmpty)
                  const Text('لا أسطر', style: TextStyle(fontSize: 12)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  String _fmtRate(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  String _fmtMoney(double v) {
    final s = v.toStringAsFixed(2);
    return s.endsWith('.00') ? s.substring(0, s.length - 3) : s;
  }

  String _fmtQty(double? q) => q == null
      ? '—'
      : (q == q.roundToDouble() ? q.toStringAsFixed(0) : q.toString());

  /// زر تأكيد الفاتورة المستخرجة — فتح المحرر بمسودة محقونة.
  Widget _buildInvoiceConfirmButton(BuildContext context) {
    final inv = _invoice;
    final enabled = inv != null && inv.ok && inv.draft!.isValid;
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 14),
      ),
      onPressed: enabled ? _confirmInvoice : null,
      icon: const Icon(Icons.edit_note_rounded),
      label: const Text('فتح في المحرر كمسودة للمراجعة'),
    );
  }

  Widget _buildRowsPreview(BuildContext context, ImportPreparation prep) {
    final theme = Theme.of(context);
    final rows = prep.rows;
    final previewCount = rows.length < 30 ? rows.length : 30;
    return SoftCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.table_rows_rounded,
                size: 18,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Text(
                'معاينة الصفوف',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              Text(
                'جاهز ${_importCount} • مكرر ${prep.duplicateCount} '
                '• أخطاء ${prep.errorCount}',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (rows.isEmpty)
            Text('لا صفوف للعرض', style: theme.textTheme.bodySmall)
          else
            for (var i = 0; i < previewCount; i++) _rowTile(context, rows[i]),
          if (rows.length > previewCount)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '... و${rows.length - previewCount} صف آخر',
                style: TextStyle(
                  fontSize: 10.5,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _rowTile(BuildContext context, ValidatedRow row) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name =
        '${row.values[ImportField.name] ?? (row.cells.isEmpty ? '' : row.cells.first)}';
    final price = row.values[ImportField.price];
    final unit = row.values[ImportField.unit];
    IconData icon;
    Color color;
    switch (row.severity) {
      case RowSeverity.ok:
        icon = Icons.check_circle_rounded;
        color = const Color(0xFF16A34A);
        break;
      case RowSeverity.warning:
        icon = Icons.warning_amber_rounded;
        color = const Color(0xFFD97706);
        break;
      case RowSeverity.error:
        icon = Icons.cancel_rounded;
        color = scheme.error;
        break;
    }
    final details = <String>[
      if (price != null) 'سعر: $price',
      if (unit != null && '$unit'.isNotEmpty) 'وحدة: $unit',
      if (row.duplicateOf.isNotEmpty) row.duplicateOf,
    ];
    final issueText = row.issues.isEmpty
        ? null
        : row.issues.map((i) => i.message).join(' • ');
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, size: 20, color: color),
      title: Text(
        name,
        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (details.isNotEmpty)
            Text(
              details.join(' • '),
              style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          if (issueText != null)
            Text(
              issueText,
              style: TextStyle(
                fontSize: 10,
                color: row.severity == RowSeverity.error
                    ? scheme.error
                    : const Color(0xFFB45309),
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
    );
  }
}
