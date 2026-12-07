/// بطاقة صنف المخزون: سجل الحركة بالتاريخ مع الرصيد الجاري.
library;

import 'package:flutter/material.dart';

import '../inventory/stock_engine.dart';
import '../utils/formatters.dart';

class StockCardScreen extends StatelessWidget {
  const StockCardScreen({super.key, required this.name, required this.lines});
  final String name;
  final List<StockCardLine> lines;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shown = lines.reversed.toList();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text('بطاقة: $name')),
        body: lines.isEmpty
            ? const Center(child: Text('لا حركة لهذا الصنف'))
            : ListView.separated(
                key: const Key('stock_card_list'),
                padding: const EdgeInsets.all(12),
                itemCount: shown.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final l = shown[i];
                  final plus = l.delta >= 0;
                  return ListTile(
                    dense: true,
                    title: Text(
                      '${l.label}${l.ref.isEmpty ? '' : '  ${l.ref}'}',
                    ),
                    subtitle: Text(
                      '${l.date.year}/${l.date.month.toString().padLeft(2, '0')}/${l.date.day.toString().padLeft(2, '0')}',
                    ),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${plus ? '+' : ''}${fmtQty(l.delta)}',
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: plus ? Colors.green.shade700 : scheme.error,
                          ),
                        ),
                        Text(
                          'الرصيد ${fmtQty(l.balance)}',
                          style: const TextStyle(fontSize: 11),
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }
}
