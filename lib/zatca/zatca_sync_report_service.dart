/// خدمة الإبلاغ والخلص المتزامن لـ ZATCA (البند 14).
///
/// تجمع الإبلاغ (Reporting) ثم الخلص (Clearance) في تدفق واحد:
/// 1. تُبلَّغ كل الفواتير المختومة محلياً → تُحدّث حالاتها.
/// 2. تُخلَّص الفواتير المبلّغة بنجاح → تُحدّث حالاتها إلى CLEARED.
///
/// هذا يوفر تدفقاً واحداً للمستخدم بدلاً من خطوتين منفصلتين.
///
/// نقي بلا Flutter — قابل للاختبار بمعزل.
library;

import '../zatca/zatca_batch_reporting_service.dart';
import '../zatca/zatca_clearance_service.dart';
import '../zatca/zatca_phase2_report.dart';
import '../zatca/zatca_reporting_client.dart';

/// نتيجة التدفق المتزامن (إبلاغ + خلص).
class ZatcaSyncReportResult {
  const ZatcaSyncReportResult({
    required this.reportingResult,
    required this.clearanceResult,
    required this.summary,
  });

  /// نتيجة الإبلاغ.
  final ZatcaBatchReportResult reportingResult;

  /// نتيجة الخلص (null لو لم يُخلَّص).
  final ZatcaClearanceResult? clearanceResult;

  /// ملخص عربي.
  final String summary;

  /// إجمالي النجاح (مبلّغة + مبلّغة فقط).
  int get totalReported => reportingResult.successCount;
  int get totalCleared => clearanceResult?.successCount ?? 0;
  int get totalFailed =>
      reportingResult.failureCount + (clearanceResult?.failureCount ?? 0);
}

/// خدمة الإبلاغ والخلص المتزامن.
class ZatcaSyncReportService {
  ZatcaSyncReportService({
    ZatcaReportingClient? client,
    ZatcaBatchReportingService? reportingService,
    ZatcaClearanceService? clearanceService,
  }) : _reportingService =
           reportingService ?? ZatcaBatchReportingService(client: client),
       _clearanceService =
           clearanceService ?? ZatcaClearanceService(client: client);

  final ZatcaBatchReportingService _reportingService;
  final ZatcaClearanceService _clearanceService;

  /// ينفّذ الإبلاغ ثم الخلص المتزامن.
  ///
  /// [invoices] قائمة الفواتير للإبلاغ. [csid] رمز CSID.
  /// [environment] بيئة البوابة. [userApproved] إلزامي.
  /// [clearAfterReport] هل يُخلَّص تلقائياً بعد الإبلاغ؟ (افتراضي true).
  Future<ZatcaSyncReportResult> reportAndClear({
    required List<ZatcaBatchReportInput> invoices,
    required String csid,
    required ZatcaEnvironment environment,
    required bool userApproved,
    bool clearAfterReport = true,
  }) async {
    // 1) الإبلاغ.
    final reportResult = await _reportingService.reportBatch(
      invoices: invoices,
      csid: csid,
      environment: environment,
      userApproved: userApproved,
    );

    // 2) الخلص (إن طُلب وكان هناك فواتير مبلّغة).
    ZatcaClearanceResult? clearanceResult;
    if (clearAfterReport && reportResult.successCount > 0) {
      // بناء مدخلات الخلص من الفواتير المبلّغة بنجاح.
      final reportedDocNumbers = reportResult.items
          .where((i) => i.success && i.status == ZatcaInvoiceStatus.reported)
          .map((i) => i.docNumber)
          .toSet();

      final clearanceInputs = invoices
          .where((inv) => reportedDocNumbers.contains(inv.docNumber))
          .map(
            (inv) => ZatcaClearanceInput(
              docNumber: inv.docNumber,
              uuid: inv.uuid,
              xml: inv.xml,
              invoiceHashB64: inv.invoiceHashB64,
            ),
          )
          .toList();

      if (clearanceInputs.isNotEmpty) {
        clearanceResult = await _clearanceService.clearBatch(
          invoices: clearanceInputs,
          csid: csid,
          environment: environment,
          userApproved: userApproved,
        );
      }
    }

    // 3) بناء الملخص.
    final summary = _buildSummary(
      reportResult: reportResult,
      clearanceResult: clearanceResult,
    );

    return ZatcaSyncReportResult(
      reportingResult: reportResult,
      clearanceResult: clearanceResult,
      summary: summary,
    );
  }

  static String _buildSummary({
    required ZatcaBatchReportResult reportResult,
    ZatcaClearanceResult? clearanceResult,
  }) {
    final parts = <String>[];
    parts.add('إبلاغ: ${reportResult.successCount}/${reportResult.totalCount}');

    if (clearanceResult != null) {
      parts.add(
        'خلص: ${clearanceResult.successCount}/${clearanceResult.totalCount}',
      );
    }

    if (clearanceResult != null && clearanceResult.successCount > 0) {
      return 'تم بنجاح: ${reportResult.successCount} مُبلّغ، '
          '${clearanceResult.successCount} مُخلّص.';
    }
    if (reportResult.allSucceeded && clearanceResult == null) {
      return 'تم الإبلاغ عن ${reportResult.successCount} فاتورة بنجاح.';
    }
    if (reportResult.allFailed) {
      return 'فشل الإبلاغ عن كل الفواتير.';
    }
    return '${parts.join(' — ')}.';
  }

  /// يحدّث حالات الفواتير في التقرير بناءً على التدفق المتزامن.
  static List<ZatcaReportRow> updateReportRows(
    List<ZatcaReportRow> original,
    ZatcaSyncReportResult result,
  ) {
    // ابدأ بتحديث الإبلاغ.
    var updated = ZatcaBatchReportingService.updateReportRows(
      original,
      result.reportingResult,
    );
    // ثم حدّث بالخلص إن وُجد.
    if (result.clearanceResult != null) {
      updated = ZatcaClearanceService.updateReportRows(
        updated,
        result.clearanceResult!,
      );
    }
    return updated;
  }
}
