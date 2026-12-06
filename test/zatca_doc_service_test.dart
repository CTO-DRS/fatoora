/// اختبارات خدمة ربط المستندات بمحرك ختم ZATCA (الطبقة النقية):
/// أهلية المستند والبائع، ثبات UUID عبر إعادة الختم، تحديث حالة
/// الإبلاغ، وإعادة تعيينها عند الختم الجديد، ودورة الخزنة الموحدة.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/services/pdf_service.dart';
import 'package:fatoora/services/settings_provider.dart';
import 'package:fatoora/zatca/zatca_doc_service.dart';
import 'package:fatoora/zatca/zatca_invoice_builder.dart';

InvoiceDoc _doc({
  DocType type = DocType.invoice,
  bool draft = false,
  double vat = 15,
  String client = 'مؤسسة الاختبار',
}) => InvoiceDoc(
  docNumber: 'FTR-9001',
  docType: type,
  dateIso: '2026-11-30T08:00:00.000',
  clientName: client,
  currency: 'ر.س',
  vatRate: vat,
  isDraft: draft,
  items: [
    InvoiceItem(
      id: 'i1',
      code: 'C-1',
      type: 'صنف اختبار',
      quantity: 2,
      unitPrice: 50,
    ),
  ],
);

void main() {
  group('أهلية المستند للختم', () {
    test('فاتورة ضريبية غير مسودة بإجمالي موجب: أهلية تامة', () {
      expect(ZatcaDocService.eligibility(_doc()), isNull);
    });

    test('المسودة ترفض برسالة اعتماد واضحة', () {
      final issue = ZatcaDocService.eligibility(_doc(draft: true));
      expect(issue, isNotNull);
      expect(issue!.message, contains('المسودة'));
    });

    test('جدول الجرد وعروض الأسعار ترفض', () {
      expect(
        ZatcaDocService.eligibility(_doc(type: DocType.quotation)),
        isNotNull,
      );
      expect(
        ZatcaDocService.eligibility(_doc(type: DocType.inventory)),
        isNotNull,
      );
    });

    test('الإشعارات الدائنة والمدينة أهلية', () {
      expect(
        ZatcaDocService.eligibility(_doc(type: DocType.creditNote)),
        isNull,
      );
      expect(
        ZatcaDocService.eligibility(_doc(type: DocType.debitNote)),
        isNull,
      );
    });

    test('مستند بلا أصناف يرفض', () {
      final doc = _doc()..items.removeWhere((e) => !e.isEmpty);
      doc.items.clear();
      expect(ZatcaDocService.eligibility(doc), isNotNull);
    });
  });

  group('أهلية بيانات البائع', () {
    test('اسم ورقم ضريبي سعودي صحيح 15 رقماً يبدأ وينتهي بـ3', () {
      final issue = ZatcaDocService.sellerEligibility(
        ZatcaDocService.sellerFrom(
          name: 'مؤسسة النور',
          vatNumber: '310000000000003',
        ),
      );
      expect(issue, isNull);
    });

    test('رقم ضريبي لا يبدأ ولا ينتهي بـ3 يرفض', () {
      final issue = ZatcaDocService.sellerEligibility(
        ZatcaDocService.sellerFrom(
          name: 'مؤسسة النور',
          vatNumber: '310000000000001',
        ),
      );
      expect(issue, isNotNull);
      expect(issue!.message, contains('15 رقماً'));
    });

    test('رقم ضريبي غائب يرفض بوضوح', () {
      final issue = ZatcaDocService.sellerEligibility(
        ZatcaDocService.sellerFrom(name: 'مؤسسة النور', vatNumber: ''),
      );
      expect(issue, isNotNull);
    });
  });

  group('الختم الفعلي وثبات المعرفات', () {
    test('ختم كامل ينتج QR وXML وبصمة وتوقيعاً ويحتفظ بUUID واحد', () async {
      final vault = ZatcaSecretVault.inMemory();
      final key1 = await vault.ensureKey();
      final key2 = await vault.ensureKey();
      expect(key1.d, key2.d);
      final service = const ZatcaDocService();
      final doc = _doc();
      final stamped1 = service.stamp(
        doc: doc,
        seller: ZatcaDocService.sellerFrom(
          name: 'مؤسسة النور',
          vatNumber: '310000000000003',
        ),
        buyer: ZatcaDocService.buyerFrom(doc),
        key: await vault.ensureKey(),
        uuid: '11111111-2222-3333-4444-555555555555',
      );
      expect(stamped1.qrB64, isNotEmpty);
      expect(stamped1.xml, contains('310000000000003'));
      expect(stamped1.xml, contains('11111111-2222-3333-4444-555555555555'));
      expect(stamped1.invoiceHashB64, isNotEmpty);
      expect(stamped1.signatureB64, isNotEmpty);

      // إعادة الختم بنفس UUID: البصمة تتبع المحتوى والمعرف ثابت.
      final stamped2 = service.stamp(
        doc: doc,
        seller: ZatcaDocService.sellerFrom(
          name: 'مؤسسة النور',
          vatNumber: '310000000000003',
        ),
        buyer: ZatcaDocService.buyerFrom(doc),
        key: await vault.ensureKey(),
        uuid: '11111111-2222-3333-4444-555555555555',
      );
      expect(stamped2.invoiceHashB64, stamped1.invoiceHashB64);
      expect(stamped2.qrB64, isNotEmpty);
    });

    test('تطبيق النتيجة على المستند يملأ الحقول ويعيد حالة الإبلاغ', () async {
      final vault = ZatcaSecretVault.inMemory();
      final doc = _doc();
      final stamped = const ZatcaDocService().stamp(
        doc: doc,
        seller: ZatcaDocService.sellerFrom(
          name: 'مؤسسة النور',
          vatNumber: '310000000000003',
        ),
        key: await vault.ensureKey(),
        uuid: 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee',
      );
      doc.zatcaUuid = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee';
      doc.zatcaReportStatus = 'REPORTED';
      doc.zatcaReportAt = '2026-11-30T07:00:00.000Z';
      ZatcaDocService.applyStampResult(doc, stamped, stampedAtIso: 'now');
      expect(doc.isZatcaStamped, isTrue);
      expect(doc.zatcaUuid, 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee');
      expect(doc.zatcaHash, stamped.invoiceHashB64);
      expect(doc.zatcaStampedAt, 'now');
      // الختم الجديد يعيد تعيين الإبلاغ لأن محتوى الفاتورة تغير.
      expect(doc.zatcaReportStatus, isEmpty);
      expect(doc.isZatcaReported, isFalse);
    });

    test('تحديث نتيجة الإبلاغ تُحفظ وتُقرأ بالحالة الموحدة', () {
      final doc = _doc();
      ZatcaDocService.applyReportResult(
        doc,
        'reported',
        '2026-11-30T09:00:00.000Z',
      );
      // الحالة تُطبع للأحرف الكبيرة عند القراءة.
      expect(doc.isZatcaReported, isTrue);
      expect(doc.zatcaReportStatus, 'reported');
    });

    test('ختم مسودة أو بيانات بائع ناقصة يفشل برسالة واضحة', () async {
      final vault = ZatcaSecretVault.inMemory();
      final key = await vault.ensureKey();
      await expectLater(
        () => const ZatcaDocService().stamp(
          doc: _doc(draft: true),
          seller: ZatcaDocService.sellerFrom(
            name: 'مؤسسة النور',
            vatNumber: '310000000000003',
          ),
          key: key,
          uuid: zatcaNewUuid(),
        ),
        throwsStateError,
      );
      await expectLater(
        () => const ZatcaDocService().stamp(
          doc: _doc(),
          seller: ZatcaDocService.sellerFrom(
            name: 'بلا رقم ضريبي',
            vatNumber: '',
          ),
          key: key,
          uuid: zatcaNewUuid(),
        ),
        throwsStateError,
      );
    });
  });

  group('أولوية رمز QR في PDF', () {
    test('المستند المختوم يطبع رمز المرحلة الثانية حصراً', () {
      final doc = _doc()..zatcaQr = 'Phase2SignedBase64==';
      doc.zatcaUuid = '11111111-2222-3333-4444-555555555555';
      final org = const OrgInfo(
        name: 'مؤسسة النور',
        vatNumber: '310000000000003',
      );
      expect(PdfService.qrData(doc, org), 'Phase2SignedBase64==');
    });

    test('غير المختوم يسلك مسار المرحلة الأولى أو الملخص كما هو', () {
      final doc = _doc();
      final org = const OrgInfo(
        name: 'مؤسسة النور',
        vatNumber: '310000000000003',
      );
      final phase1 = PdfService.qrData(doc, org);
      // فاتورة ريال برقم ضريبي صالح: رمز مرحلة أولى TLV بصمة Base64.
      expect(phase1, isNotEmpty);
      expect(phase1, isNot(contains('العميل')));
      // ومنشأة بلا رقم ضريبي: الملخص النصي القديم.
      final summary = PdfService.qrData(doc, const OrgInfo());
      expect(summary, contains('العميل: مؤسسة الاختبار'));
    });
  });

  group('الخزنة الموحدة للمفتاح وCSID', () {
    test('دورة توليد وقراءة وحذف المفتاح', () async {
      final vault = ZatcaSecretVault.inMemory();
      expect(await vault.hasKey(), isFalse);
      final key = await vault.ensureKey();
      expect(key.d.length, 32);
      expect(key.x.length, 32);
      expect(key.y.length, 32);
      expect(await vault.hasKey(), isTrue);
      final reread = await vault.readKey();
      expect(reread.d, key.d);
      await vault.deleteKey();
      expect(await vault.hasKey(), isFalse);
    });

    test('قراءة مفتاح غائب تفشل برسالة توجيهية', () async {
      final vault = ZatcaSecretVault.inMemory();
      expect(
        () => vault.readKey(),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('ولّد مفتاحاً'),
          ),
        ),
      );
    });

    test('دورة كتابة وقراءة وحذف CSID مع رفض الرموز التالفة', () async {
      final vault = ZatcaSecretVault.inMemory();
      expect(await vault.hasCsid(), isFalse);
      await vault.writeCsid('  TCCC-TEST-CSID  ');
      expect(await vault.hasCsid(), isTrue);
      expect(await vault.readCsid(), 'TCCC-TEST-CSID');
      expect(() => vault.writeCsid(''), throwsArgumentError);
      expect(() => vault.writeCsid('سطر\nآخر'), throwsArgumentError);
      await vault.deleteCsid();
      expect(await vault.hasCsid(), isFalse);
      await expectLater(vault.readCsid(), throwsStateError);
    });
  });
}
