/// توليد XML الفاتورة الإلكترونية وفق UBL 2.1 لهيئة الزكاة والضريبة والجمارك —
/// الفواتير المبسطة (شريحة غير متصلة، المرحلة الثانية).
///
/// المبدأ: بناء نصي حتمي بترتيب ثابت للحقول — نفس المدخلات تعطي نفس الـXML
/// بايتاً ببايت، لأن بصمة SHA-256 للـXML تدخل في رمز QR والإبلاغ للبوابة.
///
/// حدود هذه الشريحة:
/// - تولّد فواتير مبسطة فقط (0200000): فاتورة 388 وإشعار دائن 381 وإشعار مدين 383.
/// - لا تولّد XAdES-BES على الـXML نفسها (التوقيع الرقمي الكامل للإرسال
///   الرسمي يتطلب شهادة CSID من الهيئة ولم تُنفَّذ هنا).
/// - لا تتصل بأي خدمة؛ الاتصال بالبوابة في [ZatcaReportingClient] منفصل
///   ويحتاج موافقة صريحة.
///
/// مرجع البنية: مواصفات UBL للفواتير الإلكترونية السعودية (الإصدار العام
/// للمرحلة الثانية). الحقول الأساسية القياسية فقط؛ أي حقل اختياري غير
/// مطلوب للتحقق الأولي يُترك فارغاً بدل تلفقه.
library;

import '../models/invoice.dart';
import '../models/invoice_item.dart';

/// بيانات البائع (المنشأة) المطلوبة في الـXML.
class ZatcaSeller {
  const ZatcaSeller({
    required this.name,
    required this.vatNumber,
    this.street = '',
    this.buildingNumber = '',
    this.plotIdentification = '',
    this.citySubdivisionName = '',
    this.city = '',
    this.postalCode = '',
    this.countrySubentity = '',
  });

  /// اسم المنشأة المسجل.
  final String name;

  /// الرقم الضريبي (15 رقماً يبدأ وينتهي بـ3).
  final String vatNumber;

  /// الشارع.
  final String street;

  /// رقم المبنى (4 أرقام وفق مواصفة العنوان السعودي).
  final String buildingNumber;

  /// رقم القسيمة/القطعة.
  final String plotIdentification;

  /// الحي.
  final String citySubdivisionName;

  /// المدينة.
  final String city;

  /// الرمز البريدي.
  final String postalCode;

  /// المنطقة/الإمارة (CountrySubentity).
  final String countrySubentity;
}

/// بيانات المشتري للفواتير المبسطة (قد تكون بلا رقم ضريبي للمستهلك الفرد).
class ZatcaBuyer {
  const ZatcaBuyer({required this.name, this.vatNumber = ''});

  /// اسم العميل.
  final String name;

  /// الرقم الضريبي للعميل إن وجد (فارغ للمستهلك الفرد).
  final String vatNumber;
}

/// مولّد XML الفاتورة المبسطة وفق UBL 2.1.
class ZatcaInvoiceXml {
  const ZatcaInvoiceXml._();

  /// تهريب أحرف XML في نصوص وقيم الخصائص.
  static String escape(String input) => input
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;')
      .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');

  /// تنسيق مبلغ بخانتين عشريتين وفاصلة لاتينية دون فواصل آلاف.
  static String amount(double v) => v.toStringAsFixed(2);

  /// كود نوع المستند وفق UN/EDIFACT: فاتورة 388، دائن 381، مدين 383.
  static int docTypeCode(DocType type) => switch (type) {
    DocType.invoice => 388,
    DocType.creditNote => 381,
    DocType.debitNote => 383,
    _ => throw ArgumentError(
      'نوع المستند "${type.name}" لا يصدر له XML ZATCA',
    ),
  };

  /// خريطة رمز العملة إلى كود ISO 4217 (ريال سعودي بأنماطه الشائعة).
  static String currencyCode(String raw) {
    final t = raw.trim().toUpperCase();
    if (t.isEmpty || t == 'ر.س' || t.contains('SAR') || t == 'SR') {
      return 'SAR';
    }
    return t;
  }

