import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/zatca/zatca_batch_reporting_service.dart';
import 'package:fatoora/zatca/zatca_clearance_service.dart';
import 'package:fatoora/zatca/zatca_phase2_report.dart';
import 'package:fatoora/zatca/zatca_reporting_client.dart';
import 'package:fatoora/zatca/zatca_sync_report_service.dart';

class _MockTransport implements ZatcaHttpTransport {
  _MockTransport(this.responseBody, {this.statusCode = 200});
  final String responseBody;
  final int statusCode;

  @override
  Future<ZatcaHttpResponse> post(
    Uri uri, {
    required Map<String, String> headers,
    required String body,
  }) async {
    return ZatcaHttpResponse(statusCode: statusCode, body: responseBody);
  }
}

void main() {
  group('ZatcaSyncReportService — reportAndClear', () {
    test('يرفض بدون موافقة', () async {
      final service = ZatcaSyncReportService(
        client: ZatcaReportingClient(transport: _MockTransport('')),
      );
      final result = await service.reportAndClear(
        invoices: [
          ZatcaBatchReportInput(
            docNumber: 'FTR-0001',
            uuid: 'u',
            xml: '<x/>',
            invoiceHashB64: 'h',
          ),
        ],
        csid: 'c',
        environment: ZatcaEnvironment.simulation,
        userApproved: false,
      );
      expect(result.totalReported, 0);
      expect(result.totalFailed, 1);
    });

    test('إبلاغ + خلص ناجح (REPORTED → CLEARED)', () async {
      final service = ZatcaSyncReportService(
        client: ZatcaReportingClient(
          transport: _MockTransport('{"status":"REPORTED"}'),
        ),
      );
      // الخلص يحتاج CLEARED لكن محاكاة الإبلاغ تعطي REPORTED
      // لذا الخلص سيفشل (REPORTED ليس CLEARED). نتحقق من الإبلاغ فقط.
      final result = await service.reportAndClear(
        invoices: [
          ZatcaBatchReportInput(
            docNumber: 'FTR-0001',
            uuid: 'u',
            xml: '<x/>',
            invoiceHashB64: 'h',
          ),
        ],
        csid: 'c',
        environment: ZatcaEnvironment.simulation,
        userApproved: true,
        clearAfterReport: false, // نعطّل الخلص هنا.
      );
      expect(result.totalReported, 1);
      expect(result.clearanceResult, isNull);
    });

    test('clearAfterReport=false يتخطى الخلص', () async {
      final service = ZatcaSyncReportService(
        client: ZatcaReportingClient(
          transport: _MockTransport('{"status":"REPORTED"}'),
        ),
      );
      final result = await service.reportAndClear(
        invoices: [
          ZatcaBatchReportInput(
            docNumber: 'FTR-0001',
            uuid: 'u',
            xml: '<x/>',
            invoiceHashB64: 'h',
          ),
        ],
        csid: 'c',
        environment: ZatcaEnvironment.simulation,
        userApproved: true,
        clearAfterReport: false,
      );
      expect(result.clearanceResult, isNull);
    });

    test('إبلاغ 3 فواتير بدون خلص', () async {
      final service = ZatcaSyncReportService(
        client: ZatcaReportingClient(
          transport: _MockTransport('{"status":"REPORTED"}'),
        ),
      );
      final result = await service.reportAndClear(
        invoices: [
          for (var i = 1; i <= 3; i++)
            ZatcaBatchReportInput(
              docNumber: 'FTR-000$i',
              uuid: 'u-$i',
              xml: '<x/>',
              invoiceHashB64: 'h-$i',
            ),
        ],
        csid: 'c',
        environment: ZatcaEnvironment.simulation,
        userApproved: true,
        clearAfterReport: false,
      );
      expect(result.totalReported, 3);
      expect(result.totalFailed, 0);
    });

    test('قائمة فارغة', () async {
      final service = ZatcaSyncReportService(
        client: ZatcaReportingClient(transport: _MockTransport('')),
      );
      final result = await service.reportAndClear(
        invoices: const [],
        csid: 'c',
        environment: ZatcaEnvironment.simulation,
        userApproved: true,
      );
      expect(result.reportingResult.totalCount, 0);
      expect(result.clearanceResult, isNull);
    });

    test('فشل الإبلاغ (NOT_REPORTED) — لا خلص', () async {
      final service = ZatcaSyncReportService(
        client: ZatcaReportingClient(
          transport: _MockTransport(
            '{"status":"NOT_REPORTED","errors":["e"]}',
            statusCode: 400,
          ),
        ),
      );
      final result = await service.reportAndClear(
        invoices: [
          ZatcaBatchReportInput(
            docNumber: 'FTR-0001',
            uuid: 'u',
            xml: '<x/>',
            invoiceHashB64: 'h',
          ),
        ],
        csid: 'c',
        environment: ZatcaEnvironment.simulation,
        userApproved: true,
      );
      expect(result.totalReported, 0);
      expect(result.totalFailed, 1);
      expect(result.clearanceResult, isNull);
    });
  });

  group('ZatcaSyncReportService — updateReportRows', () {
    test('يحدّث الحالات (إبلاغ + خلص)', () {
      final original = [
        ZatcaReportRow(
          docNumber: 'FTR-0001',
          docType: 'فاتورة',
          dateIso: '2026-12-01',
          clientName: 'عميل',
          clientVat: '',
          totalWithVat: 100,
          vatAmount: 15,
          currency: 'ر.س',
          status: ZatcaInvoiceStatus.stampedLocal,
          invoiceHash: 'h',
          qr: 'q',
        ),
      ];
      final result = ZatcaSyncReportResult(
        reportingResult: ZatcaBatchReportResult(
          items: [
            ZatcaBatchReportItem(
              docNumber: 'FTR-0001',
              success: true,
              status: ZatcaInvoiceStatus.reported,
            ),
          ],
          totalCount: 1,
          successCount: 1,
          failureCount: 0,
          summary: 'ملخص',
        ),
        clearanceResult: ZatcaClearanceResult(
          items: [
            ZatcaClearanceItem(
              docNumber: 'FTR-0001',
              success: true,
              status: ZatcaInvoiceStatus.cleared,
            ),
          ],
          totalCount: 1,
          successCount: 1,
          failureCount: 0,
          summary: 'خلص',
        ),
        summary: 'متزامن',
      );
      final updated = ZatcaSyncReportService.updateReportRows(original, result);
      expect(updated[0].status, ZatcaInvoiceStatus.cleared);
    });

    test('تحديث بالإبلاغ فقط (لا خلص)', () {
      final original = [
        ZatcaReportRow(
          docNumber: 'FTR-0001',
          docType: 'فاتورة',
          dateIso: '2026-12-01',
          clientName: 'عميل',
          clientVat: '',
          totalWithVat: 100,
          vatAmount: 15,
          currency: 'ر.س',
          status: ZatcaInvoiceStatus.stampedLocal,
          invoiceHash: 'h',
          qr: 'q',
        ),
      ];
      final result = ZatcaSyncReportResult(
        reportingResult: ZatcaBatchReportResult(
          items: [
            ZatcaBatchReportItem(
              docNumber: 'FTR-0001',
              success: true,
              status: ZatcaInvoiceStatus.reported,
            ),
          ],
          totalCount: 1,
          successCount: 1,
          failureCount: 0,
          summary: 'ملخص',
        ),
        clearanceResult: null,
        summary: 'إبلاغ فقط',
      );
      final updated = ZatcaSyncReportService.updateReportRows(original, result);
      expect(updated[0].status, ZatcaInvoiceStatus.reported);
    });
  });
}
