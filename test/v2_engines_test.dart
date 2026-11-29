// اختبارات محركات الإصدار 2.0 — Dart خالص (تعمل دون Flutter):
// العملات، الدفعات، أعمار الديون، ملخص الفترة، التحليل الاستباقي،
// سجل العملاء والكتالوج، وكشف الحساب.
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:fatoora/intelligence/aging_engine.dart';
import 'package:fatoora/intelligence/assistant_engine.dart';
import 'package:fatoora/intelligence/intelligence_engine.dart';
import 'package:fatoora/intelligence/models.dart';
import 'package:fatoora/intelligence/period_engine.dart';
import 'package:fatoora/intelligence/proactive_engine.dart';
import 'package:fatoora/intelligence/registry_engine.dart';
import 'package:fatoora/models/catalog_item.dart';
import 'package:fatoora/models/currency.dart';
import 'package:fatoora/models/customer.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/models/payment.dart';

InvoiceDoc _invoice({
  required String number,
  required String client,
  required double total,
  String currency = 'ر.س',
  int daysAgo = 5,
  List<PaymentRecord>? payments,
  double? vatRate,
}) {
  final date = DateTime.now().subtract(Duration(days: daysAgo));
  final doc = InvoiceDoc(
    docNumber: number,
    docType: DocType.invoice,
    dateIso: date.toIso8601String(),
    clientName: client,
    currency: currency,
    vatRate: vatRate ?? 0,
  );
  doc.items.add(
    InvoiceItem(
      id: InvoiceItem.newId(),
      type: 'صنف',
      quantity: 1,
      unitPrice: total,
    ),
  );
  if (payments != null) {
    doc.payments.addAll(payments);
    doc.paidAmount = PaymentMath.total(doc.payments);
  }
  return doc;
}

