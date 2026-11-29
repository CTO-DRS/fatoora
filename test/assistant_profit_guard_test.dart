import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/assistant_engine.dart';

void main() {
  test('يرفض صافي الأرباح ويشرح حدود البيانات بدلاً من التخمين', () {
    final response = AssistantEngine(
      null,
      const [],
    ).respond('كم صافي الأرباح؟');
    expect(response.action, isNull);
    expect(response.text, contains('لا أستطيع تحديد الربح'));
    expect(response.text, contains('لا يربط المصروفات'));
    expect(response.text, contains('ليس ربحاً صافياً'));
  });

  test('لا يصف تصنيف الإيراد بأنه ربحية الأصناف', () {
    final response = AssistantEngine(
      null,
      const [],
    ).respond('ما الأصناف الأكثر ربحية؟');
    expect(response.action, isNull);
    expect(response.text, contains('يعتمد على الإيراد'));
    expect(response.text, isNot(contains('الأكثر ربحية')));
  });
}