  /// تصنيف الضريبة: قياسية S لمعدل موجب، وصفرية Z للصفري.
  static String vatCategoryId(double rate) => rate > 0 ? 'S' : 'Z';

  /// يعيد التاريخ والوقت بصيغة UTC للاستخدام في IssueDate/IssueTime.
  static (String, String) issueDateParts(DateTime at) {
    final u = at.toUtc();
    String two(int n) => n.toString().padLeft(2, '0');
    final date =
        '${u.year.toString().padLeft(4, '0')}-${two(u.month)}-${two(u.day)}';
    final time = '${two(u.hour)}:${two(u.minute)}:${two(u.second)}';
    return (date, time);
  }

  /// يبني الـXML كاملاً. [uuid] يجب أن يكون UUID صالحاً، و[number] رقم
  /// الفاتورة كما في المستند.
  static String build({
    required String number,
    required String uuid,
    required DateTime issuedAt,
    required InvoiceDoc doc,
    required ZatcaSeller seller,
    ZatcaBuyer? buyer,
  }) {
    if (number.trim().isEmpty) {
      throw ArgumentError('رقم الفاتورة فارغ');
    }
    final uuidPattern = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    );
    if (!uuidPattern.hasMatch(uuid.trim())) {
      throw ArgumentError('UUID غير صالح: يجب أن يكون بصيغة UUID');
    }
    if (doc.isDraft) {
      throw ArgumentError('المسودة لا تصدر لها فاتورة ZATCA');
    }
    if (doc.itemsCount <= 0) {
      throw ArgumentError('لا توجد أصناف في المستند');
    }
    if (doc.grandTotal <= 0) {
      throw ArgumentError('إجمالي المستند غير موجب');
    }

    final currency = currencyCode(doc.currency);
    final (issueDate, issueTime) = issueDateParts(issuedAt);
    final typeCode = docTypeCode(doc.docType);
    final vatRate = doc.vatRate.clamp(0, 100).toDouble();
    final vatCategory = vatCategoryId(vatRate);
    final lines = doc.items.where((e) => !e.isEmpty).toList();

