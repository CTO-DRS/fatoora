import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/zatca/zatca_invoice_builder.dart';
import 'package:fatoora/zatca/zatca_invoice_xml.dart';
import 'package:fatoora/zatca/zatca_key_store.dart';
import 'package:fatoora/zatca/zatca_qr.dart';
import 'package:fatoora/zatca/zatca_reporting_client.dart';
import 'package:fatoora/zatca/zatca_stamp.dart';

const _uuid = 'a1b2c3d4-e5f6-4a7b-8c9d-0e1f2a3b4c5d';

const _seller = ZatcaSeller(
  name: 'مؤسسة الفاتورة',
  vatNumber: '310122393500003',
  street: 'طريق الملك عبدالعزيز',
  buildingNumber: '1234',
  citySubdivisionName: 'الرويس',
  city: 'جدة',
  postalCode: '23435',
  countrySubentity: 'منطقة مكة المكرمة',
);

InvoiceDoc _buildDoc() {
  final doc = InvoiceDoc(
    docNumber: 'FTR-0042',
    docType: DocType.invoice,
    dateIso: '2026-11-30T09:30:00Z',
    clientName: 'شركة النور',
    currency: 'ر.س',
    vatRate: 15,
    discount: 50,
  );
  doc.items.addAll([
    InvoiceItem(id: 'i1', type: 'شاي أحمر', quantity: 10, unitPrice: 20),
    InvoiceItem(id: 'i2', type: 'سكر ناعم', quantity: 3, unitPrice: 15),
  ]);
  doc.paidAmount = doc.grandTotal;
  return doc;
}

String _buildXml([InvoiceDoc? doc]) => ZatcaInvoiceXml.build(
  number: (doc ?? _buildDoc()).docNumber,
  uuid: _uuid,
  issuedAt: _buildDoc().date,
  doc: doc ?? _buildDoc(),
  seller: _seller,
  buyer: const ZatcaBuyer(name: 'شركة النور', vatNumber: '310987654300003'),
);

/// نقل وهمي يلتقط الطلب ويعيد رداً قياسياً.
class _FakeTransport implements ZatcaHttpTransport {
  _FakeTransport({this.bodyOverride, this.statusCode = 200});

  final String? bodyOverride;
  final int statusCode;

  String? lastAuth;
  String? lastAcceptVersion;
  Map<String, dynamic>? lastDecodedBody;

  @override
  Future<ZatcaHttpResponse> post(
    Uri uri, {
    required Map<String, String> headers,
    required String body,
  }) async {
    lastAuth = headers['Authorization'];
    lastAcceptVersion = headers['Accept-Version'];
    lastDecodedBody = jsonDecode(body) as Map<String, dynamic>;
    return ZatcaHttpResponse(
      statusCode: statusCode,
      body: bodyOverride ??
          jsonEncode({
            'status': 'REPORTED',
            'validationResults': {'warnings': [], 'errors': []},
          }),
    );
  }
}

