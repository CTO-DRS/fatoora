import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/commerce/business_templates.dart';

void main() {
  test('القوالب بمعرفات فريدة وأصناف غير فارغة', () {
    final ids = kBusinessTemplates.map((t) => t.id).toSet();
    expect(ids.length, kBusinessTemplates.length);
    for (final t in kBusinessTemplates) {
      expect(t.items, isNotEmpty);
    }
  });

  test('الأصناف الموجودة تُستثنى بلا حساسية للحالة والمسافات', () {
    final t = kBusinessTemplates.first;
    final m = missingFromCatalog(t, [' ${t.items.first.name} ']);
    expect(m.length, t.items.length - 1);
  });
}
