/// اختبارات مركز التنبيهات الذكية (دفعة v0.3.12).
///
/// تغطي: توليد كل تنبيه من مدخلاته الصحيحة، درجات الخطورة،
/// الترتيب المستقر (الخطورة ثم الأولوية ثم المعرف)، العدّادات،
/// عدم جمع المبالغ عبر العملات في جسم الديون المتأخرة، وأخذ
/// أشد مستند متأخر مرجعاً للخطورة، والتقرير الفارغ بلا تنبيهات.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/alert_center_engine.dart';
import 'package:fatoora/intelligence/health_engine.dart';
import 'package:fatoora/inventory/stock_engine.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';

const _day = Duration(days: 1);

InvoiceDoc _invoice({
  required String number,
  required DateTime date,
  String client = 'عميل المطابقة',
  String currency = '',
  double paid = 0,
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
      unitPrice: 1000,
    ),
  );
  return d;
}

StockStatus _stock(String name, double reorderQty) => StockStatus(
  key: name,
  name: name,
  onHand: 5,
  soldInWindow: 40,
  ratePerDay: 2,
  daysCover: 2.5,
  minStock: 10,
  leadDays: 7,
  packSize: 1,
  lastCost: 10,
  isLow: true,
  reorderQty: reorderQty,
);

void main() {
  final now = DateTime(2026, 12, 1);

  group('الديون المتأخرة', () {
    test('المستند الأشد هو مرجع الخطورة — 100 يوم تجعل التنبيه حرجاً', () {
      final docs = [
        _invoice(number: 'FTR-0003', date: now.subtract(_day * 100)),
        _invoice(number: 'FTR-0011', date: now.subtract(_day * 20)),
      ];
      final r = AlertCenterEngine.build(docs: docs, now: now);
      final a = r.alerts.singleWhere((x) => x.id == 'overdue_debts');
      expect(a.severity, AlertSeverity.critical);
      expect(a.count, 2);
      expect(a.body, contains('FTR-0003'));
      expect(a.body, contains('أكثر من 90 يوماً'));
    });

    test('المسدد والمتأخر بلا شريحة يُستبعدان من التنبيه', () {
      final docs = [
        _invoice(number: 'FTR-0020', date: now.subtract(_day * 5), paid: 2000),
        _invoice(
          number: 'QTN-0001',
          date: now.subtract(_day * 100),
          type: DocType.quotation,
        ),
      ];
      final r = AlertCenterEngine.build(docs: docs, now: now);
      expect(r.alerts.any((x) => x.id == 'overdue_debts'), isFalse);
    });

    test('العملات المختلطة تُذكر ولا تُجمع مبالغها أبداً', () {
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
      final r = AlertCenterEngine.build(docs: docs, now: now);
      final a = r.alerts.singleWhere((x) => x.id == 'overdue_debts');
      expect(a.body, contains('بعدة عملات'));
      expect(a.body, contains('SAR'));
      expect(a.body, contains('USD'));
      expect(a.body, isNot(contains('2,000')));
    });

    test('متأخر تحت 90 يوماً فقط يبقى تحذيراً', () {
      final docs = [
        _invoice(number: 'FTR-0007', date: now.subtract(_day * 20)),
      ];
      final r = AlertCenterEngine.build(docs: docs, now: now);
      final a = r.alerts.singleWhere((x) => x.id == 'overdue_debts');
      expect(a.severity, AlertSeverity.warning);
      expect(a.priority, 70);
    });
  });

  group('سلامة البيانات', () {
    test('خطأ واحد يرفع الخطورة إلى حرجة ويعرض عينته', () {
      final docsOver = [
        _invoice(number: 'FTR-0101', date: now.subtract(_day * 2), paid: 5000),
      ];
      final health = HealthReport(
        issues: [
          HealthIssue(
            check: HealthCheck.overpaidDocs,
            level: HealthLevel.error,
            message: 'FTR-0101: المدفوع 5000 يتجاوز الإجمالي 2000',
          ),
          HealthIssue(
            check: HealthCheck.incompleteDocs,
            level: HealthLevel.warning,
            message: 'FTR-0100: فاتورة بدون اسم عميل',
          ),
        ],
        checkedDocs: 2,
      );
      final r = AlertCenterEngine.build(
        docs: docsOver,
        health: health,
        now: now,
      );
      final a = r.alerts.singleWhere((x) => x.id == 'data_health');
      expect(a.severity, AlertSeverity.critical);
      expect(a.count, 2);
      expect(a.body, contains('5000'));
    });

    test('التحذيرات وحدها تبقى تحذيراً — والتقرير السليم بلا تنبيه', () {
      final warnOnly = HealthReport(
        issues: [
          HealthIssue(
            check: HealthCheck.incompleteDocs,
            level: HealthLevel.warning,
            message: 'FTR-0100: فاتورة بدون اسم عميل',
          ),
        ],
        checkedDocs: 1,
      );
      final r1 = AlertCenterEngine.build(
        docs: const [],
        health: warnOnly,
        now: now,
      );
      expect(
        r1.alerts.singleWhere((x) => x.id == 'data_health').severity,
        AlertSeverity.warning,
      );
      final r2 = AlertCenterEngine.build(
        docs: const [],
        health: HealthReport(issues: [], checkedDocs: 0),
        now: now,
      );
      expect(r2.alerts.any((x) => x.id == 'data_health'), isFalse);
    });
  });

  group('إعادة الطلب', () {
    test('الكمية صفر تُستبعد والترتيب حسب الكمية تنازلياً', () {
      final stock = [_stock('زيت', 12), _stock('أرز', 5), _stock('سكر', 0)];
      final r = AlertCenterEngine.build(docs: const [], stock: stock, now: now);
      final a = r.alerts.singleWhere((x) => x.id == 'reorder_stock');
      expect(a.severity, AlertSeverity.warning);
      expect(a.count, 2);
      expect(a.body.indexOf('زيت'), lessThan(a.body.indexOf('أرز')));
      expect(a.body, isNot(contains('سكر')));
    });
  });

  group('فجوات الترقيم', () {
    test('المفقود والمكرر يظهران في الجسم', () {
      final docs = [
        _invoice(number: 'FTR-0001', date: now.subtract(_day * 30)),
        _invoice(number: 'FTR-0003', date: now.subtract(_day * 29)),
        _invoice(number: 'FTR-0004', date: now.subtract(_day * 28)),
        _invoice(number: 'FTR-0004', date: now.subtract(_day * 27)),
      ];
      final r = AlertCenterEngine.build(docs: docs, now: now);
      final a = r.alerts.singleWhere((x) => x.id == 'sequence_gaps');
      expect(a.severity, AlertSeverity.warning);
      expect(a.body, contains('FTR'));
      expect(a.body, contains('مفقود'));
      expect(a.body, contains('مكرر'));
    });
  });

  group('النسخة الاحتياطية', () {
    test('المستحقة تحذير بنصها، وغير المستحقة بلا تنبيه', () {
      final r1 = AlertCenterEngine.build(
        docs: const [],
        backupDue: true,
        backupDueText: 'اليوم',
        now: now,
      );
      final a = r1.alerts.singleWhere((x) => x.id == 'backup_due');
      expect(a.severity, AlertSeverity.warning);
      expect(a.body, contains('اليوم'));
      expect(a.body, contains('الإعدادات'));
      final r2 = AlertCenterEngine.build(
        docs: const [],
        backupDue: false,
        now: now,
      );
      expect(r2.alerts.any((x) => x.id == 'backup_due'), isFalse);
    });
  });

  group('عروض الأسعار والعملاء الغائبون', () {
    test('عرض تجاوز سبعة أيام معلومة — والأحدث يُستبعد', () {
      final docs = [
        _invoice(
          number: 'QTN-0007',
          date: now.subtract(_day * 8),
          type: DocType.quotation,
        ),
        _invoice(
          number: 'QTN-0009',
          date: now.subtract(_day * 3),
          type: DocType.quotation,
        ),
      ];
      final r = AlertCenterEngine.build(docs: docs, now: now);
      final a = r.alerts.singleWhere((x) => x.id == 'quotes_followup');
      expect(a.severity, AlertSeverity.info);
      expect(a.count, 1);
      expect(a.body, contains('QTN-0007'));
      expect(a.body, isNot(contains('QTN-0009')));
    });

    test('عميل توقف عن الشراء يظهر — والنشط لا يظهر', () {
      final docs = [
        _invoice(
          number: 'FTR-0001',
          date: now.subtract(_day * 60),
          client: 'نادر',
        ),
        _invoice(
          number: 'FTR-0002',
          date: now.subtract(_day * 90),
          client: 'نادر',
        ),
        _invoice(
          number: 'FTR-0003',
          date: now.subtract(_day * 5),
          client: 'نشيط',
        ),
      ];
      final r = AlertCenterEngine.build(docs: docs, now: now);
      final a = r.alerts.singleWhere((x) => x.id == 'dormant_customers');
      expect(a.severity, AlertSeverity.info);
      expect(a.body, contains('نادر'));
      expect(a.body, isNot(contains('نشيط')));
    });
  });

  group('الترتيب والعدّادات والتقرير الفارغ', () {
    test('الخطورة أولاً ثم الأولوية، والمعرفات فريدة، والأعلى أولاً', () {
      final docs = [
        _invoice(number: 'FTR-0001', date: now.subtract(_day * 120)),
        _invoice(
          number: 'FTR-0002',
          date: now.subtract(_day * 90),
          client: 'نادر',
        ),
        _invoice(
          number: 'FTR-0003',
          date: now.subtract(_day * 90),
          client: 'نادر',
        ),
        _invoice(number: 'FTR-0004', date: now.subtract(_day * 15)),
        _invoice(
          number: 'FTR-0005',
          date: now.subtract(_day * 8),
          type: DocType.quotation,
        ),
        _invoice(
          number: 'FTR-0006',
          date: now.subtract(_day * 60),
          client: 'قديم',
        ),
      ];
      final health = HealthReport(
        issues: [
          HealthIssue(
            check: HealthCheck.overpaidDocs,
            level: HealthLevel.error,
            message: 'خطأ',
          ),
        ],
        checkedDocs: 6,
      );
      final r = AlertCenterEngine.build(
        docs: docs,
        stock: [_stock('أرز', 5)],
        health: health,
        backupDue: true,
        now: now,
      );
      final severities = r.alerts.map((x) => x.severity.index).toList();
      expect(severities, orderedEquals(severities.toList()..sort()));
      expect(r.criticalCount, greaterThanOrEqualTo(2));
      expect(r.warningCount, greaterThanOrEqualTo(2));
      expect(r.infoCount, greaterThanOrEqualTo(1));
      expect(r.alerts.map((x) => x.id).toSet().length, r.alerts.length);
      expect(r.top!.id, 'overdue_debts');
    });

    test('بلا مدخلات — تقرير فارغ بعدّادات صفرية', () {
      final r = AlertCenterEngine.build(docs: const [], now: now);
      expect(r.isEmpty, isTrue);
      expect(r.criticalCount, 0);
      expect(r.warningCount, 0);
      expect(r.infoCount, 0);
      expect(r.top, isNull);
    });
  });
}
