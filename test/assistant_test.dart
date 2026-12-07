import 'dart:io';
import 'dart:typed_data';

import 'package:fatoora/ai/ai_studio_service.dart';
import 'package:fatoora/assistant/assistant_engine.dart';
import 'package:fatoora/assistant/assistant_memory.dart';
import 'package:fatoora/screens/assistant_screen.dart';
import 'package:fatoora/services/settings_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

AssistantEngine _engine({
  String store = 's1',
  AiResult<AiProductGuess>? guess,
  AiResult<AiChatTurn>? cloud,
  List<int>? cloudCalls,
}) {
  return AssistantEngine(
    storeId: store,
    describe: (_) async =>
        guess ??
        const AiResult.ok(
          AiProductGuess(
            name: 'قوارير رياضية',
            category: 'أدوات',
            description: 'خفيفة',
          ),
        ),
    chat: (h, d) async {
      cloudCalls?.add(1);
      return cloud ?? const AiResult.fail(AiFailure.unavailable);
    },
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('الشاشة: ترحيب وحقل إدخال وزر صورة، وكتابة رسالة بلا انهيار', (
    tester,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => SettingsProvider(),
        child: const MaterialApp(home: AssistantScreen()),
      ),
    );
    expect(find.textContaining('أرسل لي صورة المنتج'), findsOneWidget);
    expect(find.byKey(const Key('assistant_photo')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('assistant_input')), 'ساعة');
    await tester.tap(find.byKey(const Key('assistant_send')));
    await tester.pump();
    expect(find.text('ساعة'), findsOneWidget);
  });

  test('التحية لا تبدأ مسار منتج ولا تغيّر المسودة', () async {
    final e = _engine();
    final r = await e.onText('مرحبا');
    expect(e.draft.name, isEmpty);
    expect(r.single, contains('أرسل لي صورة'));
    expect(r.single, isNot(contains('كم سعر')));
    for (final g in ['هلا', 'السلام عليكم', 'شكراً', 'كيف حالك؟', 'تمام']) {
      await e.onText(g);
      expect(e.draft.name, isEmpty, reason: g);
    }
  });

  test('سؤال أو رقم مجرد لا يصير اسم منتج، والاسم الحقيقي يُقبل', () async {
    final e = _engine();
    await e.onText('كم سعر الشحن؟');
    expect(e.draft.name, isEmpty);
    await e.onText('150');
    expect(e.draft.name, isEmpty);
    await e.onText('قارورة شرب');
    expect(e.draft.name, 'قارورة شرب');
  });

  test('التحية أثناء تعبئة بطاقة تعيد السؤال الحالي بلا تلف', () async {
    final e = _engine();
    await e.onPhoto(Uint8List(4));
    final r = await e.onText('مرحبا');
    expect(r.single, contains('كم سعر'));
    expect(e.draft.price, isNull);
    expect(e.draft.name, 'قوارير رياضية');
  });

  test('الأرقام العربية والأسعار', () {
    expect(AssistantEngine.parsePrice('٣٥ ريال'), 35);
    expect(AssistantEngine.parsePrice('12٫5'), 12.5);
    expect(AssistantEngine.parsePrice('بدون رقم'), isNull);
  });

  test('تدفق كامل: صورة ← سعر ← وحدة ← عرض ← جاهز', () async {
    final e = _engine();
    final r1 = await e.onPhoto(Uint8List(4));
    expect(r1.last, contains('كم سعر'));
    expect(e.ready, isFalse);
    final r2 = await e.onText('٢٥');
    expect(e.draft.price, 25);
    expect(r2.last, contains('وحدة'));
    await e.onText('كرتون فيه 12');
    expect(e.draft.unit, 'كرتون');
    expect(e.draft.pack, '12 حبة');
    final r4 = await e.onText('خصم 20%');
    expect(e.draft.offer, 'خصم 20%');
    expect(e.ready, isTrue);
    expect(r4.last, contains('جاهزة'));
  });

  test('"لا" على العرض يكمل بلا عرض، والتعديل بعد الجاهزية', () async {
    final e = _engine();
    await e.onPhoto(Uint8List(4));
    await e.onText('10 ريال حبة');
    expect(e.draft.unit, 'حبة');
    await e.onText('لا');
    expect(e.ready, isTrue);
    expect(e.draft.offer, '');
    await e.onText('السعر 12');
    expect(e.draft.price, 12);
    await e.onText('غير الاسم الى قارورة ماء');
    expect(e.draft.name, 'قارورة ماء');
  });

  test('فشل الرؤية: يسأل عن الاسم ثم يكمل', () async {
    final e = _engine(guess: const AiResult.fail(AiFailure.quota));
    final r = await e.onPhoto(Uint8List(4));
    expect(r.first, contains('انتهى رصيد'));
    expect(r.last, contains('اسم المنتج'));
    await e.onText('ساعة يد');
    expect(e.draft.name, 'ساعة يد');
  });

  test(
    'رقمان في إجابة السعر يذهبان للنموذج السحابي، وفشله يعيد السؤال',
    () async {
      final calls = <int>[];
      final ok = _engine(
        cloud: const AiResult.ok(
          AiChatTurn(
            reply: 'x',
            fields: {'price': 25, 'pack': '12 حبة', 'unit': 'كرتون'},
          ),
        ),
        cloudCalls: calls,
      );
      await ok.onPhoto(Uint8List(4));
      await ok.onText('الكرتون 12 حبة بـ 25');
      expect(calls.length, 1);
      expect(ok.draft.price, 25);
      expect(ok.draft.pack, '12 حبة');

      final bad = _engine();
      await bad.onPhoto(Uint8List(4));
      final r = await bad.onText('الكرتون 12 حبة بـ 25');
      expect(bad.draft.price, isNull);
      expect(r.single, contains('ما فهمت'));
    },
  );

  test('الذاكرة: يتذكر المنتج في الجلسة التالية ولكل متجر على حدة', () async {
    final a = _engine(store: 'A');
    await a.onPhoto(Uint8List(4));
    await a.onText('30');
    await a.onText('دزينة');
    await a.onText('لا');
    expect(a.ready, isTrue);

    final again = _engine(store: 'A');
    final r = await again.onPhoto(Uint8List(4));
    expect(r.any((m) => m.contains('أعرف هذا المنتج')), isTrue);
    expect(again.draft.price, 30);
    expect(again.draft.unit, 'دزينة');

    final other = _engine(store: 'B');
    final r2 = await other.onPhoto(Uint8List(4));
    expect(r2.any((m) => m.contains('أعرف هذا المنتج')), isFalse);
    expect(await AssistantMemory.commonUnit('A'), 'دزينة');
    await AssistantMemory.clear('A');
    expect(await AssistantMemory.count('A'), 0);
  });

  test('تطبيع الاسم يوحّد الهمزة والتاء المربوطة والتشكيل', () {
    expect(
      AssistantMemory.norm('أَحذية  رياضية'),
      AssistantMemory.norm('احذيه رياضيه'),
    );
  });

  test('chatTurn: يحلل الاستجابة ويحوّل الأخطاء', () async {
    final s = AiStudioService(
      transport: _Fake(
        200,
        '{"reply":"تمام","fields":{"price":25},"done":false}',
      ),
      installId: 'abcdefgh12345678',
    );
    final r = await s.chatTurn([
      const AiChatMessage(fromUser: true, text: 'x'),
    ], {});
    expect(r.value!.fields['price'], 25);
    final q = AiStudioService(
      transport: _Fake(429, '{}'),
      installId: 'abcdefgh12345678',
    );
    expect(
      (await q.chatTurn([
        const AiChatMessage(fromUser: true, text: 'x'),
      ], {})).failure,
      AiFailure.quota,
    );
    expect((await q.chatTurn(const [], {})).failure, AiFailure.badInput);
  });
  test('تبويب المساعد في الشريط السفلي يفتح شاشة المساعد مباشرة', () {
    final s = File('lib/screens/main_shell.dart').readAsStringSync();
    final screens = s.substring(
      s.indexOf('_screens = ['),
      s.indexOf('];', s.indexOf('_screens = [')),
    );
    expect(screens.trim().endsWith('AssistantScreen(),'), isTrue);
    expect(s, contains("label: 'المساعد'"));
    expect(s, contains('IntelligenceScreen()'));
  });
}

class _Fake implements AiTransport {
  _Fake(this.code, this.body);
  final int code;
  final String body;
  @override
  Future<(int, String)> post(
    String path,
    String body,
    Map<String, String> headers,
  ) async => (code, this.body);
}
