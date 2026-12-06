import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/commerce/training_scenario_builder.dart';
import 'package:fatoora/models/invoice.dart';

void main() {
  group('TrainingScenario — الأسماء والأوصاف', () {
    test('كل سيناريو له label عربي', () {
      for (final s in TrainingScenario.values) {
        expect(s.label, isNotEmpty, reason: 'label فارغ: $s');
      }
    });

    test('كل سيناريو له description عربي', () {
      for (final s in TrainingScenario.values) {
        expect(s.description, isNotEmpty, reason: 'description فارغ: $s');
      }
    });

    test('5 سيناريوهات متوقعة', () {
      expect(TrainingScenario.values.length, 5);
      expect(TrainingScenario.values, contains(TrainingScenario.seasonal));
      expect(TrainingScenario.values, contains(TrainingScenario.vipClients));
      expect(TrainingScenario.values, contains(TrainingScenario.lowStock));
      expect(TrainingScenario.values, contains(TrainingScenario.multiCurrency));
      expect(TrainingScenario.values, contains(TrainingScenario.comprehensive));
    });
  });

  group('TrainingScenarioBuilder — specFor', () {
    test('seasonal: 20 فاتورة، 8 عملاء، 6 أصناف', () {
      final spec = TrainingScenarioBuilder.specFor(TrainingScenario.seasonal);
      expect(spec.docCount, 20);
      expect(spec.clientCount, 8);
      expect(spec.itemCount, 6);
    });

    test('vipClients: 15 فاتورة، 5 عملاء', () {
      final spec = TrainingScenarioBuilder.specFor(TrainingScenario.vipClients);
      expect(spec.docCount, 15);
      expect(spec.clientCount, 5);
    });

    test('comprehensive: 30 فاتورة، 10 عملاء، 12 صنف', () {
      final spec = TrainingScenarioBuilder.specFor(
        TrainingScenario.comprehensive,
      );
      expect(spec.docCount, 30);
      expect(spec.clientCount, 10);
      expect(spec.itemCount, 12);
    });

    test('كل المواصفات لها scenario مطابق', () {
      for (final s in TrainingScenario.values) {
        final spec = TrainingScenarioBuilder.specFor(s);
        expect(spec.scenario, s);
      }
    });
  });

  group('TrainingScenarioBuilder — clientsFor', () {
    test('seasonal: 8 عملاء', () {
      final clients = TrainingScenarioBuilder.clientsFor(
        TrainingScenario.seasonal,
      );
      expect(clients.length, 8);
      expect(clients.first, contains('موسمي'));
    });

    test('vipClients: 5 عملاء VIP', () {
      final clients = TrainingScenarioBuilder.clientsFor(
        TrainingScenario.vipClients,
      );
      expect(clients.length, 5);
      for (final c in clients) {
        expect(c, contains('VIP'));
      }
    });

    test('comprehensive يحوي VIP + multiCurrency', () {
      final clients = TrainingScenarioBuilder.clientsFor(
        TrainingScenario.comprehensive,
      );
      expect(clients.length, 10);
      expect(clients.any((c) => c.contains('VIP')), isTrue);
    });
  });

  group('TrainingScenarioBuilder — currenciesFor', () {
    test('multiCurrency: 6 عملات', () {
      final cur = TrainingScenarioBuilder.currenciesFor(
        TrainingScenario.multiCurrency,
      );
      expect(cur.length, 6);
      expect(cur, contains('ر.س'));
    });

    test('seasonal: عملة واحدة (ر.س)', () {
      final cur = TrainingScenarioBuilder.currenciesFor(
        TrainingScenario.seasonal,
      );
      expect(cur.length, 1);
      expect(cur.first, 'ر.س');
    });

    test('comprehensive: 3 عملات', () {
      final cur = TrainingScenarioBuilder.currenciesFor(
        TrainingScenario.comprehensive,
      );
      expect(cur.length, 3);
    });
  });

  group('TrainingScenarioBuilder — itemsFor', () {
    test('seasonal: 6 أصناف', () {
      final items = TrainingScenarioBuilder.itemsFor(TrainingScenario.seasonal);
      expect(items.length, 6);
    });

    test('lowStock: 10 أصناف حرجة', () {
      final items = TrainingScenarioBuilder.itemsFor(TrainingScenario.lowStock);
      expect(items.length, 10);
      for (final i in items) {
        expect(i, contains('حرج'));
      }
    });
  });

  group('TrainingScenarioBuilder — buildDoc', () {
    test('يبني فاتورة صالحة', () {
      final doc = TrainingScenarioBuilder.buildDoc(
        TrainingScenario.seasonal,
        0,
        now: DateTime(2026, 12, 3),
      );
      expect(doc.docNumber, contains('SEASONAL'));
      expect(doc.docNumber, contains('T-'));
      expect(doc.docType, DocType.invoice);
      expect(doc.clientName, isNotEmpty);
      expect(doc.currency, isNotEmpty);
      expect(doc.items.length, 1);
      expect(doc.items.first.quantity, greaterThan(0));
      expect(doc.items.first.unitPrice, greaterThan(0));
      expect(doc.docStatus, DocStatus.approved);
    });

    test('كميات كبيرة لـ seasonal', () {
      final doc = TrainingScenarioBuilder.buildDoc(
        TrainingScenario.seasonal,
        0,
      );
      expect(doc.items.first.quantity, greaterThanOrEqualTo(10));
    });

    test('كميات صغيرة لـ vipClients', () {
      final doc = TrainingScenarioBuilder.buildDoc(
        TrainingScenario.vipClients,
        0,
      );
      expect(doc.items.first.quantity, lessThan(10));
    });

    test('عملة متعددة لـ multiCurrency', () {
      final currencies = <String>{};
      for (var i = 0; i < 12; i++) {
        final doc = TrainingScenarioBuilder.buildDoc(
          TrainingScenario.multiCurrency,
          i,
        );
        currencies.add(doc.currency);
      }
      expect(currencies.length, greaterThan(1));
    });

    test('مدفوع جزئي لبعض الفواتير', () {
      var partialCount = 0;
      for (var i = 0; i < 10; i++) {
        final doc = TrainingScenarioBuilder.buildDoc(
          TrainingScenario.seasonal,
          i,
        );
        if (doc.paidAmount < doc.grandTotal) {
          partialCount++;
        }
      }
      expect(partialCount, greaterThan(0));
    });

    test('prefix مخصص', () {
      final doc = TrainingScenarioBuilder.buildDoc(
        TrainingScenario.vipClients,
        0,
        prefix: 'TEST-',
      );
      expect(doc.docNumber, contains('TEST-'));
    });
  });

  group('TrainingScenarioBuilder — buildDocs', () {
    test('يبني عدد الفواتير المتوقع', () {
      for (final s in TrainingScenario.values) {
        final spec = TrainingScenarioBuilder.specFor(s);
        final docs = TrainingScenarioBuilder.buildDocs(s);
        expect(docs.length, spec.docCount, reason: 'عدد خاطئ لـ $s');
      }
    });

    test('كل الفواتير صالحة', () {
      final docs = TrainingScenarioBuilder.buildDocs(
        TrainingScenario.comprehensive,
      );
      for (final doc in docs) {
        expect(doc.docNumber, isNotEmpty);
        expect(doc.clientName, isNotEmpty);
        expect(doc.items, isNotEmpty);
      }
    });

    test('حتمية: نفس السيناريو = نفس الفواتير', () {
      final now = DateTime(2026, 12, 3);
      final d1 = TrainingScenarioBuilder.buildDocs(
        TrainingScenario.seasonal,
        now: now,
      );
      final d2 = TrainingScenarioBuilder.buildDocs(
        TrainingScenario.seasonal,
        now: now,
      );
      expect(d1.length, d2.length);
      for (var i = 0; i < d1.length; i++) {
        expect(d1[i].docNumber, d2[i].docNumber);
        expect(d1[i].clientName, d2[i].clientName);
        expect(d1[i].grandTotal, d2[i].grandTotal);
      }
    });

    test('comprehensive ينتج 30 فاتورة بعملات متعددة', () {
      final docs = TrainingScenarioBuilder.buildDocs(
        TrainingScenario.comprehensive,
      );
      expect(docs.length, 30);
      final currencies = docs.map((d) => d.currency).toSet();
      expect(currencies.length, greaterThan(1));
    });
  });
}
