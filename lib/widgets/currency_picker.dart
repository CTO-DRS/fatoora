import 'package:flutter/material.dart';

import '../models/currency.dart';

/// منتقي العملة (جديد 2.0): ورقة سفلية بكتالوج 21 عملة مرتبة
/// (خليجية ثم عربية ثم عالمية) مع رموزها وأسماؤها، وحق حر.
Future<void> showCurrencyPicker(
  BuildContext context, {
  required String current,
  required ValueChanged<String> onSelected,
}) {
  return showModalBottomSheet<void>(
    context: context,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (sheetCtx) => SafeArea(
      child: _CurrencyPickerBody(current: current, onSelected: onSelected),
    ),
  );
}

class _CurrencyPickerBody extends StatelessWidget {
  const _CurrencyPickerBody({required this.current, required this.onSelected});

  final String current;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.72,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
            child: Row(
              children: [
                Icon(
                  Icons.currency_exchange_rounded,
                  size: 20,
                  color: scheme.primary,
                ),
                const SizedBox(width: 8),
                const Text(
                  'اختر العملة',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5),
                ),
                const Spacer(),
                Text(
                  '21 عملة',
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
              itemCount: CurrencyCatalog.all.length,
              itemBuilder: (context, i) {
                final c = CurrencyCatalog.all[i];
                final isSelected = c.symbol == current.trim();
                return ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  leading: Container(
                    width: 44,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color:
                          (isSelected
                                  ? scheme.primary
                                  : scheme.onSurfaceVariant)
                              .withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      c.symbol,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: isSelected
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  title: Text(
                    c.nameAr,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.w600,
                      color: isSelected ? scheme.primary : scheme.onSurface,
                    ),
                  ),
                  subtitle: Text(
                    '${c.code} • ${c.decimals} خانات عشرية',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  trailing: isSelected
                      ? Icon(
                          Icons.check_circle_rounded,
                          color: scheme.primary,
                          size: 20,
                        )
                      : null,
                  onTap: () {
                    onSelected(c.symbol);
                    Navigator.pop(context);
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// حقل العملة الجاهز: عرض الرمز الحالي + فتح المنتقي بالضغط.
class CurrencyField extends StatelessWidget {
  const CurrencyField({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () =>
          showCurrencyPicker(context, current: value, onSelected: onChanged),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Row(
          children: [
            Icon(
              Icons.currency_exchange_rounded,
              size: 17,
              color: scheme.primary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                value.trim().isEmpty ? 'اختر العملة' : value.trim(),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: value.trim().isEmpty
                      ? scheme.onSurfaceVariant
                      : scheme.onSurface,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Icon(
              Icons.expand_more_rounded,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}
