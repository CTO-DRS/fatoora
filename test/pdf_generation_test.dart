import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:fatoora/intelligence/alert_center_engine.dart';
import 'package:fatoora/intelligence/intelligence_engine.dart';
import 'package:fatoora/intelligence/smart_report_engine.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/services/pdf_service.dart';
import 'package:fatoora/services/report_pdf_service.dart';
import 'package:fatoora/services/settings_provider.dart';
import 'package:fatoora/services/smart_report_pdf_service.dart';

/// اختبار توليد PDF: يتحقق من تحميل الخطوط العربية وتوليد ملف صالح
/// (متعدد الصفحات) مع ترويسة المؤسسة وصف السداد، ويكتب نسخة تجريبية
/// في مجلد النظام المؤقت. منذ 1.4 يشمل أيضاً تقرير الذكاء الأسبوعي.
void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  test('توليد PDF عربي متعدد الصفحات مع السداد وبيانات المؤسسة', () async {
    final doc = InvoiceDoc(
      docNumber: 'FTR-0001',
      docType: DocType.invoice,
      dateIso: '2026-11-26T10:30:00.000',
      clientName: 'مؤسسة النور للمواد الغذائية',
      currency: 'ر.س',
      notes: 'التسليم خلال ثلاثة أيام عمل. الدفع نقداً عند الاستلام.',
      paidAmount: 300.0,
      items: [
        for (var i = 0; i < 60; i++)
          InvoiceItem(
            id: 't$i',
            code: 'C-${100 + i}',
            reference: 'REF-${i + 1}',
            type: 'سكر ناعم كيس 50 كجم',
            quantity: 2.0 + (i % 4),
            unitPrice: 12.5 + i,
            notes: i % 5 == 0 ? 'صنف مميز' : '',
          ),
      ],
    );
    const org = OrgInfo(
      name: 'مؤسسة الريادة للتجارة',
      phone: '0501234567',
      address: 'الرياض - طريق الملك عبدالله',
    );
    final bytes = await PdfService.buildPdf(doc, org: org);
    expect(bytes.lengthInBytes, greaterThan(5000));
    final out = File('${Directory.systemTemp.path}/fatoora_sample_invoice.pdf');
    await out.writeAsBytes(bytes, flush: true);
    // ignore: avoid_print
    print('sample pdf written to: ${out.path}');
  });

  test('توليد تقرير الذكاء الأسبوعي PDF من بيانات تجريبية (1.4)', () async {
    final now = DateTime(2026, 11, 28);
    InvoiceItem item(String type, double qty, double price) => InvoiceItem(
      id: InvoiceItem.newId(),
      type: type,
      quantity: qty,
      unitPrice: price,
    );
    final docs = [
      for (var i = 1; i <= 6; i++)
        InvoiceDoc(
          docNumber: 'FTR-000$i',
          docType: DocType.invoice,
          dateIso: '2026-11-${10 + i}T12:00:00.000',
          clientName: i.isEven ? 'شركة الأمل' : 'مؤسسة النور',
          paidAmount: i.isEven ? 1000 : 0,
          items: [item('سكر 50كجم', 2, 500 + i * 10)],
        ),
      InvoiceDoc(
        docNumber: 'QTN-0001',
        docType: DocType.quotation,
        dateIso: '2026-11-20T12:00:00.000',
        clientName: 'شركة الرياض',
        items: [item('ضخ ماء', 4, 200)],
      ),
    ];
    final report = IntelligenceEngine.analyze(docs, now: now);
    const org = OrgInfo(name: 'مؤسسة الريادة للتجارة', phone: '0501234567');
    final bytes = await ReportPdfService.buildReport(report, org: org);
    expect(bytes.lengthInBytes, greaterThan(5000));
    expect(report.classification, isNotNull);
    expect(report.weekday, isNotNull);
    final out = File(
      '${Directory.systemTemp.path}/fatoora_intelligence_report.pdf',
    );
    await out.writeAsBytes(bytes, flush: true);
    // ignore: avoid_print
    print('intelligence report pdf written to: ${out.path}');
  });

  /// بيانات تجريبية مشتركة لاختبارات التقرير الذكي الشامل (v0.3.14) —
  /// نفس نمط بيانات تقرير الذكاء الأسبوعي أعلاه.
  List<InvoiceDoc> smartReportSampleDocs() {
    InvoiceItem item(String type, double qty, double price) => InvoiceItem(
      id: InvoiceItem.newId(),
      type: type,
      quantity: qty,
      unitPrice: price,
    );
    return [
      for (var i = 1; i <= 8; i++)
        InvoiceDoc(
          docNumber: 'FTR-100$i',
          docType: DocType.invoice,
          dateIso: '2026-11-${10 + i}T12:00:00.000',
          clientName: i.isEven ? 'شركة الأمل' : 'مؤسسة النور',
          paidAmount: i.isEven ? 800 : 0,
          items: [item('سكر 50كجم', 2 + (i % 3), 480 + i * 10)],
        ),
      InvoiceDoc(
        docNumber: 'INV-2001',
        docType: DocType.debitNote,
        dateIso: '2026-11-25T12:00:00.000',
        clientName: 'شركة الأمل',
        items: [item('أكياس تالفة مرتجعة', 3, 450)],
      ),
    ];
  }

  test('توليد التقرير الذكي الشامل PDF من بيانات تجريبية (v0.3.14)', () async {
    final now = DateTime(2026, 11, 28);
    final docs = smartReportSampleDocs();
    final intel = IntelligenceEngine.analyze(docs, now: now);
    final alerts = AlertCenterEngine.build(docs: docs, now: now);
    final smart = SmartReportEngine.build(
      docs: docs,
      kpis: intel.kpis,
      alerts: alerts,
      aging: intel.aging,
      forecast: intel.forecast,
      proactive: intel.proactive,
      topClients: intel.topClients,
      topItems: intel.topItems,
      now: now,
    );
    expect(smart.noData, isFalse);
    expect(smart.sections.length, greaterThan(0));
    // قسم واحد على الأقل بأسطر فعلية — لا تقرير فارغاً مصمتاً.
    expect(
      smart.sections.any((s) => !s.isEmpty),
      isTrue,
    );
    const org = OrgInfo(
      name: 'مؤسسة الريادة للتجارة',
      phone: '0501234567',
      address: 'الرياض - طريق الملك عبدالله',
    );
    final bytes = await SmartReportPdfService.buildReport(smart, org: org);
    expect(bytes.lengthInBytes, greaterThan(5000));
    // ختم PDF صالح (%PDF- في البداية).
    final head = String.fromCharCodes(bytes.sublist(0, 5));
    expect(head, '%PDF-');
    final out = File(
      '${Directory.systemTemp.path}/fatoora_smart_report.pdf',
    );
    await out.writeAsBytes(bytes, flush: true);
    // ignore: avoid_print
    print('smart report pdf written to: ${out.path}');
  });

  test('التقرير الذكي الشامل PDF بلا بيانات — حارس صريح لا انهيار', () async {
    final now = DateTime(2026, 11, 28);
    final intel = IntelligenceEngine.analyze(const [], now: now);
    final alerts = AlertCenterEngine.build(docs: const [], now: now);
    final smart = SmartReportEngine.build(
      docs: const [],
      kpis: intel.kpis,
      alerts: alerts,
      aging: intel.aging,
      forecast: intel.forecast,
      proactive: intel.proactive,
      now: now,
    );
    expect(smart.noData, isTrue);
    final bytes = await SmartReportPdfService.buildReport(smart);
    // حارس «لا بيانات» يبني صفحة واحدة صالحة — أقل من التقرير الكامل
    // لكنها ملف PDF سليم من غير انهيار ولا إيجابية زائفة.
    expect(bytes.lengthInBytes, greaterThan(1000));
    final head = String.fromCharCodes(bytes.sublist(0, 5));
    expect(head, '%PDF-');
  });
}
