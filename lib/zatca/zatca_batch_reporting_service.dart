/// خدمة الإبلاغ الدفعي لـ ZATCA مرحلة 2 (البند 14 — إبلاغ فعلي بـ CSID).
///
/// تبلّغ دفعة من الفواتير المختومة إلى بوابة فاتورة عبر [ZatcaReportingClient]
/// وتحدّث حالاتها في [ZatcaPhase2Report]. تتطلب CSID صالح من البوابة.
///
/// قواعد صارمة (مثل ZatcaReportingClient):
/// - لا تبدأ أي طلب دون موافقة صريحة ([userApproved]).
/// - CSID يُمرَّر كمعامل ولا يُخزَّن هنا.
/// - كل فاتورة تُبلَّغ على حدة — فشل واحدة لا يوقف البقية.
/// - النتيجة ملخص عربي قابل للعرض.
///
/// نقي بلا Flutter — قابل للاختبار بمعزل عبر محاكاة النقل.
library;

import '../zatca/zatca_phase2_report.dart';
import '../zatca/zatca_reporting_client.dart';

/// نتيجة إبلاغ فاتورة واحدة.
class ZatcaBatchReportItem {
  const ZatcaBatchReportItem({
    required this.docNumber,
    required this.success,
    required this.status,
    this.warnings = const [],
    this.errors = const [],
    this.error = '',
  });

  final String docNumber;
  final bool success;
  final ZatcaInvoiceStatus status;
  final List<String> warnings;
  final List<String> errors;
  final String error;

  bool get hasError => error.isNotEmpty || errors.isNotEmpty;
}

/// نتيجة الإبلاغ الدفعي.
class ZatcaBatchReportResult {
  const ZatcaBatchReportResult({
    required this.items,
    required this.totalCount,
    required this.successCount,
    required this.failureCount,
    required this.summary,
  });

  final List<ZatcaBatchReportItem> items;
  final int totalCount;
  final int successCount;
  final int failureCount;
  final String summary;

  bool get allSucceeded => failureCount == 0;
  bool get allFailed => successCount == 0;
}

/// خدمة الإبلاغ الدفعي.
class ZatcaBatchReportingService {
  ZatcaBatchReportingService({ZatcaReportingClient? client})
    : _client = client ?? ZatcaReportingClient();

  final ZatcaReportingClient _client;

  /// يبلّغ دفعة من الفواتير.
  ///
  /// [invoices] قائمة (docNumber, uuid, xml, invoiceHashB64) لكل فاتورة.
  /// [csid] رمز CSID من البوابة. [environment] بيئة البوابة.
  /// [userApproved] إلزامي — لا إبلاغ بدونه.
  Future<ZatcaBatchReportResult> reportBatch({
    required List<ZatcaBatchReportInput> invoices,
    required String csid,
    required ZatcaEnvironment environment,
    required bool userApproved,
  }) async {
    if (!userApproved) {
      return ZatcaBatchReportResult(
        items: const [],
        totalCount: invoices.length,
        successCount: 0,
        failureCount: invoices.length,
        summary: 'لم يتم الإبلاغ — الموافقة الصريحة مطلوبة.',
      );
    }

    final items = <ZatcaBatchReportItem>[];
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

        if (result.accepted) {
          successCount++;
          items.add(
            ZatcaBatchReportItem(
              docNumber: inv.docNumber,
              success: true,
              status: result.status == 'CLEARED'
                  ? ZatcaInvoiceStatus.cleared
                  : ZatcaInvoiceStatus.reported,
              warnings: result.warnings,
            ),
          );
        } else {
          failureCount++;
          items.add(
            ZatcaBatchReportItem(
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
          ZatcaBatchReportItem(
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

    return ZatcaBatchReportResult(
      items: items,
      totalCount: invoices.length,
      successCount: successCount,
      failureCount: failureCount,
      summary: summary,
    );
  }

  /// يبني ملخصاً عربياً.
  static String _buildSummary({
    required int total,
    required int success,
    required int failure,
  }) {
    if (total == 0) return 'لا فواتير للإبلاغ.';
    if (success == total) {
      return 'تم الإبلاغ عن كل الفواتير ($success/$total) بنجاح.';
    }
    if (failure == total) {
      return 'فشل الإبلاغ عن كل الفواتير ($failure/$failure).';
    }
    return 'تم الإبلاغ عن $success من $total فاتورة. $failure فشلت.';
  }

  /// يحدّث حالات الفواتير في تقرير ZATCA بناءً على نتيجة الإبلاغ.
  static List<ZatcaReportRow> updateReportRows(
    List<ZatcaReportRow> original,
    ZatcaBatchReportResult result,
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

/// مدخل إبلاغ فاتورة واحدة.
class ZatcaBatchReportInput {
  const ZatcaBatchReportInput({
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