    final b = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln(
        '<Invoice xmlns="urn:oasis:names:specification:ubl:schema:xsd:Invoice-2" '
        'xmlns:cac="urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2" '
        'xmlns:cbc="urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2">',
      )
      // الحقول الأساسية بالترتيب القياسي.
      ..writeln('  <cbc:ProfileID>reporting:1.0</cbc:ProfileID>')
      ..writeln('  <cbc:ID>${escape(number.trim())}</cbc:ID>')
      ..writeln('  <cbc:UUID>${escape(uuid.trim())}</cbc:UUID>')
      ..writeln('  <cbc:IssueDate>$issueDate</cbc:IssueDate>')
      ..writeln('  <cbc:IssueTime>$issueTime</cbc:IssueTime>')
      ..writeln(
        '  <cbc:InvoiceTypeCode name="0200000">$typeCode</cbc:InvoiceTypeCode>',
      )
      ..writeln(
        '  <cbc:DocumentCurrencyCode>$currency</cbc:DocumentCurrencyCode>',
      )
      ..write(_supplierParty(seller))
      ..write(_customerParty(buyer))
      ..write(_taxTotal(doc, currency, vatRate, vatCategory))
      ..writeln('  <cac:LegalMonetaryTotal>')
      ..writeln(
        '    <cbc:LineExtensionAmount currencyID="$currency">'
        '${amount(doc.totalAmount)}</cbc:LineExtensionAmount>',
      )
      ..writeln(
        '    <cbc:TaxExclusiveAmount currencyID="$currency">'
        '${amount(doc.netTotal)}</cbc:TaxExclusiveAmount>',
      )
      ..writeln(
        '    <cbc:TaxInclusiveAmount currencyID="$currency">'
        '${amount(doc.grandTotal)}</cbc:TaxInclusiveAmount>',
      )
      ..writeln(
        '    <cbc:AllowanceTotalAmount currencyID="$currency">'
        '${amount(doc.discountAmount)}</cbc:AllowanceTotalAmount>',
      )
      ..writeln(
        '    <cbc:PayableAmount currencyID="$currency">'
        '${amount(doc.grandTotal)}</cbc:PayableAmount>',
      )
      ..writeln('  </cac:LegalMonetaryTotal>');
    for (var i = 0; i < lines.length; i++) {
      b.write(_invoiceLine(i + 1, lines[i], currency, vatRate, vatCategory));
    }
    b.writeln('</Invoice>');
    return b.toString();
  }

  static String _supplierParty(ZatcaSeller s) {
    final b = StringBuffer()
      ..writeln('  <cac:AccountingSupplierParty>')
      ..writeln('    <cac:Party>')
      ..writeln('      <cac:PostalAddress>');
    if (s.street.trim().isNotEmpty) {
      b.writeln(
        '        <cbc:StreetName>${escape(s.street.trim())}</cbc:StreetName>',
      );
    }
    if (s.buildingNumber.trim().isNotEmpty) {
      b.writeln(
        '        <cbc:BuildingNumber>${escape(s.buildingNumber.trim())}'
        '</cbc:BuildingNumber>',
      );
    }
    if (s.plotIdentification.trim().isNotEmpty) {
      b.writeln(
        '        <cbc:PlotIdentification>${escape(s.plotIdentification.trim())}'
        '</cbc:PlotIdentification>',
      );
    }
    if (s.citySubdivisionName.trim().isNotEmpty) {
      b.writeln(
        '        <cbc:CitySubdivisionName>'
        '${escape(s.citySubdivisionName.trim())}</cbc:CitySubdivisionName>',
      );
    }
    if (s.city.trim().isNotEmpty) {
      b.writeln(
        '        <cbc:CityName>${escape(s.city.trim())}</cbc:CityName>',
      );
    }
    if (s.postalCode.trim().isNotEmpty) {
      b.writeln(
        '        <cbc:PostalZone>${escape(s.postalCode.trim())}</cbc:PostalZone>',
      );
    }
    if (s.countrySubentity.trim().isNotEmpty) {
      b.writeln(
        '        <cac:CountrySubentity>${escape(s.countrySubentity.trim())}'
        '</cac:CountrySubentity>',
      );
    }
    b
      ..writeln('        <cac:Country>')
      ..writeln(
        '          <cbc:IdentificationCode>SA</cbc:IdentificationCode>',
      )
      ..writeln('        </cac:Country>')
      ..writeln('      </cac:PostalAddress>')
      ..writeln('      <cac:PartyTaxScheme>')
      ..writeln(
        '        <cbc:CompanyID>${escape(s.vatNumber.trim())}</cbc:CompanyID>',
      )
      ..writeln('        <cac:TaxScheme>')
      ..writeln('          <cbc:ID>VAT</cbc:ID>')
      ..writeln('        </cac:TaxScheme>')
      ..writeln('      </cac:PartyTaxScheme>')
      ..writeln('      <cac:PartyLegalEntity>')
      ..writeln(
        '        <cbc:RegistrationName>${escape(s.name.trim())}'
        '</cbc:RegistrationName>',
      )
      ..writeln('      </cac:PartyLegalEntity>')
      ..writeln('    </cac:Party>')
      ..writeln('  </cac:AccountingSupplierParty>');
    return b.toString();
  }

  static String _customerParty(ZatcaBuyer? buyer) {
    final b = StringBuffer()
      ..writeln('  <cac:AccountingCustomerParty>')
      ..writeln('    <cac:Party>')
      ..writeln('      <cac:PartyTaxScheme>');
    if (buyer?.vatNumber.trim().isNotEmpty ?? false) {
      b.writeln(
        '        <cbc:CompanyID>${escape(buyer!.vatNumber.trim())}'
        '</cbc:CompanyID>',
      );
    }
    b
      ..writeln('        <cac:TaxScheme>')
      ..writeln('          <cbc:ID>VAT</cbc:ID>')
      ..writeln('        </cac:TaxScheme>')
      ..writeln('      </cac:PartyTaxScheme>');
    if (buyer != null && buyer.name.trim().isNotEmpty) {
      b
        ..writeln('      <cac:PartyLegalEntity>')
        ..writeln(
          '        <cbc:RegistrationName>${escape(buyer.name.trim())}'
          '</cbc:RegistrationName>',
        )
        ..writeln('      </cac:PartyLegalEntity>');
    }
    b
      ..writeln('    </cac:Party>')
      ..writeln('  </cac:AccountingCustomerParty>');
    return b.toString();
  }

  static String _taxTotal(
    InvoiceDoc doc,
    String currency,
    double vatRate,
    String vatCategory,
  ) {
    final b = StringBuffer()
      ..writeln('  <cac:TaxTotal>')
      ..writeln(
        '    <cbc:TaxAmount currencyID="$currency">'
        '${amount(doc.vatAmount)}</cbc:TaxAmount>',
      )
      ..writeln('    <cac:TaxSubtotal>')
      ..writeln(
        '      <cbc:TaxableAmount currencyID="$currency">'
        '${amount(doc.netTotal)}</cbc:TaxableAmount>',
      )
      ..writeln(
        '      <cbc:TaxAmount currencyID="$currency">'
        '${amount(doc.vatAmount)}</cbc:TaxAmount>',
      )
      ..writeln('      <cac:TaxCategory>')
      ..writeln(
        '        <cbc:ID schemeID="UN/ECE 5305" schemeName="Tax category">'
        '$vatCategory</cbc:ID>',
      )
      ..writeln('        <cbc:Percent>${amount(vatRate)}</cbc:Percent>')
      ..writeln('        <cac:TaxScheme>')
      ..writeln('          <cbc:ID>VAT</cbc:ID>')
      ..writeln('        </cac:TaxScheme>')
      ..writeln('      </cac:TaxCategory>')
      ..writeln('    </cac:TaxSubtotal>')
      ..writeln('  </cac:TaxTotal>');
    return b.toString();
  }

  static String _invoiceLine(
    int index,
    InvoiceItem item,
    String currency,
    double vatRate,
    String vatCategory,
  ) {
    final qty = (item.quantity ?? 0) <= 0 ? 1.0 : item.quantity!;
    final price = (item.unitPrice ?? 0) <= 0
        ? item.lineTotal / qty
        : item.unitPrice!;
    final lineVat = item.lineTotal * vatRate / 100.0;
    final b = StringBuffer()
      ..writeln('  <cac:InvoiceLine>')
      ..writeln('    <cbc:ID>$index</cbc:ID>')
      ..writeln(
        '    <cbc:InvoicedQuantity unitCode="PCE">'
        '${amount(qty)}</cbc:InvoicedQuantity>',
      )
      ..writeln(
        '    <cbc:LineExtensionAmount currencyID="$currency">'
        '${amount(item.lineTotal)}</cbc:LineExtensionAmount>',
      )
      ..writeln('    <cac:TaxTotal>')
      ..writeln(
        '      <cbc:TaxAmount currencyID="$currency">'
        '${amount(lineVat)}</cbc:TaxAmount>',
      )
      ..writeln(
        '      <cbc:RoundingAmount currencyID="$currency">'
        '${amount(item.lineTotal + lineVat)}</cbc:RoundingAmount>',
      )
      ..writeln('    </cac:TaxTotal>')
      ..writeln('    <cac:Item>')
      ..writeln(
        '      <cbc:Name>${escape(item.type.trim().isEmpty ? 'بند' : item.type.trim())}</cbc:Name>',
      )
      ..writeln('      <cac:ClassifiedTaxCategory>')
      ..writeln('        <cbc:ID>$vatCategory</cbc:ID>')
      ..writeln('        <cbc:Percent>${amount(vatRate)}</cbc:Percent>')
      ..writeln('        <cac:TaxScheme>')
      ..writeln('          <cbc:ID>VAT</cbc:ID>')
      ..writeln('        </cac:TaxScheme>')
      ..writeln('      </cac:ClassifiedTaxCategory>')
      ..writeln('    </cac:Item>')
      ..writeln('    <cac:Price>')
      ..writeln(
        '      <cbc:PriceAmount currencyID="$currency">'
        '${amount(price)}</cbc:PriceAmount>',
      )
      ..writeln('    </cac:Price>')
      ..writeln('  </cac:InvoiceLine>');
    return b.toString();
  }
}
