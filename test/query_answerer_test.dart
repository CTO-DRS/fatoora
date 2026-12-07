import 'package:fatoora/assistant/query_answerer.dart';
import 'package:fatoora/debts/debt_engine.dart';
import 'package:fatoora/models/debt.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('فهم الأسئلة', () {
    expect(QueryAnswerer.parse('كم لي عند الناس؟')?.kind, QueryKind.debtsToMe);
    expect(QueryAnswerer.parse('كم علي')?.kind, QueryKind.debtsIOwe);
    expect(
      QueryAnswerer.parse('مين المتأخرين في الدفع من العملاء')?.kind,
      QueryKind.overdue,
    );
    expect(QueryAnswerer.parse('كم باقي من الأرز')?.kind, QueryKind.stockItem);
    expect(QueryAnswerer.parse('كم باقي من الأرز')?.item, 'الارز');
    expect(
      QueryAnswerer.parse('اي اصناف ناقصة في المخزون')?.kind,
      QueryKind.lowStock,
    );
    expect(QueryAnswerer.parse('كم ربحي هذا الشهر')?.kind, QueryKind.profit);
    expect(QueryAnswerer.parse('كم مبيعات اليوم')?.kind, QueryKind.sales);
    expect(QueryAnswerer.parse('كم لي عند علي')?.kind, QueryKind.partyBalance);
    expect(QueryAnswerer.parse('كم لي عند علي')?.item, 'علي');
    expect(QueryAnswerer.parse('رصيد مع مؤسسة الأمل')?.item, 'موسسه الامل');
    expect(QueryAnswerer.parse('استلمت من علي 300'), isNull);
    expect(QueryAnswerer.parse('صباح الخير'), isNull);
  });

  test('إجابة الديون من الأطراف', () {
    final parties = DebtEngine.parties(
      DebtEngine.fromManual([
        Debt(
          id: 1,
          direction: DebtDirection.owedToMe,
          party: 'علي',
          amount: 700,
          dateIso: '2026-11-01',
          dueIso: '2026-11-10',
          currency: 'ر.س',
        ),
        Debt(
          id: 2,
          direction: DebtDirection.iOwe,
          party: 'مورد',
          amount: 90,
          dateIso: '2026-11-01',
          currency: 'ر.س',
        ),
      ]),
    );
    final now = DateTime(2026, 12, 7);
    String a(String q) => QueryAnswerer.answer(
      QueryAnswerer.parse(q)!,
      parties: parties,
      stock: const [],
      docs: const [],
      currency: 'ر.س',
      now: now,
    );
    expect(a('كم لي'), contains('700'));
    expect(a('كم علي'), contains('90'));
    expect(a('المتأخرين من العملاء'), contains('علي'));
    expect(a('كم لي عند علي'), contains('700'));
    expect(a('كم لي عند سعد'), contains('ما لقيت'));
    expect(a('كم باقي من الارز'), contains('ما لقيت'));
    expect(a('كم ربحي'), contains('ما في فواتير'));
  });
}
