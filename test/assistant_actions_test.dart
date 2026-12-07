import 'package:fatoora/assistant/action_parser.dart';
import 'package:fatoora/assistant/assistant_engine.dart';
import 'package:fatoora/ai/ai_studio_service.dart';
import 'package:fatoora/models/payment.dart';
import 'package:flutter_test/flutter_test.dart';

AssistantEngine _e(List<ActionProposal> log) => AssistantEngine(
  storeId: 's',
  describe: (_) async => const AiResult.fail(AiFailure.unavailable),
  chat: (_, __) async => const AiResult.fail(AiFailure.unavailable),
  executeAction: (p) async {
    log.add(p);
    return 'تم ✓';
  },
);

void main() {
  test('فهم أوامر القبض والصرف', () {
    var p = ActionParser.parse('سند قبض من أحمد العلي 500 تحويل عن فاتورة 12')!;
    expect(p.isReceipt, isTrue);
    expect(p.party, 'أحمد العلي');
    expect(p.amount, 500);
    expect(p.method, PaymentMethod.bankTransfer);
    p = ActionParser.parse('دفعت ٣٠٠ لمؤسسة النور نقد')!;
    expect(p.kind, ActionKind.paymentVoucher);
    expect(p.party, 'مؤسسة النور');
    expect(p.amount, 300);
    p = ActionParser.parse('استلمت 1,200 من سعد')!;
    expect(p.amount, 1200);
    expect(p.party, 'سعد');
  });

  test('نصوص عادية لا تُفسَّر أوامر', () {
    for (final t in ['مرحبا', 'سعره 15', 'قوارير رياضية', 'خصم 20%']) {
      expect(ActionParser.parse(t), isNull, reason: t);
    }
  });

  test('لا كتابة قبل التأكيد، ونعم تنفذ مرة واحدة', () async {
    final log = <ActionProposal>[];
    final e = _e(log);
    var r = await e.onText('سند قبض من أحمد 500');
    expect(r.single, contains('أنفذ'));
    expect(log, isEmpty);
    r = await e.onText('نعم');
    expect(log.length, 1);
    expect(log.first.amount, 500);
    r = await e.onText('نعم');
    expect(log.length, 1);
  });

  test('لا تلغي، ونص آخر يذكّر بالمعلّق دون تنفيذ', () async {
    final log = <ActionProposal>[];
    final e = _e(log);
    await e.onText('دفعت 300 لمحمد');
    var r = await e.onText('كيف الحال بعد');
    expect(r.single, contains('بانتظار'));
    r = await e.onText('لا');
    expect(log, isEmpty);
    expect(e.pending, isNull);
  });

  test('حقل ناقص: يسأل ثم يؤكد ثم ينفذ', () async {
    final log = <ActionProposal>[];
    final e = _e(log);
    var r = await e.onText('سند قبض 700');
    expect(r.single, contains('ممن'));
    r = await e.onText('خالد');
    expect(r.single, contains('أنفذ'));
    await e.onText('تمام');
    expect(log.single.party, 'خالد');
    expect(log.single.amount, 700);
  });
}
