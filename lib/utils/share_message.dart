import '../intelligence/aging_engine.dart';
import '../models/invoice.dart';
import 'formatters.dart';

/// رسالة عربية جاهزة ترافق ملف المستند عند المشاركة (واتساب وغيره).
String invoiceShareMessage(InvoiceDoc doc, {String orgName = ''}) {
  final b = StringBuffer();
  final name = doc.clientName.trim();
  b.writeln(name.isEmpty ? 'السلام عليكم،' : 'السلام عليكم $name،');
  b.writeln(
    'تجدون مرفقاً ${doc.docType.label} رقم ${doc.docNumber} '
    'بتاريخ ${fmtDate(doc.dateIso)}.',
  );
  b.writeln(
    'الإجمالي: ${fmtMoney(doc.grandTotal)} ${doc.currency}'.trimRight(),
  );
  if (doc.docType == DocType.invoice && doc.remaining > 0) {
    b.writeln(
      'المتبقي: ${fmtMoney(doc.remaining)} ${doc.currency}'.trimRight(),
    );
  }
  b.writeln('شكراً لتعاملكم معنا.');
  if (orgName.trim().isNotEmpty) b.write(orgName.trim());
  return b.toString().trimRight();
}

/// رسالة عربية جاهزة ترافق كشف حساب العميل عند المشاركة (واتساب وغيره).
/// تشمل اسم العميل وملخص الفواتير والدفعات والرصيد الختامي.
String statementShareMessage(CustomerStatement st, {String orgName = ''}) {
  final b = StringBuffer();
  final name = st.customerName.trim();
  b.writeln(name.isEmpty ? 'السلام عليكم،' : 'السلام عليكم $name،');
  b.writeln('تجدون مرفقاً كشف حسابكم.');
  if (st.currency.isNotEmpty) {
    b.writeln('العملة: ${st.currency}');
  }
  b.writeln('إجمالي الفواتير: ${fmtMoney(st.totalBilled)}');
  b.writeln('إجمالي المدفوع: ${fmtMoney(st.totalPaid)}');
  b.writeln('الرصيد الختامي: ${fmtMoney(st.closingBalance)}');
  if (st.closingBalance > 0) {
    b.writeln('يرجى تسوية الرصيد في أقرب وقت.');
  }
  b.writeln('شكراً لتعاملكم معنا.');
  if (orgName.trim().isNotEmpty) b.write(orgName.trim());
  return b.toString().trimRight();
}