void main() {
  group('كتالوج العملات', () {
    test('21 عملة مع رموز عربية صحيحة', () {
      expect(CurrencyCatalog.all.length, 21);
      expect(CurrencyCatalog.find('SAR')?.symbol, 'ر.س');
      expect(CurrencyCatalog.find('ر.س')?.code, 'SAR');
      expect(CurrencyCatalog.find('USD')?.symbol, '\$');
      expect(CurrencyCatalog.find('KWD')?.decimals, 3);
      expect(CurrencyCatalog.find('XXX'), isNull);
      expect(CurrencyCatalog.suffixFor(''), '');
      expect(CurrencyCatalog.suffixFor('د.إ'), ' د.إ');
      expect(CurrencyCatalog.displayName('AED'), 'درهم إماراتي');
    });
  });

  group('الدفعات المتعددة', () {
    test('مجموع الدفعات يغذي المبلغ المدفوع وحالة السداد', () {
      final doc = _invoice(
        number: 'FTR-0001',
        client: 'مؤسسة النور',
        total: 1000,
        payments: [
          PaymentRecord(amount: 400, dateIso: DateTime.now().toIso8601String()),
          PaymentRecord(
            amount: 600,
            dateIso: DateTime.now().toIso8601String(),
            method: PaymentMethod.bankTransfer,
            note: 'الدفعة الثانية',
          ),
        ],
      );
      expect(doc.paidAmount, closeTo(1000, 0.0001));
      expect(doc.paymentStatus, PaymentStatus.paid);
      expect(doc.remaining, 0);
      expect(doc.payments.length, 2);
      expect(doc.lastPaymentDate, isNotNull);
      expect(doc.paymentProgress, 1);
    });

    test('سداد جزئي وحساب المتبقي', () {
      final doc = _invoice(
        number: 'FTR-0002',
        client: 'شركة الوفاء',
        total: 800,
        payments: [
          PaymentRecord(amount: 300, dateIso: DateTime.now().toIso8601String()),
        ],
      );
      expect(doc.paymentStatus, PaymentStatus.partial);
      expect(doc.remaining, closeTo(500, 0.0001));
      expect(
        PaymentMath.byMethod(doc.payments)[PaymentMethod.cash],
        closeTo(300, 0.0001),
      );
    });

    test('تسلسل الدفعات JSON دائري', () {
      final p = PaymentRecord(
        amount: 99.5,
        dateIso: '2026-01-15',
        method: PaymentMethod.cheque,
        note: 'شيك رقم 12',
      );
      final json = jsonEncode(p.toJson());
      final back = PaymentRecord.fromJsonMap(
        jsonDecode(json) as Map<String, Object?>,
      );
      expect(back.amount, closeTo(99.5, 0.0001));
      expect(back.method, PaymentMethod.cheque);
      expect(back.note, 'شيك رقم 12');
    });
  });

  group('أعمار الديون', () {
    test('توزيع صحيح على الشرائح حسب عمر الفاتورة', () {
      final docs = [
        _invoice(number: 'FTR-0001', client: 'أ', total: 100, daysAgo: 0),
        _invoice(number: 'FTR-0002', client: 'ب', total: 200, daysAgo: 20),
        _invoice(number: 'FTR-0003', client: 'ج', total: 300, daysAgo: 45),
        _invoice(number: 'FTR-0004', client: 'د', total: 400, daysAgo: 75),
        _invoice(number: 'FTR-0005', client: 'هـ', total: 500, daysAgo: 120),
      ];
      final aging = AgingEngine.build(docs);
      expect(aging.docs.length, 5);
      expect(aging.totalOutstanding, closeTo(1500, 0.0001));
      final cur = aging.currencies.first;
      expect(
        aging.amountsForBucket(AgingBucket.current)[cur],
        closeTo(100, 0.0001),
      );
      expect(
        aging.amountsForBucket(AgingBucket.d30)[cur],
        closeTo(200, 0.0001),
      );
      expect(
        aging.amountsForBucket(AgingBucket.d60)[cur],
        closeTo(300, 0.0001),
      );
      expect(
        aging.amountsForBucket(AgingBucket.d90)[cur],
        closeTo(400, 0.0001),
      );
      expect(
        aging.amountsForBucket(AgingBucket.d90plus)[cur],
        closeTo(500, 0.0001),
      );
      // الأقدم أولاً.
      expect(aging.docs.first.doc.docNumber, 'FTR-0005');
      expect(aging.docs.first.ageDays >= 120, isTrue);
    });

    test('الفواتير المسددة تُستثنى من التقرير', () {
      final docs = [
        _invoice(number: 'FTR-0001', client: 'أ', total: 100, daysAgo: 40),
        _invoice(
          number: 'FTR-0002',
          client: 'ب',
          total: 300,
          daysAgo: 90,
          payments: [
            PaymentRecord(
              amount: 300,
              dateIso: DateTime.now().toIso8601String(),
            ),
          ],
        ),
      ];
      final aging = AgingEngine.build(docs);
      expect(aging.docs.length, 1);
      expect(aging.totalOutstanding, closeTo(100, 0.0001));
    });

    test('متوسط تأخير التحصيل لكل عميل', () {
      final base = DateTime.now().subtract(const Duration(days: 30));
      final doc = InvoiceDoc(
        docNumber: 'FTR-0001',
        docType: DocType.invoice,
        dateIso: base.toIso8601String(),
        clientName: 'عميل التأخير',
      );
      doc.items.add(
        InvoiceItem(
          id: InvoiceItem.newId(),
          type: 'صنف',
          quantity: 1,
          unitPrice: 100,
        ),
      );
      doc.payments.add(
        PaymentRecord(
          amount: 100,
          dateIso: base.add(const Duration(days: 10)).toIso8601String(),
        ),
      );
      doc.paidAmount = 100;
      final delays = AgingEngine.collectionDelayByCustomer([doc]);
      expect(delays['عميل التأخير'] ?? delays.values.first, closeTo(10, 0.001));
    });
  });

  group('ملخص الفترة', () {
    test('نطاق الشهر الحالي يجمع الفواتير والدفعات بالنقد', () {
      final now = DateTime(2026, 3, 20);
      final inMonth = InvoiceDoc(
        docNumber: 'FTR-0001',
        docType: DocType.invoice,
        dateIso: DateTime(2026, 3, 5).toIso8601String(),
        clientName: 'أ',
        currency: 'ر.س',
        vatRate: 0,
      );
      inMonth.items.add(
        InvoiceItem(
          id: InvoiceItem.newId(),
          type: 'صنف',
          quantity: 2,
          unitPrice: 50,
        ),
      );
      // دفعة داخل الفترة وأخرى خارجها.
      inMonth.payments.add(
        PaymentRecord(
          amount: 30,
          dateIso: DateTime(2026, 3, 10).toIso8601String(),
        ),
      );
      final outMonth = InvoiceDoc(
        docNumber: 'FTR-0002',
        docType: DocType.invoice,
        dateIso: DateTime(2026, 2, 5).toIso8601String(),
        clientName: 'ب',
        currency: 'ر.س',
        vatRate: 0,
      );
      outMonth.items.add(
        InvoiceItem(
          id: InvoiceItem.newId(),
          type: 'صنف',
          quantity: 1,
          unitPrice: 70,
        ),
      );
      final report = PeriodEngine.build(
        [inMonth, outMonth],
        range: PeriodRange.thisMonth,
        now: now,
      );
      final stats = report.statsByCurrency['ر.س']!;
      expect(stats.invoicesCount, 1);
      expect(stats.revenue, closeTo(100, 0.0001));
      expect(stats.collected, closeTo(30, 0.0001));
      expect(stats.paymentsByMethod[PaymentMethod.cash], closeTo(30, 0.0001));
    });

    test('نطاقات جاهزة لها حدود منطقية', () {
      final now = DateTime(2026, 6, 15);
      final (from, to) = PeriodRange.thisMonth.bounds(now);
      expect(from.year, 2026);
      expect(from.month, 6);
      expect(to.month, 7);
      final (yFrom, yTo) = PeriodRange.thisYear.bounds(now);
      expect(yFrom.month, 1);
      expect(yTo.year, 2027);
    });
  });

  group('التحليل الاستباقي', () {
    test('تاريخ تحصيل متوقع ومتابعة عروض وضريبة غير محصلة', () {
      final now = DateTime.now();
      final unpaid = _invoice(
        number: 'FTR-0001',
        client: 'عميل منتظم',
        total: 1150,
        vatRate: 15,
        daysAgo: 3,
      );
      final quoteOld = InvoiceDoc(
        docNumber: 'QTN-0001',
        docType: DocType.quotation,
        dateIso: now.subtract(const Duration(days: 12)).toIso8601String(),
        clientName: 'عميل منتظم',
      );
      quoteOld.items.add(
        InvoiceItem(
          id: InvoiceItem.newId(),
          type: 'صنف',
          quantity: 1,
          unitPrice: 500,
        ),
      );
      final report = ProactiveEngine.analyze([unpaid, quoteOld], now: now);
      // توقع تحصيل للفاتورة غير المسددة.
      expect(report.expectedCollections.containsKey('FTR-0001'), isTrue);
      // عرض قديم (12 يوماً) يحتاج متابعة.
      expect(report.followUpQuotes.containsKey('QTN-0001'), isTrue);
      // ضريبة غير محصلة = 15% من 1150 = 172.5.
      expect(report.pendingVatByCurrency['ر.س'], closeTo(172.5, 0.0001));
      expect(report.insights, isNotEmpty);
    });

    test('كل شيء مسدد يعطي تقريراً بلا متأخرات', () {
      final now = DateTime.now();
      final paid = _invoice(
        number: 'FTR-0001',
        client: 'أ',
        total: 200,
        daysAgo: 10,
        payments: [PaymentRecord(amount: 200, dateIso: now.toIso8601String())],
      );
      final report = ProactiveEngine.analyze([paid], now: now);
      expect(report.expectedCollections.isEmpty, isTrue);
      expect(report.pendingVatByCurrency.isEmpty, isTrue);
    });
  });

  group('سجل العملاء والكتالوج', () {
    test('ملخصات العملاء تجمع الفوترة والسداد والأرصدة', () {
      final docs = [
        _invoice(number: 'FTR-0001', client: 'مؤسسة النور', total: 1000),
        _invoice(
          number: 'FTR-0002',
          client: 'مؤسسة النور',
          total: 500,
          daysAgo: 2,
          payments: [
            PaymentRecord(
              amount: 200,
              dateIso: DateTime.now().toIso8601String(),
            ),
          ],
        ),
        _invoice(number: 'FTR-0003', client: 'شركة الوفاء', total: 300),
      ];
      final summaries = RegistryEngine.customerSummaries(docs);
      expect(summaries.length, 2);
      final nour = summaries.firstWhere((s) => s.name == 'مؤسسة النور');
      expect(nour.docsCount, 2);
      expect(nour.totalBilled, closeTo(1500, 0.0001));
      expect(nour.totalPaid, closeTo(200, 0.0001));
      expect(nour.outstanding, closeTo(1300, 0.0001));
      // الأكبر تعاملاً أولاً.
      expect(summaries.first.name, 'مؤسسة النور');
    });

    test('دمج سجل محفوظ بلا مستندات (includeEmptyRecords)', () {
      final docs = [_invoice(number: 'FTR-0001', client: 'أ', total: 100)];
      final records = [CustomerRecord(name: 'عميل بلا مستندات', phone: '05')];
      final summaries = RegistryEngine.customerSummaries(
        docs,
        records: records,
        includeEmptyRecords: true,
      );
      expect(summaries.length, 2);
      final empty = summaries.firstWhere((s) => s.docsCount == 0);
      expect(empty.name, 'عميل بلا مستندات');
      expect(empty.hasContact, isTrue);
    });

    test('ملخصات الكتالوج تجمع الكميات والإيراد وآخر سعر', () {
      final doc = InvoiceDoc(
        docNumber: 'FTR-0001',
        docType: DocType.invoice,
        dateIso: DateTime.now()
            .subtract(const Duration(days: 4))
            .toIso8601String(),
        clientName: 'أ',
      );
      doc.items.add(
        InvoiceItem(
          id: InvoiceItem.newId(),
          type: 'سكر 50 كجم',
          quantity: 3,
          unitPrice: 120,
        ),
      );
      doc.items.add(
        InvoiceItem(
          id: InvoiceItem.newId(),
          type: 'سكر 50 كجم',
          quantity: 2,
          unitPrice: 125,
        ),
      );
      doc.items.add(
        InvoiceItem(
          id: InvoiceItem.newId(),
          type: 'أرز',
          quantity: 5,
          unitPrice: 10,
        ),
      );
      final records = [
        CatalogItemRecord(key: 't:سكر 50 كجم', name: 'سكر 50 كجم'),
      ];
      final summaries = RegistryEngine.catalogSummaries([
        doc,
      ], records: records);
      final sugar = summaries.firstWhere((s) => s.name == 'سكر 50 كجم');
      expect(sugar.quantity, closeTo(5, 0.0001));
      expect(sugar.revenue, closeTo(3 * 120 + 2 * 125, 0.0001));
      expect(sugar.docsCount, 1);
      expect(sugar.record, isNotNull);
      final summariesNoRec = RegistryEngine.catalogSummaries([
        doc,
      ], records: const []);
      expect(summariesNoRec.length, 2);
    });
  });

  group('المساعد 2.0 — الأوامر الجديدة', () {
    test('أمر فتح التقارير يرجع action من النوع الجديد', () {
      final engine = AssistantEngine(null, const []);
      final reply = engine.respond('افتح التقارير المحاسبية');
      expect(reply.action?.type, AssistantActionType.openReports);
    });

    test('أمر كشف حساب يستخرج اسم العميل بمطابقة مرنة', () {
      final doc = _invoice(
        number: 'FTR-0001',
        client: 'مؤسسة النور',
        total: 900,
      );
      final engine = AssistantEngine(null, [doc]);
      final reply = engine.respond('كشف حساب مؤسسة النور');
      expect(reply.action?.type, AssistantActionType.openStatement);
      expect(reply.action?.customer, 'مؤسسة النور');
      // اسم جزئي: يطابق أقرب عميل.
      final reply2 = engine.respond('كشف حساب النور');
      expect(reply2.action?.type, AssistantActionType.openStatement);
      expect(reply2.action?.customer, 'مؤسسة النور');
    });

    test('كشف حساب بلا اسم يعرض العملاء المتاحين', () {
      final doc = _invoice(
        number: 'FTR-0001',
        client: 'شركة الوفاء',
        total: 100,
      );
      final engine = AssistantEngine(null, [doc]);
      final reply = engine.respond('كشف حساب');
      expect(reply.action, isNull);
      expect(reply.text.contains('شركة الوفاء'), isTrue);
    });

    test('سؤال أعمار الديون يجيب من تقرير التحليل', () {
      final docs = [
        _invoice(number: 'FTR-0001', client: 'أ', total: 100, daysAgo: 50),
      ];
      final report = IntelligenceEngine.analyze(docs);
      final engine = AssistantEngine(report, docs);
      final reply = engine.respond('ما أعمار ديوني؟');
      expect(
        reply.text.contains('61 - 60 يوماً') ||
            reply.text.contains('31 - 60 يوماً'),
        isTrue,
      );
      expect(reply.text.contains('FTR-0001'), isTrue);
    });

    test('الأسئلة السريعة تشمل أوامر 2.0', () {
      expect(
        AssistantEngine.quickQuestions.any((q) => q.contains('أعمار')),
        isTrue,
      );
      expect(
        AssistantEngine.quickQuestions.any(
          (q) => q.contains('التقارير المحاسبية'),
        ),
        isTrue,
      );
    });
  });

  group('كشف الحساب', () {
    test('حركات زمنية مرتبة برصيد متراكم صحيح', () {
      final d1 = DateTime(2026, 1, 5);
      final invoice = InvoiceDoc(
        docNumber: 'FTR-0001',
        docType: DocType.invoice,
        dateIso: d1.toIso8601String(),
        clientName: 'عميل الكشف',
        currency: 'ر.س',
      );
      invoice.items.add(
        InvoiceItem(
          id: InvoiceItem.newId(),
          type: 'صنف',
          quantity: 1,
          unitPrice: 1000,
        ),
      );
      invoice.payments.add(
        PaymentRecord(
          amount: 400,
          dateIso: DateTime(2026, 1, 10).toIso8601String(),
        ),
      );
      invoice.payments.add(
        PaymentRecord(
          amount: 600,
          dateIso: DateTime(2026, 1, 20).toIso8601String(),
        ),
      );
      final st = StatementBuilder.build(
        customerName: 'عميل الكشف',
        docs: [invoice],
        currency: 'ر.س',
      );
      expect(st.lines.length, 3);
      expect(st.lines.first.isDebit, isTrue);
      expect(st.lines.first.balanceAfter, closeTo(1000, 0.0001));
      expect(st.lines.last.balanceAfter, closeTo(0, 0.0001));
      expect(st.closingBalance, closeTo(0, 0.0001));
      expect(st.totalBilled, closeTo(1000, 0.0001));
      expect(st.totalPaid, closeTo(1000, 0.0001));
      expect(st.lines.last.payment, isNotNull);
    });

    test('كشف بعملة محددة يستثني فواتير العملات الأخرى', () {
      final sar = _invoice(
        number: 'FTR-0001',
        client: 'أ',
        total: 100,
        currency: 'ر.س',
      );
      final usd = _invoice(
        number: 'FTR-0002',
        client: 'أ',
        total: 50,
        currency: '\$',
      );
      final st = StatementBuilder.build(
        customerName: 'أ',
        docs: [sar, usd],
        currency: 'ر.س',
      );
      expect(st.lines.length, 1);
      expect(st.totalBilled, closeTo(100, 0.0001));
    });
  });
}
