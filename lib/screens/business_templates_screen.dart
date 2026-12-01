import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../commerce/business_templates.dart';
import '../models/catalog_item.dart';
import '../services/invoices_provider.dart';

/// قوالب الأنشطة: تضيف أصنافاً نموذجية للكتالوج بضغطة (دون أسعار).
class BusinessTemplatesScreen extends StatelessWidget {
  const BusinessTemplatesScreen({super.key});

  Future<void> _apply(BuildContext context, BusinessTemplate t) async {
    final provider = context.read<InvoicesProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final todo = missingFromCatalog(
      t,
      provider.catalogRecords.map((c) => c.name),
    );
    var added = 0;
    for (final i in todo) {
      final ok = await provider.saveCatalogItem(
        CatalogItemRecord(
          key: 't:${i.name.toLowerCase()}',
          name: i.name,
          unit: i.unit,
          createdAtIso: DateTime.now().toIso8601String(),
        ),
      );
      if (ok) added++;
    }
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          added == 0
              ? 'كل أصناف القالب موجودة مسبقاً'
              : 'أُضيف $added صنفاً — اضبط أسعارها من الكتالوج',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('قوالب الأنشطة')),
        body: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            for (final t in kBusinessTemplates)
              Card(
                child: ListTile(
                  title: Text(t.title),
                  subtitle: Text(t.items.map((e) => e.name).join('، ')),
                  trailing: FilledButton.tonal(
                    onPressed: () => _apply(context, t),
                    child: const Text('إضافة'),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
