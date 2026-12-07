/// حارس التوقيع الثابت: تعليمة المالك «لا يتغير مهما كان».
library;

import 'dart:io';

import 'package:fatoora/branding.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('نصوص التوقيع حرفياً', () {
    expect(kInvoiceSignatureLine1, 'Edited & Created with Fatoorah App');
    expect(kInvoiceSignatureLine2, 'Developed by Rashid Al-Haddad');
    expect(kCardSignatureLine1, 'Generated & Edited with Fatoorah App');
    expect(kCardSignatureLine2, 'Developer: Rashid Al-Haddad');
  });

  test('الملفات تستخدم الثوابت ولا يبقى التذييل القديم', () {
    String r(String p) => File(p).readAsStringSync();
    expect(
      r('lib/branding.dart'),
      contains("'Generated & Edited with Fatoorah App'"),
    );
    expect(
      r('lib/services/pdf_service.dart'),
      contains('kInvoiceSignatureLine1'),
    );
    expect(
      r('lib/services/pdf_service.dart'),
      contains('kInvoiceSignatureLine2'),
    );
    final band = r('lib/commerce/brand_band.dart');
    expect(band, contains('kCardSignatureLine1'));
    expect(band, contains('kCardSignatureLine2'));
    expect(band, contains('assets/branding/seal.png'));
    expect(
      r('lib/commerce/product_card_composer.dart'),
      contains('BrandBand.wrap'),
    );
    for (final f in [
      'lib/commerce/poster_card_composer.dart',
      'lib/commerce/product_card_composer.dart',
    ]) {
      expect(r(f), isNot(contains('أُنشئ بواسطة فاتورة')));
    }
    expect(File('assets/branding/seal.png').existsSync(), isTrue);
    expect(
      r('lib/services/pdf_service.dart'),
      isNot(contains('تم إنشاء هذا الملف محلياً بواسطة تطبيق فاتورة')),
    );
  });

  test('كل خدمات PDF تحمل التوقيع ولا يبقى تذييل قديم', () {
    final dir = Directory('lib/services');
    for (final f in dir.listSync().whereType<File>()) {
      if (!f.path.endsWith('pdf_service.dart') ||
          f.path.endsWith('pdf_signature.dart'))
        continue;
      final s = f.readAsStringSync();
      expect(
        s.contains('pdfSignature(') ||
            s.contains('pdfFooterSignature(') ||
            s.contains('kInvoiceSignatureLine1'),
        isTrue,
        reason: f.path,
      );
      expect(s, isNot(contains('أُنشئ بواسطة تطبيق فاتورة')), reason: f.path);
    }
    expect(
      File('lib/services/pdf_signature.dart').readAsStringSync(),
      contains('kInvoiceSignatureLine2'),
    );
    // التوقيع الاختياري يُضاف بجانب الثابت ولا يستبدله: الثابت يُبنى دائماً.
    final ps = File('lib/services/pdf_signature.dart').readAsStringSync();
    expect(
      ps,
      contains(
        'final fixed = pdfSignature(font: font, fontSize: fontSize, color: color);',
      ),
    );
    expect(ps, contains('children: [fixed,'));
    expect(
      File('lib/services/xlsx_export_service.dart').readAsStringSync(),
      contains('kInvoiceSignatureLine1'),
    );
    expect(
      File('lib/services/whatsapp_invoice_service.dart').readAsStringSync(),
      contains('kInvoiceSignatureLine2'),
    );
  });
}
