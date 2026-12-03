import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/zatca/zatca_clearance_service.dart';
import 'package:fatoora/zatca/zatca_phase2_report.dart';
import 'package:fatoora/zatca/zatca_reporting_client.dart';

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
  group('ZatcaClearanceService — clearBatch', () {
    test('يرفض الخلص بدون موافقة صريحة', () async {
      final service = ZatcaClearanceService(
        client: ZatcaReportingClient(transport: _MockTransport()),
      );
      final result = await service.clearBatch(
        invoices: [
          ZatcaClearanceInput(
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

    test('يخلّص فاتورة بنجاح (CLEARED)', () async {
      final service = ZatcaClearanceService(
        client: ZatcaReportingClient(
          transport: _MockTransport(
            statusCode: 200,
            responseBody: '{"status":"CLEARED","warnings":[]}',
          ),
        ),
      );
      final result = await service.clearBatch(
        invoices: [
          ZatcaClearanceInput(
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
      expect(result.items.first.status, ZatcaInvoiceStatus.cleared);
    });

    test('فشل عند REPORTED (ليس CLEARED)', () async {
      final service = ZatcaClearanceService(
        client: ZatcaReportingClient(
          transport: _MockTransport(
            statusCode: 200,
            responseBody: '{"status":"REPORTED","warnings":[]}',
          ),
        ),
      );
      final result = await service.clearBatch(
        invoices: [
          ZatcaClearanceInput(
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
      expect(result.items.first.status, ZatcaInvoiceStatus.reported);
      expect(result.items.first.errors, isNotEmpty);
    });

    test('فشل عند NOT_REPORTED', () async {
      final service = ZatcaClearanceService(
        client: ZatcaReportingClient(
          transport: _MockTransport(
            statusCode: 400,
            responseBody: '{"status":"NOT_REPORTED","errors":["خطأ"]}',
          ),
        ),
      );
      final result = await service.clearBatch(
        invoices: [
          ZatcaClearanceInput(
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
      expect(result.failureCount, 1);
      expect(result.items.first.status, ZatcaInvoiceStatus.failed);
    });

    test('خلص 3 فواتير', () async {
      final service = ZatcaClearanceService(
        client: ZatcaReportingClient(
          transport: _MockTransport(
            responseBody: '{"status":"CLEARED"}',
          ),
        ),
      );
      final result = await service.clearBatch(
        invoices: [
          for (var i = 1; i <= 3; i++)
            ZatcaClearanceInput(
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
      expect(result.allSucceeded, isTrue);
    });

    test('قائمة فارغة', () async {
      final service = ZatcaClearanceService(
        client: ZatcaReportingClient(transport: _MockTransport()),
      );
      final result = await service.clearBatch(
        invoices: const [],
        csid: 'csid',
        environment: ZatcaEnvironment.simulation,
        userApproved: true,
      );
      expect(result.totalCount, 0);
      expect(result.summary, contains('لا فواتير'));
    });
  });

  group('ZatcaClearanceService — updateReportRows', () {
    test('يحدّث الحالات بناءً على نتيجة الخلص', () {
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
      final result = ZatcaClearanceResult(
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
        summary: 'ملخص',
      );
      final updated = ZatcaClearanceService.updateReportRows(original, result);
      expect(updated[0].status, ZatcaInvoiceStatus.cleared);
    });

    test('لا يغيّر الفواتير غير المخلّصة', () {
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
      final result = ZatcaClearanceResult(
        items: const [],
        totalCount: 0,
        successCount: 0,
        failureCount: 0,
        summary: '',
      );
      final updated = ZatcaClearanceService.updateReportRows(original, result);
      expect(updated[0].status, ZatcaInvoiceStatus.stampedLocal);
    });
  });
}
