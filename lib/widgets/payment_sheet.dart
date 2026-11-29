import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/invoice.dart';
import '../models/payment.dart';
import '../services/editor_provider.dart';
import '../utils/app_theme.dart';
import '../utils/formatters.dart';
import 'common.dart';
import 'ui_kit.dart';

/// ورقة إدارة الدفعات المتعددة للمستند (جديد 2.0):
/// قائمة الدفعات المسجلة + إضافة دفعة (مبلغ، تاريخ، طريقة، ملاحظة)
/// + حذف دفعة — والمجموع يغذي المبلغ المدفوع تلقائياً.
/// الورقة تقرأ EditorProvider من السياق (مزود مرفوع من الأعلى).
class PaymentsSheet extends StatefulWidget {
  const PaymentsSheet({super.key});

  /// فتح الورقة كدالة مساعدة.
  static Future<void> show(BuildContext context, EditorProvider editor) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (_) => ChangeNotifierProvider<EditorProvider>.value(
        value: editor,
        child: const PaymentsSheet(),
      ),
    );
  }

  @override
  State<PaymentsSheet> createState() => _PaymentsSheetState();
}

class _PaymentsSheetState extends State<PaymentsSheet> {
  final TextEditingController _amount = TextEditingController();
  final TextEditingController _note = TextEditingController();
  PaymentMethod _method = PaymentMethod.cash;
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  EditorProvider get editor =>
      Provider.of<EditorProvider>(context, listen: false);

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2015),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _date = picked);
  }

  void _addPayment() {
    final value = parseFlexible(_amount.text);
    final doc = editor.doc;
    if (value == null || value <= 0) {
      _toast('أدخل مبلغاً صحيحاً أكبر من صفر');
      return;
    }
    final remaining = doc.remaining;
    if (remaining > 0 && value > remaining + 0.005) {
      // السماح بالسداد الزائد لكن مع تنبيه؟ نمنعه حفاظاً على سلامة الأرقام.
      _toast(
        'المبلغ يتجاوز المتبقي (${fmtMoney(remaining)}${doc.currencySuffix})',
      );
      return;
    }
    editor.addPayment(
      PaymentRecord(
        amount: value,
        dateIso: _date.toIso8601String(),
        method: _method,
        note: _note.text.trim(),
      ),
    );
    _amount.clear();
    _note.clear();
    setState(() => _date = DateTime.now());
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Consumer<EditorProvider>(
      builder: (context, editor, _) {
        final doc = editor.doc;
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
          ),
          child: SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.82,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        IconBadge(
                          icon: Icons.payments_rounded,
                          color: scheme.primary,
                          size: 38,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'سجل الدفعات',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15.5,
                                ),
                              ),
                              Text(
                                'المتبقي: ${fmtMoney(doc.remaining)}${doc.currencySuffix}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: doc.remaining > 0
                                      ? statusColor(PaymentStatus.unpaid)
                                      : statusColor(PaymentStatus.paid),
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                        StatusBadge(status: doc.paymentStatus, compact: true),
                      ],
                    ),
                    const SizedBox(height: 14),
                    // الدفعات المسجلة.
                    if (doc.payments.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          'لا توجد دفعات مسجلة بعد — أضف الدفعة الأولى أدناه.',
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      )
                    else
                      Flexible(
                        child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: doc.payments.length,
                          itemBuilder: (context, i) {
                            final p = doc.payments[i];
                            return Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(11),
                              decoration: BoxDecoration(
                                color: scheme.primaryContainer.withValues(
                                  alpha: 0.28,
                                ),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Row(
                                children: [
                                  IconBadge(
                                    icon: _methodIcon(p.method),
                                    color: scheme.primary,
                                    size: 36,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${fmtMoney(p.amount)}${doc.currencySuffix}',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13.5,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${p.method.label} • ${fmtDate(p.dateIso)}'
                                          '${p.note.trim().isEmpty ? '' : ' • ${p.note.trim()}'}',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    icon: Icon(
                                      Icons.delete_outline_rounded,
                                      size: 19,
                                      color: scheme.error,
                                    ),
                                    tooltip: 'حذف الدفعة',
                                    onPressed: () {
                                      editor.removePayment(p.reference);
                                    },
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    const SizedBox(height: 6),
                    const SectionTitle(title: 'إضافة دفعة جديدة'),
                    const SizedBox(height: 10),
                    // المبلغ + التاريخ.
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _amount,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(_numChars),
                            ],
                            decoration: AppTheme.fieldOf(
                              context,
                              'المبلغ',
                              icon: Icons.money_rounded,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: _pickDate,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 13,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surface,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: scheme.outlineVariant),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.calendar_today_rounded,
                                  size: 16,
                                  color: scheme.primary,
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  fmtDate(_date.toIso8601String()),
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // طرق السداد.
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final m in PaymentMethod.values)
                          ChoiceChip(
                            label: Text(m.label),
                            selected: _method == m,
                            onSelected: (_) => setState(() => _method = m),
                            avatar: Icon(
                              _methodIcon(m),
                              size: 15,
                              color: _method == m
                                  ? scheme.primary
                                  : scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _note,
                      decoration: AppTheme.fieldOf(
                        context,
                        'ملاحظة',
                        hint: 'اختياري — مثل: دفعة أولى',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        // زر السداد الكامل السريع.
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: doc.remaining <= 0
                                ? null
                                : () {
                                    _amount.text = plainNum(doc.remaining);
                                  },
                            icon: const Icon(Icons.done_all_rounded, size: 18),
                            label: const Text('المتبقي كاملاً'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _addPayment,
                            icon: const Icon(Icons.add_rounded),
                            label: const Text('تسجيل الدفعة'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  IconData _methodIcon(PaymentMethod m) {
    switch (m) {
      case PaymentMethod.cash:
        return Icons.payments_rounded;
      case PaymentMethod.bankTransfer:
        return Icons.account_balance_rounded;
      case PaymentMethod.cheque:
        return Icons.receipt_rounded;
      case PaymentMethod.card:
        return Icons.credit_card_rounded;
      case PaymentMethod.other:
        return Icons.more_horiz_rounded;
    }
  }
}

/// الأحرف المسموح بها في حقول الأرقام.
final RegExp _numChars = RegExp(r'[0-9\u0660-\u0669\u06F0-\u06F9.,]');
