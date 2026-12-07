/// فحص جاهزية الفوترة الإلكترونية (ZATCA): بيانات المنشأة ثم كل مستند مالي
/// غير مسودة. محرك نقي؛ لا يتصل بالإنترنت ولا يغيّر شيئاً.
library;

import '../accounting/zatca_tlv.dart';
import '../models/invoice.dart';
import '../services/settings_provider.dart';

enum ReadinessLevel { error, warning }

class ReadinessIssue {
  const ReadinessIssue(this.level, this.text);
  final ReadinessLevel level;
  final String text;
}

class DocReadiness {
  const DocReadiness(this.doc, this.issues);
  final InvoiceDoc doc;
  final List<ReadinessIssue> issues;
  bool get hasError => issues.any((i) => i.level == ReadinessLevel.error);
}

class ReadinessReport {
  const ReadinessReport({
    required this.orgIssues,
    required this.docs,
    required this.checked,
    required this.stamped,
    required this.reported,
  });
  final List<ReadinessIssue> orgIssues;

  /// المستندات التي فيها ملاحظات فقط.
  final List<DocReadiness> docs;
  final int checked;
  final int stamped;
  final int reported;

  bool get orgOk => !orgIssues.any((i) => i.level == ReadinessLevel.error);
  int get errorDocs => docs.where((d) => d.hasError).length;

  /// جاهز بالكامل: لا أخطاء في المنشأة ولا في المستندات.
  bool get ready => orgOk && errorDocs == 0;
}

class EInvoiceReadiness {
  EInvoiceReadiness._();

  static const _sar = {'SAR', 'ر.س', 'ريال', 'ريال سعودي', 'SR', ''};

  static ReadinessReport check(
    OrgInfo org,
    List<InvoiceDoc> all, {
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final orgIssues = <ReadinessIssue>[];
    if (org.name.trim().isEmpty) {
      orgIssues.add(
        const ReadinessIssue(ReadinessLevel.error, 'اسم المنشأة غير مُدخل'),
      );
    }
    final vat = org.vatNumber.trim();
    if (vat.isEmpty) {
      orgIssues.add(
        const ReadinessIssue(ReadinessLevel.error, 'الرقم الضريبي غير مُدخل'),
      );
    } else if (!ZatcaTlv.isValidVatNumber(vat)) {
      orgIssues.add(
        const ReadinessIssue(
          ReadinessLevel.error,
          'الرقم الضريبي غير صالح (15 رقماً يبدأ وينتهي بـ 3)',
        ),
      );
    }
    if (org.address.trim().isEmpty) {
      orgIssues.add(
        const ReadinessIssue(
          ReadinessLevel.warning,
          'عنوان المنشأة غير مُدخل (مطلوب في الفاتورة الضريبية)',
        ),
      );
    }

    final docs = <DocReadiness>[];
    var checked = 0, stamped = 0, reported = 0;
    for (final d in all) {
      if (d.isDraft ||
          d.docType == DocType.quotation ||
          d.docType == DocType.inventory ||
          d.docStatus == DocStatus.cancelled) {
        continue;
      }
      checked++;
      if (d.isZatcaStamped) stamped++;
      if (d.isZatcaReported) reported++;
      final is_ = <ReadinessIssue>[];
      void err(String t) => is_.add(ReadinessIssue(ReadinessLevel.error, t));
      void warn(String t) => is_.add(ReadinessIssue(ReadinessLevel.warning, t));
      if (d.items.isEmpty) err('بلا أصناف');
      if (d.grandTotal <= 0) err('الإجمالي صفر أو سالب');
      if (DateTime.tryParse(d.dateIso) == null) {
        err('تاريخ غير صالح');
      } else if (d.date.isAfter(at.add(const Duration(days: 1)))) {
        warn('تاريخ في المستقبل');
      }
      if (!_sar.contains(d.currency.trim().toUpperCase()) &&
          !_sar.contains(d.currency.trim())) {
        warn('العملة ${d.currency} غير الريال (الفاتورة الضريبية بالريال)');
      }
      if (d.vatRate == 0) {
        warn('بلا ضريبة قيمة مضافة (٠٪)');
      } else if (d.vatRate != 15) {
        warn('نسبة الضريبة ${d.vatRate.toStringAsFixed(0)}٪ وليست 15٪');
      }
      if (d.isNote && d.refNumber.trim().isEmpty) {
        err('إشعار بلا رقم الفاتورة المرجعية');
      }
      if (d.clientName.trim().isEmpty && d.grandTotal >= 1000) {
        warn('عميل بلا اسم لفاتورة 1000 فأكثر');
      }
      if (is_.isNotEmpty) docs.add(DocReadiness(d, is_));
    }
    return ReadinessReport(
      orgIssues: orgIssues,
      docs: docs,
      checked: checked,
      stamped: stamped,
      reported: reported,
    );
  }
}
