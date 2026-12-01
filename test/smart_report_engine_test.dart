/// اختبارات التقرير الذكي الشامل (دفعة v0.3.13).
///
/// تغطي: التركيب من محركات المشروع دون إعادة حساب، ثبات ترتيب
/// الأقسام والمعرفات، خطورة كل قسم من محركه الأم (الأعمار حرجة في
/// شريحة 90+ كما في مركز التنبيهات)، عدم جمع المبالغ عبر العملات
/// في قسم الأعمار والتوصيات النصية، الحراسة الصريحة للبيانات
/// الفارغة، وحتمية النص الكامل (نفس المدخلات = نفس النص).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/aging_engine.dart';
import 'package:fatoora/intelligence/alert_center_engine.dart';
import 'package:fatoora/intelligence/analytics_engine.dart';
import 'package:fatoora/intelligence/health_engine.dart';
import 'package:fatoora/intelligence/models.dart';
import 'package:fatoora/intelligence/proactive_engine.dart';
import 'package:fatoora/intelligence/smart_report_engine.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';

const _day = Duration(days: 1);

InvoiceDoc _invoice({
  required String number,
  required DateTime date,
  String client = 'عميل التقرير',
  String currency = '',
  double paid = 0,
  double price = 1000,
  bool draft = false,
  DocType type = DocType.invoice,
}) {
  final d = InvoiceDoc(
    id: 0,
    docNumber: number,
    docType: type,
    dateIso:
        '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}',
    clientName: client,
    currency: currency,
    paidAmount: paid,
    isDraft: draft,
  );
  d.items.add(
    InvoiceItem(
      id: InvoiceItem.newId(),
      type: 'صنف',
      quantity: 2,
      unitPrice: price,
    ),
  );
  return d;
}

HealthReport _health({int errors = 0, int warnings = 0}) {
  final issues = <HealthIssue>[];
  for (var i = 0; i < errors; i++) {
    issues.add(
      HealthIssue(
        check: HealthCheck.incompleteDocs,
        level: HealthLevel.error,
        message: 'خطأ $i',
      ),
    );
  }
  for (var i = 0; i < warnings; i++) {
    issues.add(
      HealthIssue(
        check: HealthCheck.incompleteDocs,
        level: HealthLevel.warning,
        message: 'تحذير $i',
      ),
    );
  }
  return HealthReport(issues: issues, checkedDocs: 2);
}

