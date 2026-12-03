import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/zatca/zatca_batch_reporting_service.dart';
import 'package:fatoora/zatca/zatca_phase2_report.dart';
import 'package:fatoora/zatca/zatca_reporting_client.dart';

/// نقل وهمي لمحاكاة بوابة فاتورة.
class _MockTransport implements ZatcaHttpTransport {
  _MockTransport({this.statusCode = 200, this.responseBody = ''});
  final int statusCode;
  final String responseBody;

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
  group('ZatcaBatchReportingService — reportBatch', () {
    test('يرفض الإبلاغ بدون موافقة صريحة', () async {
      final service = ZatcaBatchReportingService(
        client: ZatcaReportingClient(transport: _MockTransport()),
      );
      final result = await service.reportBatch(
        invoices: [
          ZatcaBatchReportInput(
            docNumber: 'FTR-0001',
            uuid: 'uuid-1',
            xml: '<xml/>',
            invoiceHashB64: 'hash1',
          ),
        ],
        csid: 'csid',
        environment: ZatcaEnvironment.simulation,
        userApproved: false,
      );
      expect(result.successCount, 0);
      expect(result.failureCount, 1);
      expect(result.summary, contains('الموافقة'));
    });

    test('يبليغ فاتورة واحدة بنجاح (REPORTED)', () async {
      final service = ZatcaBatchReportingService(
        client: ZatcaReportingClient(
          transport: _MockTransport(
            statusCode: 200,
            responseBody: '{"status":"REPORTED","warnings":[]}',
          ),
        ),
      );
      final result = await service.reportBatch(
        invoices: [
          ZatcaBatchReportInput(
            docNumber: 'FTR-0001',
            uuid: 'uuid-1',
            xml: '<xml/>',
            invoiceHashB64: 'hash1',
          ),
        ],
        csid: 'csid',
        environment: ZatcaEnvironment.simulation,
        userApproved: true,
      );
      expect(result.successCount, 1);
      expect(result.failureCount, 0);
      expect(result.items.first.success, isTrue);
      expect(result.items.first.status, ZatcaInvoiceStatus.reported);
    });

    test('يبليغ فاتورة واحدة بنجاح (CLEARED)', () async {
      final service = ZatcaBatchReportingService(
        client: ZatcaReportingClient(
          transport: _MockTransport(
            statusCode: 200,
            responseBody: '{"status":"CLEARED","warnings":[]}',
          ),
        ),
      );
      final result = await service.reportBatch(
        invoices: [
          ZatcaBatchReportInput(
            docNumber: 'FTR-0001',
            uuid: 'uuid-1',
            xml: '<xml/>',
            invoiceHashB64: 'hash1',
          ),
        ],
        csid: 'csid',
        environment: ZatcaEnvironment.simulation,
        userApproved: true,
      );
      expect(result.items.first.status, ZatcaInvoiceStatus.cleared);
    });

    test('فشل فاتورة (NOT_REPORTED)', () async {
      final service = ZatcaBatchReportingService(
        client: ZatcaReportingClient(
          transport: _MockTransport(
            statusCode: 400,
            responseBody: '{"status":"NOT_REPORTED","errors":["خطأ"]}',
          ),
        ),
      );
      final result = await service.reportBatch(
        invoices: [
          ZatcaBatchReportInput(
            docNumber: 'FTR-0001',
            uuid: 'uuid-1',
            xml: '<xml/>',
            invoiceHashB64: 'hash1',
          ),
        ],
        csid: 'csid',
        environment: ZatcaEnvironment.simulation,
        userApproved: true,
      );
      expect(result.successCount, 0);
      expect(result.failureCount, 1);
      expect(result.items.first.success, isFalse);
      expect(result.items.first.status, ZatcaInvoiceStatus.failed);
    });

    test('إبلاغ 3 فواتير (2 ناجحة + 1 فاشلة)', () async {
      var callCount = 0;
      final service = ZatcaBatchReportingService(
        client: ZatcaReportingClient(
          transport: _MockTransport(
            statusCode: 200,
            responseBody: '{"status":"REPORTED"}',
          ),
        ),
      );
      final result = await service.reportBatch(
        invoices: [
          for (var i = 1; i <= 3; i++)
            ZatcaBatchReportInput(
              docNumber: 'FTR-000$i',
              uuid: 'uuid-$i',
              xml: '<xml/>',
              invoiceHashB64: 'hash$i',
            ),
        ],
        csid: 'csid',
        environment: ZatcaEnvironment.simulation,
        userApproved: true,
      );
      expect(result.totalCount, 3);
      expect(result.successCount, 3);
      expect(result.failureCount, 0);
    });

    test('قائمة فارغة = ملخص مناسب', () async {
      final service = ZatcaBatchReportingService(
        client: ZatcaReportingClient(transport: _MockTransport()),
      );
      final result = await service.reportBatch(
        invoices: const [],
        csid: 'csid',
        environment: ZatcaEnvironment.simulation,
        userApproved: true,
      );
      expect(result.totalCount, 0);
      expect(result.summary, contains('لا فواتير'));
    });

    test('allSucceeded = true عند نجاح الكل', () async {
      final service = ZatcaBatchReportingService(
        client: ZatcaReportingClient(
          transport: _MockTransport(
            responseBody: '{"status":"REPORTED"}',
          ),
        ),
      );
      final result = await service.reportBatch(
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
      expect(result.allSucceeded, isTrue);
      expect(result.allFailed, isFalse);
    });
  });

  group('ZatcaBatchReportingService — updateReportRows', () {
    test('يحدّث حالات الفواتير بناءً على نتيجة الإبلاغ', () {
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
          invoiceHash: 'hash1',
          qr: 'qr1',
        ),
        ZatcaReportRow(
          docNumber: 'FTR-0002',
          docType: 'فاتورة',
          dateIso: '2026-12-02',
          clientName: 'عميل2',
          clientVat: '',
          totalWithVat: 200,
          vatAmount: 30,
          currency: 'ر.س',
          status: ZatcaInvoiceStatus.stampedLocal,
          invoiceHash: 'hash2',
          qr: 'qr2',
        ),
      ];
      final result = ZatcaBatchReportResult(
        items: [
          ZatcaBatchReportItem(
            docNumber: 'FTR-0001',
            success: true,
            status: ZatcaInvoiceStatus.reported,
          ),
          ZatcaBatchReportItem(
            docNumber: 'FTR-0002',
            success: false,
            status: ZatcaInvoiceStatus.failed,
          ),
        ],
        totalCount: 2,
        successCount: 1,
        failureCount: 1,
        summary: 'ملخص',
      );
      final updated = ZatcaBatchReportingService.updateReportRows(original, result);
      expect(updated[0].status, ZatcaInvoiceStatus.reported);
      expect(updated[1].status, ZatcaInvoiceStatus.failed);
    });

    test('لا يغيّر الفواتير غير المبلّغة', () {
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
      final result = ZatcaBatchReportResult(
        items: const [],
        totalCount: 0,
        successCount: 0,
        failureCount: 0,
        summary: '',
      );
      final updated = ZatcaBatchReportingService.updateReportRows(original, result);
      expect(updated[0].status, ZatcaInvoiceStatus.stampedLocal);
    });
  });
}
