import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/arabic_invoice_parser.dart';
import 'package:fatoora/intelligence/conversation_context_engine.dart';

void main() {
  group('ConversationContext — isEmpty/hasContext', () {
    test('السياق الفارغ isEmpty=true', () {
      const ctx = ConversationContext(kind: ConversationContextKind.empty);
      expect(ctx.isEmpty, isTrue);
      expect(ctx.hasContext, isFalse);
    });

    test('سيط فاتورة hasContext=true', () {
      const ctx = ConversationContext(
        kind: ConversationContextKind.lastInvoice,
        clientName: 'محمد',
      );
      expect(ctx.isEmpty, isFalse);
      expect(ctx.hasContext, isTrue);
    });
  });

  group('ConversationContextEngine — detectReference', () {
    test('أمر صريح (أنشئ فاتورة لمحمد) = explicit', () {
      expect(
        ConversationContextEngine.detectReference('أنشئ فاتورة لمحمد'),
        CommandReference.explicit,
      );
    });

    test('كررها = repeatLast', () {
      expect(
        ConversationContextEngine.detectReference('كررها'),
        CommandReference.repeatLast,
      );
    });

    test('كرر الفاتورة = repeatLast', () {
      expect(
        ConversationContextEngine.detectReference('كرر الفاتورة'),
        CommandReference.repeatLast,
      );
    });

    test('نفس الفاتورة = repeatLast', () {
      expect(
        ConversationContextEngine.detectReference('نفس الفاتورة'),
        CommandReference.repeatLast,
      );
    });

    test('أضف 5 سكر = appendToLast', () {
      expect(
        ConversationContextEngine.detectReference('أضف 5 سكر'),
        CommandReference.appendToLast,
      );
    });

    test('أضف فاتورة = explicit (ليس إضافة)', () {
      expect(
        ConversationContextEngine.detectReference('أضف فاتورة لمحمد'),
        CommandReference.explicit,
      );
    });

    test('كم الإجمالي = queryLast', () {
      expect(
        ConversationContextEngine.detectReference('كم الإجمالي'),
        CommandReference.queryLast,
      );
    });

    test('كم المتبقي = queryLast', () {
      expect(
        ConversationContextEngine.detectReference('كم المتبقي'),
        CommandReference.queryLast,
      );
    });

    test('غيّر السعر = modifyLast', () {
      expect(
        ConversationContextEngine.detectReference('غيّر السعر لـ 120'),
        CommandReference.modifyLast,
      );
    });

    test('احذف الصنف = modifyLast', () {
      expect(
        ConversationContextEngine.detectReference('احذف الصنف الأول'),
        CommandReference.modifyLast,
      );
    });

    test('احذف العميل = explicit (ليس تعديل فاتورة)', () {
      expect(
        ConversationContextEngine.detectReference('احذف العميل'),
        CommandReference.explicit,
      );
    });

    test('نص فارغ = none', () {
      expect(
        ConversationContextEngine.detectReference(''),
        CommandReference.none,
      );
    });
  });

  group('ConversationContextEngine — resolve', () {
    test('أمر صريح لا يستخدم السياق', () {
      const intent = ParsedIntent(
        kind: IntentKind.createInvoice,
        clientName: 'محمد',
        raw: 'أنشئ فاتورة لمحمد',
      );
      const ctx = ConversationContext(
        kind: ConversationContextKind.lastInvoice,
        clientName: 'أحمد',
      );
      final result = ConversationContextEngine.resolve(
        'أنشئ فاتورة لمحمد',
        intent,
        ctx,
      );
      expect(result.reference, CommandReference.explicit);
      expect(result.contextUsed, isFalse);
      expect(result.resolvedClient, 'محمد');
    });

    test('كررها مع سياق → resolvedClient من السياق', () {
      const intent = ParsedIntent(
        kind: IntentKind.repeatLast,
        raw: 'كررها',
      );
      const ctx = ConversationContext(
        kind: ConversationContextKind.lastInvoice,
        clientName: 'محمد',
      );
      final result = ConversationContextEngine.resolve('كررها', intent, ctx);
      expect(result.reference, CommandReference.repeatLast);
      expect(result.contextUsed, isTrue);
      expect(result.resolvedClient, 'محمد');
    });

    test('كررها بلا سياق → none (لا يمكن الحل)', () {
      const intent = ParsedIntent(
        kind: IntentKind.repeatLast,
        raw: 'كررها',
      );
      const ctx = ConversationContext(kind: ConversationContextKind.empty);
      final result = ConversationContextEngine.resolve('كررها', intent, ctx);
      expect(result.reference, CommandReference.none);
      expect(result.contextUsed, isFalse);
    });

    test('أمر صريح بعميل + سياق مختلف → يحترم الأمر', () {
      const intent = ParsedIntent(
        kind: IntentKind.createInvoice,
        clientName: 'أحمد',
        raw: 'فاتورة لأحمد',
      );
      const ctx = ConversationContext(
        kind: ConversationContextKind.lastInvoice,
        clientName: 'محمد',
      );
      final result = ConversationContextEngine.resolve(
        'فاتورة لأحمد',
        intent,
        ctx,
      );
      expect(result.resolvedClient, 'أحمد');
      expect(result.contextUsed, isFalse);
    });
  });

  group('ConversationContextEngine — buildContextFrom', () {
    test('من أمر createInvoice → lastInvoice', () {
      const cmd = ContextualCommand(
        intent: ParsedIntent(
          kind: IntentKind.createInvoice,
          clientName: 'محمد',
          raw: 'فاتورة لمحمد',
        ),
        reference: CommandReference.explicit,
        resolvedClient: 'محمد',
      );
      final ctx = ConversationContextEngine.buildContextFrom(cmd);
      expect(ctx.kind, ConversationContextKind.lastInvoice);
      expect(ctx.clientName, 'محمد');
    });

    test('من أمر recordPayment → lastPayment', () {
      const cmd = ContextualCommand(
        intent: ParsedIntent(
          kind: IntentKind.recordPayment,
          paymentAmount: 500,
          raw: 'دفعة 500',
        ),
        reference: CommandReference.explicit,
        resolvedClient: 'محمد',
      );
      final ctx = ConversationContextEngine.buildContextFrom(cmd);
      expect(ctx.kind, ConversationContextKind.lastPayment);
      expect(ctx.lastAmount, 500);
    });

    test('من أمر بعميل → lastClient', () {
      const cmd = ContextualCommand(
        intent: ParsedIntent(
          kind: IntentKind.showClientInvoices,
          raw: 'فواتير محمد',
        ),
        reference: CommandReference.explicit,
        resolvedClient: 'محمد',
      );
      final ctx = ConversationContextEngine.buildContextFrom(cmd);
      expect(ctx.kind, ConversationContextKind.lastClient);
      expect(ctx.clientName, 'محمد');
    });

    test('من أمر بلا عميل → empty', () {
      const cmd = ContextualCommand(
        intent: ParsedIntent(
          kind: IntentKind.showSales,
          raw: 'المبيعات',
        ),
        reference: CommandReference.explicit,
        resolvedClient: '',
      );
      final ctx = ConversationContextEngine.buildContextFrom(cmd);
      expect(ctx.kind, ConversationContextKind.empty);
    });
  });

  group('ConversationContextEngine — detectTimeReference', () {
    test('اليوم = Duration.zero', () {
      expect(
        ConversationContextEngine.detectTimeReference('مبيعات اليوم'),
        Duration.zero,
      );
    });

    test('الآن = Duration.zero', () {
      expect(
        ConversationContextEngine.detectTimeReference('الآن'),
        Duration.zero,
      );
    });

    test('أمس = يوم', () {
      expect(
        ConversationContextEngine.detectTimeReference('مبيعات أمس'),
        const Duration(days: 1),
      );
    });

    test('البارحة = يوم', () {
      expect(
        ConversationContextEngine.detectTimeReference('البارحة'),
        const Duration(days: 1),
      );
    });

    test('الأسبوع الماضي = 7 أيام', () {
      expect(
        ConversationContextEngine.detectTimeReference('الأسبوع الماضي'),
        const Duration(days: 7),
      );
    });

    test('الشهر الماضي = 30 يوم', () {
      expect(
        ConversationContextEngine.detectTimeReference('الشهر الماضي'),
        const Duration(days: 30),
      );
    });

    test('لا مرجع زمني = null', () {
      expect(
        ConversationContextEngine.detectTimeReference('فاتورة لمحمد'),
        isNull,
      );
    });
  });

  group('ConversationContextEngine — سيناريوهات محادثة', () {
    test('محادثة: فاتورة → كررها → كم الإجمالي', () {
      // 1) أنشئ فاتورة لمحمد.
      const intent1 = ParsedIntent(
        kind: IntentKind.createInvoice,
        clientName: 'محمد',
        raw: 'فاتورة لمحمد',
      );
      const ctx1 = ConversationContext(kind: ConversationContextKind.empty);
      final cmd1 = ConversationContextEngine.resolve('فاتورة لمحمد', intent1, ctx1);
      final newCtx = ConversationContextEngine.buildContextFrom(cmd1);
      expect(newCtx.clientName, 'محمد');

      // 2) كررها (للعميل نفسه).
      const intent2 = ParsedIntent(
        kind: IntentKind.repeatLast,
        raw: 'كررها',
      );
      final cmd2 = ConversationContextEngine.resolve('كررها', intent2, newCtx);
      expect(cmd2.resolvedClient, 'محمد');
      expect(cmd2.contextUsed, isTrue);

      // 3) كم الإجمالي؟
      const intent3 = ParsedIntent(
        kind: IntentKind.unknown,
        raw: 'كم الإجمالي',
      );
      final cmd3 = ConversationContextEngine.resolve('كم الإجمالي', intent3, newCtx);
      expect(cmd3.reference, CommandReference.queryLast);
    });

    test('محادثة: دفعة → كررها (تسجيل دفعة أخرى للعميل نفسه)', () {
      const intent1 = ParsedIntent(
        kind: IntentKind.recordPayment,
        clientName: 'محمد',
        paymentAmount: 100,
        raw: 'سجل دفعة 100 من محمد',
      );
      const ctx1 = ConversationContext(kind: ConversationContextKind.empty);
      final cmd1 = ConversationContextEngine.resolve(
        'سجل دفعة 100 من محمد',
        intent1,
        ctx1,
      );
      final newCtx = ConversationContextEngine.buildContextFrom(cmd1);
      expect(newCtx.kind, ConversationContextKind.lastPayment);
      expect(newCtx.clientName, 'محمد');
      expect(newCtx.lastAmount, 100);
    });

    test('محادثة: فاتورة → أضف 5 سكر (إضافة لآخر فاتورة)', () {
      const intent1 = ParsedIntent(
        kind: IntentKind.createInvoice,
        clientName: 'محمد',
        raw: 'فاتورة لمحمد',
      );
      const ctx1 = ConversationContext(kind: ConversationContextKind.empty);
      final cmd1 = ConversationContextEngine.resolve('فاتورة لمحمد', intent1, ctx1);
      final newCtx = ConversationContextEngine.buildContextFrom(cmd1);

      const intent2 = ParsedIntent(
        kind: IntentKind.addItems,
        raw: 'أضف 5 سكر',
      );
      final cmd2 = ConversationContextEngine.resolve('أضف 5 سكر', intent2, newCtx);
      expect(cmd2.reference, CommandReference.appendToLast);
      expect(cmd2.contextUsed, isTrue);
      expect(cmd2.resolvedClient, 'محمد');
    });
  });
}
