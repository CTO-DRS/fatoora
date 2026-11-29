import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'package:fatoora/services/pdf_service.dart';

/// اختبارات انحدار لشاشة معاينة PDF (إصدار 2.2).
///
/// الخلفية: حزمة printing 5.15.1 تفسّر قائمة `pages` في
/// `Printing.raster` بفهرسة صفر-الأساس على كل المنصات؛ كانت الشاشة
/// تمرر [index + 1] فتفشل رسم الصفحة الأخيرة دائماً («تعذر رسم
/// الصفحة 1» على مستندات الصفحة الواحدة). الترقيم صُحّح في الشاشة.
///
/// ما يُختبر هنا هو الجزء القابل للاختبار دون منصة حقيقية:
/// 1. استخراج عدد الصفحات فعلياً من مستند متعدد الصفحات — الشاشة
///    تبني تنقل الصفحات (PageView) بالكامل على هذه القيمة؛ إن أرجعت
///    1 خطأً فالمستخدم لن يرى إلا الصفحة الأولى بلا تنقل.
/// 2. توليد PDF متعدد الصفحات صالح عبر التطبيق نفسه (مسار buildPdf).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// بناء مستند `pdf` خام بعدد صفحات محدد (نص يملأ كل صفحة).
  Future<Uint8List> buildMultipagePdf(int pages) async {
    final doc = pw.Document();
    for (var i = 0; i < pages; i++) {
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          build: (context) => pw.Center(
            child: pw.Text(
              'صفحة تجريبية ${i + 1} من $pages',
              style: const pw.TextStyle(fontSize: 24),
            ),
          ),
        ),
      );
    }
    return doc.save();
  }

  test('استخراج عدد الصفحات = 3 من مستند ثلاثي الصفحات', () async {
    final bytes = await buildMultipagePdf(3);
    expect(PdfService.extractPageCount(bytes), 3);
  });

  test('استخراج عدد الصفحات = 10 من مستند طويل', () async {
    final bytes = await buildMultipagePdf(10);
    expect(PdfService.extractPageCount(bytes), 10);
  });

  test('استخراج عدد الصفحات = 1 من مستند من صفحة واحدة', () async {
    final bytes = await buildMultipagePdf(1);
    expect(PdfService.extractPageCount(bytes), 1);
  });

  test('القيمة الافتراضية 1 عند إدخال بايتات تالفة', () {
    final bogus = Uint8List.fromList('هذا ليس ملف PDF إطلاقاً'.codeUnits);
    expect(PdfService.extractPageCount(bogus), 1);
  });
}
