/// خدمة رمز الدفع: توليد حمولة QR لطلب دفع فاتورة (نقي دون Flutter).
///
/// تبني نصاً منظّماً يُرمَّز كـ QR يعرضه العميل عند مسحه فيرى بيانات
/// الدفع (المؤسسة، رقم الفاتورة، المبلغ، العملة، المتبقي، تاريخ
/// الاستحقاق). الحمولة نصية مقروءة ولا تتطلب خادماً — يعمل بلا إنترنت
/// ولا يغير تصميم شاشات الفاتورة القائمة.
library;

import '../models/invoice.dart';
import '../utils/formatters.dart';

class PaymentQrService {
  PaymentQrService._();

  /// بادئة الحمولة لتمييز رمز دفع فاتورة.
  static const String prefix = 'FAT:PAY|';

  /// يبني حمولة رمز الدفع من فاتورة وبيانات المؤسسة.
  static String buildPaymentPayload(InvoiceDoc doc, {String orgName = ''}) {
    final parts = <String>[];
    if (orgName.trim().isNotEmpty) {
      parts.add('org:${_escape(orgName.trim())}');
    }
    parts.add('inv:${_escape(doc.docNumber)}');
    parts.add('date:${fmtDate(doc.dateIso)}');
    if (doc.clientName.trim().isNotEmpty) {
      parts.add('client:${_escape(doc.clientName.trim())}');
    }
    parts.add('amount:${plainNum(doc.grandTotal)}');
    if (doc.currency.isNotEmpty) {
      parts.add('cur:${_escape(doc.currency)}');
    }
    if (doc.remaining > 0) {
      parts.add('remaining:${plainNum(doc.remaining)}');
    }
    if (doc.dueDateIso != null && doc.dueDateIso!.isNotEmpty) {
      parts.add('due:${fmtDate(doc.dueDateIso!)}');
    }
    return '$prefix${parts.join('|')}';
  }

  /// رسالة نصية ترافق رمز الدفع عند المشاركة.
  static String paymentShareMessage(InvoiceDoc doc, {String orgName = ''}) {
    final b = StringBuffer();
    final name = doc.clientName.trim();
    b.writeln(name.isEmpty ? 'السلام عليكم،' : 'السلام عليكم $name،');
    b.writeln('يرجى سداد ${doc.docType.label} رقم ${doc.docNumber}.');
    b.writeln(
      'المبلغ: ${fmtMoney(doc.grandTotal)} ${doc.currency}'.trimRight(),
    );
    if (doc.remaining > 0) {
      b.writeln(
        'المتبقي: ${fmtMoney(doc.remaining)} ${doc.currency}'.trimRight(),
      );
    }
    if (doc.dueDateIso != null && doc.dueDateIso!.isNotEmpty) {
      b.writeln('تاريخ الاستحقاق: ${fmtDate(doc.dueDateIso!)}');
    }
    b.writeln('امسح رمز الدفع المرفق لإتمام السداد.');
    if (orgName.trim().isNotEmpty) b.write(orgName.trim());
    return b.toString().trimRight();
  }

  /// تطبيع الحرف الفاصل من الحمولة.
  static String _escape(String v) => v.replaceAll('|', '/');
}