void main() {
  final now = DateTime(2026, 12, 1);

  group('البنية والترتيب', () {
    test('الأقسام الثمانية بترتيبها الثابت ومعرفات مستقرة', () {
      final docs = [_invoice(number: 'FTR-0001', date: now)];
      final r = SmartReportEngine.build(
        docs: docs,
        kpis: AnalyticsEngine.computeKpis(docs, now),
        now: now,
      );
      final ids = r.sections.map((s) => s.id).toList();
      expect(ids, [
        'summary',
        'financial',
        'aging',
        'trend',
        'tops',
        'alerts',
        'followup',
        'recommendations',
      ]);
      expect(r.criticalCount, 0);
      expect(r.warningCount, 0);
    });

    test('حارس البيانات الفارغة: قسم واحد بنص صريح والتقرير فارغ معنىً', () {
      final r = SmartReportEngine.build(
        docs: const [],
        kpis: AnalyticsEngine.computeKpis(const [], now),
        now: now,
      );
      expect(r.sections.length, 1);
      expect(r.sections.first.id, 'summary');
      expect(r.isEmpty, isTrue);
      expect(r.toPlainText(), contains('لا توجد بيانات بعد'));
    });

    test('حتمية النص الكامل: نفس المدخلات تعطي نفس النص', () {
      final docs = [
        _invoice(number: 'FTR-0001', date: now.subtract(_day * 40)),
        _invoice(number: 'FTR-0002', date: now.subtract(_day * 10), paid: 2000),
      ];
      SmartReport buildAgain() => SmartReportEngine.build(
        docs: docs,
        kpis: AnalyticsEngine.computeKpis(docs, now),
        aging: AgingEngine.build(docs, now: now),
        alerts: AlertCenterEngine.build(docs: docs, now: now),
        now: now,
      );
      expect(buildAgain().toPlainText(), buildAgain().toPlainText());
    });
  });

  group('الأعمار والخطورة', () {
    test(
      'شريحة 90+ تجعل قسم الأعمار والتوصيات حرجين كما في مركز التنبيهات',
      () {
        final docs = [
          _invoice(number: 'FTR-0003', date: now.subtract(_day * 100)),
        ];
        final r = SmartReportEngine.build(
          docs: docs,
          kpis: AnalyticsEngine.computeKpis(docs, now),
          aging: AgingEngine.build(docs, now: now),
          alerts: AlertCenterEngine.build(docs: docs, now: now),
          now: now,
        );
        final aging = r.sections.singleWhere((s) => s.id == 'aging');
        expect(aging.severity, SmartReportSeverity.critical);
        expect(aging.lines.join(' '), contains('FTR-0003'));
        expect(aging.lines.join(' '), contains('أكثر من 90 يوماً'));
        final recs = r.sections.singleWhere((s) => s.id == 'recommendations');
        expect(recs.severity, SmartReportSeverity.critical);
        expect(recs.lines.join(' '), contains('ابدأ التحصيل'));
      },
    );

    test('المبالغ لكل عملة منفصلة في قسم الأعمار ولا تجمع عبر العملات', () {
      final docs = [
        _invoice(
          number: 'FTR-0001',
          date: now.subtract(_day * 40),
          currency: 'SAR',
        ),
        _invoice(
          number: 'FTR-0002',
          date: now.subtract(_day * 40),
          currency: 'USD',
        ),
      ];
      final r = SmartReportEngine.build(
        docs: docs,
        kpis: AnalyticsEngine.computeKpis(docs, now),
        aging: AgingEngine.build(docs, now: now),
        now: now,
      );
      final aging = r.sections.singleWhere((s) => s.id == 'aging');
      final agingLines = aging.lines
          .where((l) => l.startsWith('31 - 60 يوماً'))
          .toList();
      expect(agingLines.length, 2);
      expect(agingLines.join(' '), contains('SAR'));
      expect(agingLines.join(' '), contains('USD'));
      // لا سطر يجمع العملتين في رقم واحد بنفس العملة.
      expect(
        agingLines.where((l) => l.contains('SAR') && l.contains('USD')),
        isEmpty,
      );
    });

    test('الأعمار الفارغة تعطي قسماً سليماً بنص صريح', () {
      final docs = [_invoice(number: 'FTR-0001', date: now, paid: 2000)];
      final r = SmartReportEngine.build(
        docs: docs,
        kpis: AnalyticsEngine.computeKpis(docs, now),
        aging: AgingEngine.build(docs, now: now),
        now: now,
      );
      final aging = r.sections.singleWhere((s) => s.id == 'aging');
      expect(aging.severity, SmartReportSeverity.ok);
      expect(aging.lines.first, contains('لا توجد مبالغ متأخرة'));
    });
  });

  group('الصحة والتنبيهات والتوصيات', () {
    test('أخطاء الصحة تجعل الملخص والتوصيات حرجين بنصوصها', () {
      final docs = [_invoice(number: 'FTR-0001', date: now)];
      final health = _health(errors: 2, warnings: 1);
      final r = SmartReportEngine.build(
        docs: docs,
        kpis: AnalyticsEngine.computeKpis(docs, now),
        health: health,
        now: now,
      );
      final summary = r.sections.singleWhere((s) => s.id == 'summary');
      expect(summary.severity, SmartReportSeverity.critical);
      expect(summary.lines.join(' '), contains('درجة صحة البيانات'));
      final recs = r.sections.singleWhere((s) => s.id == 'recommendations');
      expect(recs.lines.join(' '), contains('أصلح 2 خطأ'));
    });

    test('التنبيهات تُذكر بعناوينها ودرجاتها في القسم المخصص', () {
      final docs = [
        _invoice(number: 'FTR-0003', date: now.subtract(_day * 100)),
      ];
      final r = SmartReportEngine.build(
        docs: docs,
        kpis: AnalyticsEngine.computeKpis(docs, now),
        alerts: AlertCenterEngine.build(docs: docs, now: now),
        now: now,
      );
      final alerts = r.sections.singleWhere((s) => s.id == 'alerts');
      expect(alerts.severity, SmartReportSeverity.critical);
      expect(alerts.lines.join(' '), contains('ديون متأخرة تحتاج تحصيلاً'));
      expect(alerts.lines.join(' '), contains('[حرج]'));
    });

    test('نسخة احتياطية مستحقة تظهر في التوصيات من مركز التنبيهات', () {
      final docs = [_invoice(number: 'FTR-0001', date: now)];
      final alerts = AlertReport(
        alerts: [
          SmartAlert(
            id: 'backup_due',
            severity: AlertSeverity.info,
            category: AlertCategory.backup,
            title: 'النسخة الاحتياطية مستحقة',
            body: 'شغّلها من الإعدادات.',
          ),
        ],
        generatedAt: now,
      );
      final r = SmartReportEngine.build(
        docs: docs,
        kpis: AnalyticsEngine.computeKpis(docs, now),
        alerts: alerts,
        now: now,
      );
      final recs = r.sections.singleWhere((s) => s.id == 'recommendations');
      expect(recs.lines.join(' '), contains('النسخة الاحتياطية مستحقة'));
    });

    test('التوصيات الفارغة تعطي النص الإيجابي الصريح', () {
      final docs = [_invoice(number: 'FTR-0001', date: now, paid: 2000)];
      final r = SmartReportEngine.build(
        docs: docs,
        kpis: AnalyticsEngine.computeKpis(docs, now),
        aging: AgingEngine.build(docs, now: now),
        now: now,
      );
      final recs = r.sections.singleWhere((s) => s.id == 'recommendations');
      expect(recs.severity, SmartReportSeverity.ok);
      expect(recs.lines.first, contains('لا توصيات إضافية'));
    });
  });

  group('الاتجاه والأعلى والمتابعة', () {
    test('التنبؤ يظهر بنطاقه وثقته وطريقته كما هو دون إعادة حساب', () {
      final docs = [_invoice(number: 'FTR-0001', date: now)];
      final f = ForecastResult(
        history: [
          MonthlyPoint(year: 2026, month: 10, revenue: 1000, invoices: 1),
          MonthlyPoint(year: 2026, month: 11, revenue: 1200, invoices: 1),
        ],
        nextYear: 2026,
        nextMonth: 12,
        forecastValue: 1150,
        lower: 900,
        upper: 1400,
        confidenceLabel: 'متوسطة',
        trendPct: 20,
        methodNote: 'متوسط متحرك مرجح',
      );
      final r = SmartReportEngine.build(
        docs: docs,
        kpis: AnalyticsEngine.computeKpis(docs, now),
        forecast: f,
        now: now,
      );
      final trend = r.sections.singleWhere((s) => s.id == 'trend');
      final text = trend.lines.join(' ');
      expect(text, contains('ديسمبر 2026'));
      expect(text, contains('900.00'));
      expect(text, contains('1,400.00'));
      expect(text, contains('متوسط متحرك مرجح'));
    });

    test('المتابعة الاستباقية تعرض العروض والغائبين والضريبة لكل عملة', () {
      final docs = [
        _invoice(number: 'FTR-0001', date: now.subtract(_day * 20), paid: 0),
      ];
      final p = ProactiveReport(
        insights: const [],
        expectedCollections: {'FTR-0001': now.add(_day * 5)},
        followUpQuotes: {'QTN-0002': 9},
        dormantCustomers: {'مؤسسة النور': 50},
        pendingVatByCurrency: {'SAR': 150, 'USD': 10},
        generatedAt: now,
      );
      final r = SmartReportEngine.build(
        docs: docs,
        kpis: AnalyticsEngine.computeKpis(docs, now),
        proactive: p,
        now: now,
      );
      final fu = r.sections.singleWhere((s) => s.id == 'followup');
      final text = fu.lines.join(' ');
      expect(text, contains('QTN-0002'));
      expect(text, contains('مؤسسة النور'));
      expect(text, contains('150.00 SAR'));
      expect(text, contains('10.00 USD'));
    });

    test('الأعلى العملاء والأصناف مرقمة بالترتيب الممرر كما هي', () {
      final docs = [_invoice(number: 'FTR-0001', date: now)];
      final clients = [
        TopClientStats(
          name: 'مؤسسة النور',
          docsCount: 3,
          total: 9000,
          outstanding: 1000,
        ),
        TopClientStats(
          name: 'شركة الأفق',
          docsCount: 1,
          total: 2000,
          outstanding: 0,
        ),
      ];
      final items = [
        TopItemStats(
          label: 'ورق A4',
          code: 'ITM-1',
          quantity: 10,
          revenue: 5000,
          avgPrice: 500,
          lastPrice: 520,
          docsCount: 3,
        ),
      ];
      final r = SmartReportEngine.build(
        docs: docs,
        kpis: AnalyticsEngine.computeKpis(docs, now),
        topClients: clients,
        topItems: items,
        now: now,
      );
      final tops = r.sections.singleWhere((s) => s.id == 'tops');
      final text = tops.lines.join(' ');
      expect(text, contains('1) مؤسسة النور'));
      expect(text, contains('2) شركة الأفق'));
      expect(text, contains('ورق A4'));
    });
  });
}