void main() {
  group('XML الفاتورة المبسطة UBL', () {
    test('الحقول الأساسية القياسية موجودة بالترتيب', () {
      final xml = _buildXml();
      expect(xml, contains('<cbc:ProfileID>reporting:1.0</cbc:ProfileID>'));
      expect(xml, contains('<cbc:ID>FTR-0042</cbc:ID>'));
      expect(xml, contains(_uuid));
      expect(xml, contains('<cbc:IssueDate>2026-11-30</cbc:IssueDate>'));
      expect(xml, contains('<cbc:IssueTime>09:30:00</cbc:IssueTime>'));
      expect(
        xml,
        contains('<cbc:InvoiceTypeCode name="0200000">388'
            '</cbc:InvoiceTypeCode>'),
      );
      expect(xml, contains('<cbc:DocumentCurrencyCode>SAR'));
    });

    test('الأرقام المحاسبية: مجموع 245 وصافي 195 وضريبة 29.25 وإجمالي 224.25',
        () {
      final xml = _buildXml();
      expect(xml, contains('>245.00<'));
      expect(
        xml,
        contains('<cbc:TaxExclusiveAmount currencyID="SAR">195.00'),
      );
      expect(xml, contains('>29.25<'));
      expect(
        xml,
        contains('<cbc:PayableAmount currencyID="SAR">224.25'),
      );
      expect(xml, contains('<cbc:AllowanceTotalAmount currencyID="SAR">50.00'));
    });

    test('سطرا الأصناف والتصنيف الضريبي القياسي', () {
      final xml = _buildXml();
      expect('<cac:InvoiceLine>'.allMatches(xml).length, 2);
      expect(
        xml,
        contains(
          '<cbc:ID schemeID="UN/ECE 5305" schemeName="Tax category">S</cbc:ID>',
        ),
      );
      expect(xml, contains('<cbc:Percent>15.00</cbc:Percent>'));
      expect(xml, contains('<cbc:Name>شاي أحمر</cbc:Name>'));
    });

    test('الحتمية: نفس المدخلات تعطي نفس الـXML', () {
      expect(_buildXml(), _buildXml());
    });

    test('كود الإشعار الدائن 381 والمدين 383', () {
      final credit = InvoiceDoc(
        docNumber: 'CRN-0007',
        docType: DocType.creditNote,
        dateIso: '2026-11-30T09:30:00Z',
        currency: 'SAR',
        vatRate: 15,
      )..items.add(InvoiceItem(id: 'i1', quantity: 1, unitPrice: 100));
      final xml = ZatcaInvoiceXml.build(
        number: credit.docNumber,
        uuid: _uuid,
        issuedAt: credit.date,
        doc: credit,
        seller: _seller,
      );
      expect(xml, contains('>381</cbc:InvoiceTypeCode>'));

      final debit = InvoiceDoc(
        docNumber: 'DBN-0002',
        docType: DocType.debitNote,
        dateIso: '2026-11-30T09:30:00Z',
        currency: 'SAR',
        vatRate: 15,
      )..items.add(InvoiceItem(id: 'i1', quantity: 1, unitPrice: 100));
      final xml2 = ZatcaInvoiceXml.build(
        number: debit.docNumber,
        uuid: _uuid,
        issuedAt: debit.date,
        doc: debit,
        seller: _seller,
      );
      expect(xml2, contains('>383</cbc:InvoiceTypeCode>'));
    });

    test('خريطة العملة: رموز الريال وغير المعروف', () {
      expect(ZatcaInvoiceXml.currencyCode('ر.س'), 'SAR');
      expect(ZatcaInvoiceXml.currencyCode('SAR'), 'SAR');
      expect(ZatcaInvoiceXml.currencyCode('sar'), 'SAR');
      expect(ZatcaInvoiceXml.currencyCode('SR'), 'SAR');
      expect(ZatcaInvoiceXml.currencyCode(''), 'SAR');
      expect(ZatcaInvoiceXml.currencyCode('usd'), 'USD');
    });

    test('تهريب أحرف XML في النصوص العربية والعلامات الخاصة', () {
      expect(
        ZatcaInvoiceXml.escape('a<b>&"c"\'d'),
        'a&lt;b&gt;&amp;&quot;c&quot;&apos;d',
      );
      expect(ZatcaInvoiceXml.escape('نص عربي'), 'نص عربي');
    });

    test('الرفض: المسودة وعرض السعر والمستند الفارغ وUUID التالف', () {
      final draft = _buildDoc()..isDraft = true;
      expect(
        () => ZatcaInvoiceXml.build(
          number: draft.docNumber,
          uuid: _uuid,
          issuedAt: draft.date,
          doc: draft,
          seller: _seller,
        ),
        throwsArgumentError,
      );

      final quotation = InvoiceDoc(
        docNumber: 'QTN-1',
        docType: DocType.quotation,
        dateIso: '2026-11-30T09:30:00Z',
        currency: 'SAR',
      )..items.add(InvoiceItem(id: 'i1', quantity: 1, unitPrice: 5));
      expect(
        () => ZatcaInvoiceXml.build(
          number: quotation.docNumber,
          uuid: _uuid,
          issuedAt: quotation.date,
          doc: quotation,
          seller: _seller,
        ),
        throwsArgumentError,
      );

      final empty = InvoiceDoc(
        docNumber: 'FTR-1',
        dateIso: '2026-11-30T09:30:00Z',
        currency: 'SAR',
        vatRate: 15,
      );
      expect(
        () => ZatcaInvoiceXml.build(
          number: empty.docNumber,
          uuid: _uuid,
          issuedAt: empty.date,
          doc: empty,
          seller: _seller,
        ),
        throwsArgumentError,
      );

      expect(
        () => ZatcaInvoiceXml.build(
          number: 'FTR-1',
          uuid: 'not-a-uuid',
          issuedAt: DateTime.utc(2026, 11, 30),
          doc: _buildDoc(),
          seller: _seller,
        ),
        throwsArgumentError,
      );
    });
  });

  group('البصمة والختم ECDSA', () {
    test('بصمة XML تطابق المتجه المرجعي المحسوب مستقلاً (SHA-256/Base64)',
        () {
      // المتجه حُسب بشهادة مستقلة خارج التطبيق على نفس مدخلات هذا الاختبار
      // وهو مرساة انحدار تكتشف أي تغيير في تركيب الـXML أو الحتمية.
      final xml = _buildXml();
      final hash = ZatcaStamp.hashXml(xml);
      expect(hash, 'hRa6vTK5uM/Z7c4efaJoLT6/xocvqsh55fv17lI6ZTQ=');
      expect(hash.length, 44);
      expect(hash.endsWith('='), isTrue);
    });

    test('توليد مفتاح P-256 بأطوال 32 بايتاً', () {
      final key = ZatcaStamp.generateKeyMaterial();
      expect(key.d.length, 32);
      expect(key.x.length, 32);
      expect(key.y.length, 32);
    });

    test('توقيع خام 64 بايتاً ويعود r||s وDER بالتطابق', () {
      final key = ZatcaStamp.generateKeyMaterial();
      final message = utf8.encode('رسالة اختبار');
      final raw = ZatcaStamp.signRaw(key, message);
      expect(raw.length, 64);

      final parts = ZatcaSignatureParts.fromRawBytes(raw);
      expect(parts.r, greaterThan(BigInt.zero));
      expect(parts.s, greaterThan(BigInt.zero));

      final der = parts.toDer();
      final back = ZatcaSignatureParts.fromDer(der);
      expect(back.r, parts.r);
      expect(back.s, parts.s);
    });

    test('التحقق ينجح بالتوقيع الصحيح ويفشل بالرسالة المعدلة', () {
      final key = ZatcaStamp.generateKeyMaterial();
      final message = utf8.encode('بصمة الفاتورة');
      final raw = ZatcaStamp.signRaw(key, message);
      expect(
        ZatcaStamp.verifyRaw(
          x: key.x,
          y: key.y,
          message: message,
          rawSignature: raw,
        ),
        isTrue,
      );
      expect(
        ZatcaStamp.verifyRaw(
          x: key.x,
          y: key.y,
          message: utf8.encode('بصمة معدلة'),
          rawSignature: raw,
        ),
        isFalse,
      );
    });

    test('SPKI 91 بايتاً قياسياً وتُسترجع نقطة المفتاح منه', () {
      final key = ZatcaStamp.generateKeyMaterial();
      final spki = ZatcaStamp.spkiDer(key);
      expect(spki.length, 91);
      // بادئة SPKI القياسية لمنحنى P-256.
      expect(spki[0], 0x30);
      expect(spki[1], 0x59);
      expect(spki[25], 0x00); // نهاية بادئة BIT STRING قبل 04||x||y
      final (px, py) = ZatcaStamp.publicPointFromSpki(spki);
      expect(px, key.x);
      expect(py, key.y);
    });

    test('المفتاح الخام لا يقع داخل مدى غير صالح', () {
      final bad = ZatcaKeyMaterial(
        d: Uint8List(32),
        x: ZatcaStamp.generateKeyMaterial().x,
        y: ZatcaStamp.generateKeyMaterial().y,
      );
      expect(
        () => ZatcaStamp.signRaw(
          bad,
          utf8.encode('رسالة'),
        ),
        throwsArgumentError,
      );
    });

    test('خامة المفتاح: دورة JSON كاملة', () {
      final key = ZatcaStamp.generateKeyMaterial();
      final json = key.toJson();
      final restored = ZatcaKeyMaterial.fromJson(json);
      expect(restored.d, key.d);
      expect(restored.x, key.x);
      expect(restored.y, key.y);
      expect(() => ZatcaKeyMaterial.fromJson('ليس JSON'), throwsA(anything));
      expect(
        () => ZatcaKeyMaterial.fromJson(jsonEncode({'d': '', 'x': '', 'y': ''})),
        throwsFormatException,
      );
    });
  });

  group('رمز QR المرحلة الثانية (وسوم 1-9)', () {
    test('الوسوم الخمسة التجارية + وسوم الختم الأربعة', () {
      final doc = _buildDoc();
      final key = ZatcaStamp.generateKeyMaterial();
      final stamped = const ZatcaInvoiceBuilder().stamp(
        doc: doc,
        seller: _seller,
        buyer: const ZatcaBuyer(name: 'شركة النور'),
        uuid: _uuid,
        key: key,
        issuedAt: doc.date,
      );

      final qr = ZatcaQrPhase2.decodeBase64(stamped.qrB64);
      expect(qr.keys.toSet().difference({1, 2, 3, 4, 5, 6, 7, 8, 9}), isEmpty);
      expect(qr[1], 'مؤسسة الفاتورة');
      expect(qr[2], '310122393500003');
      expect(qr[3], '2026-11-30T09:30:00Z');
      expect(qr[4], '224.25');
      expect(qr[5], '29.25');
      expect(qr[6], stamped.invoiceHashB64);
      expect(qr[7], stamped.signatureB64);
      expect(qr[8], stamped.publicKeyB64);
      expect(qr[9], stamped.stampB64);
    });

    test('رفض مكونات ختم ناقصة', () {
      expect(
        () => ZatcaQrPhase2.encodeBase64(
          sellerName: 'بائع',
          vatNumber: '310122393500003',
          issuedAt: DateTime.utc(2026, 11, 30, 9, 30),
          totalWithVat: 115,
          vatAmount: 15,
          crypto: const ZatcaQrCrypto(
            invoiceHashB64: '',
            signatureB64: 'sig',
            publicKeyB64: 'key',
            stampB64: 'stamp',
          ),
        ),
        throwsArgumentError,
      );
    });

    test('اسم بائع يتجاوز حد TLV الواحد (255 بايتاً) يُرفض صراحة', () {
      final key = ZatcaStamp.generateKeyMaterial();
      // اسم 200 حرف عربي = 400 بايتاً UTF-8 — يتجاوز حد حقل TLV.
      expect(
        () => ZatcaInvoiceBuilder().stamp(
          doc: _buildDoc(),
          seller: ZatcaSeller(
            name: 'ن' * 200,
            vatNumber: '310122393500003',
          ),
          uuid: _uuid,
          key: key,
        ),
        throwsArgumentError,
      );
    });
  });

  group('المنسّق الكامل والخزنة', () {
    test('ختم كامل: التحقق الذاتي والتحقق المستقل والبصمة ثابتة', () {
      final doc = _buildDoc();
      final key = ZatcaStamp.generateKeyMaterial();
      final builder = const ZatcaInvoiceBuilder();
      final stamped = builder.stamp(
        doc: doc,
        seller: _seller,
        uuid: _uuid,
        key: key,
        issuedAt: doc.date,
      );

      // البصمة في النتيجة = بصمة الـXML المعاد حسابها.
      expect(stamped.invoiceHashB64, ZatcaStamp.hashXml(stamped.xml));

      // تحقق مستقل من التوقيع على بايتات البصمة.
      expect(
        builder.verify(
          publicKeyB64: stamped.publicKeyB64,
          signatureB64: stamped.signatureB64,
          message: base64Decode(stamped.invoiceHashB64),
        ),
        isTrue,
      );

      // ختم الوسم 9 يتحقق على نص الوسم 7.
      expect(
        builder.verify(
          publicKeyB64: stamped.publicKeyB64,
          signatureB64: stamped.stampB64,
          message: utf8.encode(stamped.signatureB64),
        ),
        isTrue,
      );
    });

    test('خزنة الذاكرة: كتابة وقراءة وحذف', () async {
      final store = InMemoryZatcaKeyStore();
      expect(await store.has(), isFalse);
      await store.write(ZatcaStamp.generateKeyMaterial().toJson());
      expect(await store.has(), isTrue);
      final raw = await store.read();
      expect(raw, isNotNull);
      expect(ZatcaKeyMaterial.fromJson(raw!).d.length, 32);
      await store.delete();
      expect(await store.has(), isFalse);
    });

    test('توليد UUID بصيغة v4 صالحة', () {
      final pattern = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      );
      for (var i = 0; i < 20; i++) {
        expect(pattern.hasMatch(zatcaNewUuid()), isTrue);
      }
      expect(zatcaNewUuid() == zatcaNewUuid(), isFalse);
    });
  });

  group('عميل الإبلاغ للبوابة', () {
    test('رفض غياب الموافقة الصريحة قبل أي إرسال', () async {
      final client = ZatcaReportingClient(transport: _FakeTransport());
      await expectLater(
        client.report(
          environment: ZatcaEnvironment.compliance,
          csid: 'TOKEN',
          invoiceHashB64: 'hash',
          uuid: _uuid,
          xml: '<xml/>',
          userApproved: false,
        ),
        throwsA(isA<ZatcaReportingException>()),
      );
    });

    test('رفض CSID فارغ أو بحروف سطر جديدة', () async {
      final client = ZatcaReportingClient(transport: _FakeTransport());
      for (final bad in ['', ' \n ', 'a\nb', 'a\rb']) {
        await expectLater(
          client.report(
            environment: ZatcaEnvironment.compliance,
            csid: bad,
            invoiceHashB64: 'hash',
            uuid: _uuid,
            xml: '<xml/>',
            userApproved: true,
          ),
          throwsA(isA<ZatcaReportingException>()),
        );
      }
    });

    test('إبلاغ ناجح: ترويسات وجسم صحيحان وحالة REPORTED', () async {
      final transport = _FakeTransport();
      final client = ZatcaReportingClient(transport: transport);
      final doc = _buildDoc();
      final key = ZatcaStamp.generateKeyMaterial();
      final stamped = const ZatcaInvoiceBuilder().stamp(
        doc: doc,
        seller: _seller,
        uuid: _uuid,
        key: key,
        issuedAt: doc.date,
      );

      final result = await client.report(
        environment: ZatcaEnvironment.compliance,
        csid: 'TESTCSID',
        invoiceHashB64: stamped.invoiceHashB64,
        uuid: _uuid,
        xml: stamped.xml,
        userApproved: true,
      );

      expect(result.accepted, isTrue);
      expect(result.status, 'REPORTED');
      expect(result.warnings, isEmpty);
      expect(result.errors, isEmpty);
      expect(transport.lastAuth, 'Bearer TESTCSID');
      expect(transport.lastAcceptVersion, 'V2');
      expect(transport.lastDecodedBody?['invoiceHash'],
          stamped.invoiceHashB64);
      expect(transport.lastDecodedBody?['uuid'], _uuid);
      final xmlB64 = transport.lastDecodedBody?['invoice'] as String;
      expect(utf8.decode(base64Decode(xmlB64)), stamped.xml);
    });

    test('نتيجة بأخطاء تحقق تُعرض كما هي دون قبول', () async {
      final transport = _FakeTransport(
        bodyOverride: jsonEncode({
          'status': 'NOT_REPORTED',
          'validationResults': {
            'warnings': [],
            'errors': [
              {
                'code': '2057',
                'type': 'ERROR',
                'message': 'VAT category is invalid',
              },
            ],
          },
        }),
      );
      final client = ZatcaReportingClient(transport: transport);
      final result = await client.report(
        environment: ZatcaEnvironment.compliance,
        csid: 'TESTCSID',
        invoiceHashB64: 'hash',
        uuid: _uuid,
        xml: '<xml/>',
        userApproved: true,
      );
      expect(result.accepted, isFalse);
      expect(result.status, 'NOT_REPORTED');
      expect(result.errors, hasLength(1));
      expect(result.errors.first, contains('2057'));
    });

    test('حالة UNKNOWN عند غياب الحقل، ورفض جسم غير JSON', () async {
      final client1 = ZatcaReportingClient(
        transport: _FakeTransport(bodyOverride: '{"other": true}'),
      );
      final r1 = await client1.report(
        environment: ZatcaEnvironment.simulation,
        csid: 't',
        invoiceHashB64: 'h',
        uuid: _uuid,
        xml: '<x/>',
        userApproved: true,
      );
      expect(r1.status, 'UNKNOWN');

      final client2 = ZatcaReportingClient(
        transport: _FakeTransport(bodyOverride: 'ليس JSON'),
      );
      await expectLater(
        client2.report(
          environment: ZatcaEnvironment.simulation,
          csid: 't',
          invoiceHashB64: 'h',
          uuid: _uuid,
          xml: '<x/>',
          userApproved: true,
        ),
        throwsA(isA<ZatcaReportingException>()),
      );
    });

    test('روابط البيئات الثلاث وفق توثيق بوابة مطوري فاتورة', () {
      expect(
        ZatcaEnvironment.compliance.reportUri().toString(),
        'https://gw-fatura.zatca.gov.sa'
        '/e-invoicing/developer-portal/simplified_invoices/report',
      );
      expect(
        ZatcaEnvironment.simulation.reportUri().host,
        'gw-fatura.zatca.gov.sa',
      );
      expect(
        ZatcaEnvironment.production.reportUri().host,
        'gw.zatca.gov.sa',
      );
      expect(
        ZatcaEnvironment.production.reportUri().path,
        '/e-invoicing/core/simplified_invoices/reporting',
      );
    });
  });
}
