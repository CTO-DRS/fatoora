import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/services/backup_service.dart';

void main() {
  test('نتيجة الاستعادة تحمل مسار نسخة الأمان الاختياري', () {
    const a = BackupRestoreResult(documentCount: 2);
    expect(a.safetyCopyPath, isNull);
    const b = BackupRestoreResult(documentCount: 2, safetyCopyPath: '/x.json');
    expect(b.safetyCopyPath, '/x.json');
  });
}
