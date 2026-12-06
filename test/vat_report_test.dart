/// اختبارات: محرك تقرير ضريبة القيمة المضافة وتصديره CSV (البند 11).
library;

import 'package:fatoora/intelligence/period_engine.dart';
import 'package:fatoora/intelligence/vat_report_engine.dart';
import 'package:fatoora/inventory/inventory_models.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/services/vat_report_export_service.dart';
import 'package:flutter_test/flutter_test.dart';

InvoiceDoc _inv({
  required String number,
  required String date,
  required String client,
  required double net,
  double vat = 15,
  DocType type = DocType.invoice,
  String currency = 'SAR',
}) {
  return InvoiceDoc(
    docNumber: number,
    docType: type,
    dateIso: date,
    clientName: client,
    currency: currency,
    vatRate: vat,
    items: [InvoiceItem(id: 'i', type: 'صنف', quantity: 1, unitPrice: net)],
  );
}

PurchaseDoc _purchase({
  required String date,
  required double subtotal,
  double vat = 15,
}) {
  return PurchaseDoc(
    supplierName: 'مورد',
    dateIso: date,
    currency: 'SAR',
    vatRate: vat,
    lines: [PurchaseLine(itemName: 'صنف', quantity: 1, unitCost: subtotal)],
  );
}

void main() {
  final now = DateTime(2026, 12, 15, 10);

  group('VatReportEngine', () {
    test('مبيعات ومشتريات بنفس العملة: المستحق = المخرجات - المدخلات', () {
      final report = VatReportEngine.build(
        invoices: [
          _inv(
            number: 'FTR-1',
            date: '2026-12-01T09:00:00.000',
            client: 'ع',
            net: 1000,
          ),
        ],
        purchases: [_purchase(date: '2026-12-02T09:00:00.000', subtotal: 600)],
        range: PeriodRange.thisMonth,
        now: now,
      );
      expect(report.rows, hasLength(1));
      final r = report.rows.single;
      expect(r.currency, 'SAR');
      expect(r.salesNet, 1000);
      expect(r.outputVat, closeTo(150, 0.001));
      expect(r.purchasesNet, 600);
      expect(r.inputVat, closeTo(90, 0.001));
      expect(r.payable, closeTo(60, 0.001));
    });

    test('الإشعار الدائن يقلل ضريبة المخرجات', () {
      final report = VatReportEngine.build(
        invoices: [
          _inv(
            number: 'FTR-2',
            date: '2026-12-03T09:00:00.000',
            client: 'ع',
            net: 1000,
          ),
          _inv(
            number: 'CRN-1',
            date: '2026-12-04T09:00:00.000',
            client: 'ع',
            net: 200,
            type: DocType.creditNote,
          ),
        ],
        purchases: [],
        range: PeriodRange.thisMonth,
        now: now,
      );
      final r = report.rows.single;
      // مبيعات صافية = 1000 - 200 = 800، ضريبة = 120.
      expect(r.salesNet, closeTo(800, 0.001));
      expect(r.outputVat, closeTo(120, 0.001));
    });

    test('الإشعار المدين يزيد ضريبة المخرجات', () {
      final report = VatReportEngine.build(
        invoices: [
          _inv(
            number: 'FTR-3',
            date: '2026-12-03T09:00:00.000',
            client: 'ع',
            net: 500,
          ),
          _inv(
            number: 'DBN-1',
            date: '2026-12-05T09:00:00.000',
            client: 'ع',
            net: 100,
            type: DocType.debitNote,
          ),
        ],
        purchases: [],
        range: PeriodRange.thisMonth,
        now: now,
      );
      expect(report.rows.single.outputVat, closeTo(90, 0.001));
    });

    test('المستندات خارج الفترة تُستبعد', () {
      final report = VatReportEngine.build(
        invoices: [
          _inv(
            number: 'FTR-4',
            date: '2026-11-01T09:00:00.000',
            client: 'ع',
            net: 1000,
          ),
        ],
        purchases: [],
        range: PeriodRange.thisMonth,
        now: now,
      );
      expect(report.rows, isEmpty);
      expect(report.isEmpty, isTrue);
    });

    test('الفاتورة الملغاة تُستبعد', () {
      final inv = _inv(
        number: 'FTR-5',
        date: '2026-12-01T09:00:00.000',
        client: 'ع',
        net: 1000,
      );
      inv.docStatus = DocStatus.cancelled;
      final report = VatReportEngine.build(
        invoices: [inv],
        purchases: [],
        range: PeriodRange.thisMonth,
        now: now,
      );
      expect(report.rows, isEmpty);
    });

    test('المسودة تُستبعد', () {
      final inv = _inv(
        number: 'FTR-6',
        date: '2026-12-01T09:00:00.000',
        client: 'ع',
        net: 1000,
      );
      inv.isDraft = true;
      final report = VatReportEngine.build(
        invoices: [inv],
        purchases: [],
        range: PeriodRange.thisMonth,
        now: now,
      );
      expect(report.rows, isEmpty);
    });

    test('عملات متعددة تُقسَّم لصفوف منفصلة', () {
      final report = VatReportEngine.build(
        invoices: [
          _inv(
            number: 'FTR-7',
            date: '2026-12-01T09:00:00.000',
            client: 'ع',
            net: 1000,
            currency: 'SAR',
          ),
          _inv(
            number: 'FTR-8',
            date: '2026-12-02T09:00:00.000',
            client: 'ع',
            net: 500,
            currency: 'USD',
          ),
        ],
        purchases: [],
        range: PeriodRange.thisMonth,
        now: now,
      );
      expect(report.currencies, containsAll(['SAR', 'USD']));
      expect(report.rows, hasLength(2));
    });

    test('ضريبة صفر (بدون ضريبة) تُحتسب صفراً', () {
      final report = VatReportEngine.build(
        invoices: [
          _inv(
            number: 'FTR-9',
            date: '2026-12-01T09:00:00.000',
            client: 'ع',
            net: 1000,
            vat: 0,
          ),
        ],
        purchases: [],
        range: PeriodRange.thisMonth,
        now: now,
      );
      expect(report.rows.single.outputVat, 0);
      expect(report.rows.single.payable, 0);
    });
  });

  group('buildVatReportCsv', () {
    test('يحتوي ترويسة وسطور العملة والمجاميع', () {
      final report = VatReportEngine.build(
        invoices: [
          _inv(
            number: 'FTR-10',
            date: '2026-12-01T09:00:00.000',
            client: 'ع',
            net: 1000,
          ),
        ],
        purchases: [_purchase(date: '2026-12-02T09:00:00.000', subtotal: 600)],
        range: PeriodRange.thisMonth,
        now: now,
      );
      final csv = buildVatReportCsv(report);
      expect(csv, contains('تقرير ضريبة القيمة المضافة'));
      expect(
        csv,
        contains(
          'العملة,صافي المبيعات,ضريبة المخرجات,صافي المشتريات,ضريبة المدخلات,الصافي المستحق',
        ),
      );
      expect(csv, contains('SAR,1000,150,600,90,60'));
      expect(csv, contains('الإجمالي ضريبة المخرجات,150'));
      expect(csv, contains('الإجمالي ضريبة المدخلات,90'));
      expect(csv, contains('الصافي المستحق,60'));
    });

    test('تقرير فارغ يبقى صالحاً', () {
      final report = VatReportEngine.build(
        invoices: const [],
        purchases: const [],
        range: PeriodRange.thisMonth,
        now: now,
      );
      final csv = buildVatReportCsv(report);
      expect(csv, contains('العملة,صافي المبيعات'));
      expect(csv, contains('الإجمالي ضريبة المخرجات,0'));
    });
  });
}
