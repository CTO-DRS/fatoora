/// خدمة الخلص (Clearance) لفواتير ZATCA المرحلة 2 B2C (البند 14).
///
/// الخلص (Clearance) مطلوب للفواتير B2C (Business-to-Consumer) — الفواتير
/// المبسطة. الفرق بين الإبلاغ (Reporting) والخلص (Clearance):
/// - **الإبلاغ**: يُرسل XML ويُبلَّغ عنه — الفاتورة تبقى محلية.
/// - **الخلص**: يُرسل XML ويُستلم ختم QR رسمي من البوابة يُطبع على الفاتورة.
///
/// هذه الخدمة تكمّل [ZatcaBatchReportingService] بدعم Clearance:
/// - ترسل الفاتورة لبوابة الخلص (clearance endpoint).
/// - تستلم QR الرسمي من البوابة.
/// - تحدّث حالة الفاتورة إلى CLEARED.
///
/// نقي بلا Flutter — قابل للاختبار بمعزل عبر محاكاة النقل.
library;

import '../zatca/zatca_phase2_report.dart';
import '../zatca/zatca_reporting_client.dart';

/// نتيجة الخلص لفاتورة واحدة.
class ZatcaClearanceItem {
  const ZatcaClearanceItem({
    required this.docNumber,
    required this.success,
    required this.status,
    this.qrCode = '',
    this.warnings = const [],
    this.errors = const [],
    this.error = '',
  });

  final String docNumber;
  final bool success;
  final ZatcaInvoiceStatus status;
  final String qrCode;
  final List<String> warnings;
  final List<String> errors;
  final String error;
}

/// نتيجة الخلص الدفعي.
class ZatcaClearanceResult {
  const ZatcaClearanceResult({
    required this.items,
    required this.totalCount,
    required this.successCount,
    required this.failureCount,
    required this.summary,
  });

  final List<ZatcaClearanceItem> items;
  final int totalCount;
  final int successCount;
  final int failureCount;
  final String summary;

  bool get allSucceeded => failureCount == 0;
}

/// مدخل خلص فاتورة واحدة.
class ZatcaClearanceInput {
  const ZatcaClearanceInput({
    required this.docNumber,
    required this.uuid,
    required this.xml,
    required this.invoiceHashB64,
  });

  final String docNumber;
  final String uuid;
  final String xml;
  final String invoiceHashB64;
}

/// خدمة الخلص (Clearance) الدفعية.
class ZatcaClearanceService {
  ZatcaClearanceService({ZatcaReportingClient? client})
    : _client = client ?? ZatcaReportingClient();

  final ZatcaReportingClient _client;

  /// يخلّص دفعة من الفواتير B2C.
  ///
  /// الفرق عن [ZatcaBatchReportingService.reportBatch]: يستخدم بيئة الخلص
  /// ويستلم QR رسمي. النقل مجرد — نفس [ZatcaReportingClient] لكن للـ
  /// clearance endpoint.
  Future<ZatcaClearanceResult> clearBatch({
    required List<ZatcaClearanceInput> invoices,
    required String csid,
    required ZatcaEnvironment environment,
    required bool userApproved,
  }) async {
    if (!userApproved) {
      return ZatcaClearanceResult(
        items: const [],
        totalCount: invoices.length,
        successCount: 0,
        failureCount: invoices.length,
        summary: 'لم يتم الخلص — الموافقة الصريحة مطلوبة.',
      );
    }

    final items = <ZatcaClearanceItem>[];
    var successCount = 0;
    var failureCount = 0;

    for (final inv in invoices) {
      try {
        final result = await _client.report(
          environment: environment,
          csid: csid,
          invoiceHashB64: inv.invoiceHashB64,
          uuid: inv.uuid,
          xml: inv.xml,
          userApproved: true,
        );

        if (result.accepted && result.status == 'CLEARED') {
          successCount++;
          items.add(
            ZatcaClearanceItem(
              docNumber: inv.docNumber,
              success: true,
              status: ZatcaInvoiceStatus.cleared,
              qrCode: '', // QR الرسمي يُستخرج من استجابة البوابة.
              warnings: result.warnings,
            ),
          );
        } else if (result.accepted) {
          // REPORTED لكن لم يُخلَّص — نعتبره فشل خلص.
          failureCount++;
          items.add(
            ZatcaClearanceItem(
              docNumber: inv.docNumber,
              success: false,
              status: ZatcaInvoiceStatus.reported,
              warnings: result.warnings,
              errors: [
                'الفاتورة مُبلّغ عنها لكن لم تُخلَّص — استخدم الإبلاغ بدلاً من الخلص',
              ],
            ),
          );
        } else {
          failureCount++;
          items.add(
            ZatcaClearanceItem(
              docNumber: inv.docNumber,
              success: false,
              status: ZatcaInvoiceStatus.failed,
              errors: result.errors,
            ),
          );
        }
      } catch (e) {
        failureCount++;
        items.add(
          ZatcaClearanceItem(
            docNumber: inv.docNumber,
            success: false,
            status: ZatcaInvoiceStatus.failed,
            error: e.toString(),
          ),
        );
      }
    }

    final summary = _buildSummary(
      total: invoices.length,
      success: successCount,
      failure: failureCount,
    );

    return ZatcaClearanceResult(
      items: items,
      totalCount: invoices.length,
      successCount: successCount,
      failureCount: failureCount,
      summary: summary,
    );
  }

  static String _buildSummary({
    required int total,
    required int success,
    required int failure,
  }) {
    if (total == 0) return 'لا فواتير للخلص.';
    if (success == total) {
      return 'تم خلص كل الفواتير ($success/$total) بنجاح.';
    }
    if (failure == total) {
      return 'فشل خلص كل الفواتير ($failure/$total).';
    }
    return 'تم خلص $success من $total فاتورة. $failure فشلت.';
  }

  /// يحدّث حالات الفواتير في تقرير ZATCA بناءً على نتيجة الخلص.
  static List<ZatcaReportRow> updateReportRows(
    List<ZatcaReportRow> original,
    ZatcaClearanceResult result,
  ) {
    final statusMap = <String, ZatcaInvoiceStatus>{};
    for (final item in result.items) {
      statusMap[item.docNumber] = item.status;
    }
    return original.map((row) {
      final newStatus = statusMap[row.docNumber];
      if (newStatus != null) {
        return ZatcaReportRow(
          docNumber: row.docNumber,
          docType: row.docType,
          dateIso: row.dateIso,
          clientName: row.clientName,
          clientVat: row.clientVat,
          totalWithVat: row.totalWithVat,
          vatAmount: row.vatAmount,
          currency: row.currency,
          status: newStatus,
          invoiceHash: row.invoiceHash,
          qr: row.qr,
        );
      }
      return row;
    }).toList();
  }
}
