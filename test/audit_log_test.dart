import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/security/audit_log.dart';

void main() {
  test('الوصف يذكر الحقول المتغيرة فقط', () {
    final d = AuditDiff.describe(
      {'client_name': 'أحمد', 'discount': 0, 'notes': ''},
      {'client_name': 'محمد', 'discount': 0, 'notes': ''},
    );
    expect(d, contains('العميل'));
    expect(d, isNot(contains('الخصم')));
  });

  test('بلا تغيير يعيد نصاً فارغاً', () {
    expect(AuditDiff.describe({'notes': 'x'}, {'notes': 'x'}), '');
  });

  test('الإدخال يُحوَّل إلى خريطة ويعود منها', () {
    const e = AuditEntry(
      entity: 'invoice',
      entityId: 3,
      action: 'update',
      summary: 's',
      createdAtIso: '2026-11-28T00:00:00',
    );
    final back = AuditEntry.fromMap({...e.toMap(), 'id': 9});
    expect(back.entityId, 3);
    expect(back.action, 'update');
    expect(back.id, 9);
  });
}
