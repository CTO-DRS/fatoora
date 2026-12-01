import '../database/db_helper.dart';
import '../models/expense.dart';
import '../models/invoice.dart';

/// يلف حفظ الفاتورة (إتمام البيع في نقاط البيع وغيرها) بقفل كتابة
/// المتجر (`DbHelper.guardWrite`) لمنع تبديل المتجر — وإغلاق قاعدة
/// البيانات — أثناء عملية الحفظ. نقطة الكتابة المباشرة الوحيدة خارج
/// `InvoicesProvider` و`EditorProvider`، مُجمَّعة هنا لتكون قابلة للاختبار.
///
/// تمرير `db` اختياري للاختبارات (يحقن فئة وهمية تُعيد كتابة `saveInvoice`).
Future<int> guardSaveInvoice(InvoiceDoc doc, {DbHelper? db}) {
  final h = db ?? DbHelper.instance;
  return h.guardWrite(() => h.saveInvoice(doc));
}

/// يلف حفظ المصروف بقفل كتابة المتجر لمنع تبديل المتجر أثناء الحفظ.
/// يُستخدم في شاشة المصروفات عند حفظ مصروف جديد أو تعديل قائم.
Future<void> guardSaveExpense(ExpenseRecord record, {DbHelper? db}) {
  final h = db ?? DbHelper.instance;
  return h.guardWrite(() => h.saveExpense(record));
}
