import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/services/signature_service.dart';

/// PNG حقيقي 1×1 (بيكسل شفاف) — يمر حارس الترويسة ويُفك في PDF.
final Uint8List kTinyPng = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, // ترويسة PNG.
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, // طول IHDR.
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, // 1×1.
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, // 8bit RGBA.
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41, // IDAT بداية.
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4,
  0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, // IEND.
  0xAE, 0x42, 0x60, 0x82,
]);

void main() {
  Directory? tempRoot;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('sig_test_');
    SignatureService.setBaseDirOverrideForTesting(tempRoot);
  });

  tearDown(() async {
    SignatureService.setBaseDirOverrideForTesting(null);
    try {
      await tempRoot?.delete(recursive: true);
    } catch (_) {}
  });

  group('SignatureService — الحفظ والقراءة', () {
    test('savePng يحفظ PNG ويعيد اسم ملف نسبي بلا مجلد', () async {
      final path = await SignatureService.savePng(kTinyPng);
      // الاسم النسبي فقط — يُحل عبر مجلد التوقيعات (نمط صور المنتجات).
      expect(path, startsWith('sig_'));
      expect(path, endsWith('.png'));
      expect(path.contains('/'), isFalse);
      final file = await SignatureService.resolveFile(path);
      expect(file, isNotNull);
      final loaded = await file!.readAsBytes();
      expect(loaded.length, kTinyPng.length);
    });

    test('loadBytes يعيد البايتات نفسها من المسار النسبي', () async {
      final path = await SignatureService.savePng(kTinyPng);
      final bytes = await SignatureService.loadBytes(path);
      expect(bytes, isNotNull);
      expect(bytes!.length, kTinyPng.length);
    });

    test('المسار المطلق الموجود يُقبل (حالات ترقية واختبارات)', () async {
      final abs = await SignatureService.savePng(kTinyPng);
      final file = await SignatureService.resolveFile(abs);
      final bytes = await SignatureService.loadBytes(file!.absolute.path);
      expect(bytes, isNotNull);
    });

    test('مسار فارغ أو ملف مفقود يعود null بلا استثناء', () async {
      expect(await SignatureService.resolveFile(''), isNull);
      expect(await SignatureService.loadBytes(''), isNull);
      expect(await SignatureService.loadBytes('sig_missing.png'), isNull);
    });
  });

  group('SignatureService — الحراسة', () {
    test('غير PNG يُرفض برسالة صريحة', () async {
      final jpegish = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);
      expect(() => SignatureService.savePng(jpegish), throwsArgumentError);
    });

    test('البايتات الفارغة تُرفض', () async {
      expect(
        () => SignatureService.savePng(Uint8List(0)),
        throwsArgumentError,
      );
    });

    test('الحجم الأكبر من الحد المعلن يُرفض', () async {
      final big = Uint8List(kMaxSignatureBytes + 1)
        ..[0] = 0x89
        ..[1] = 0x50
        ..[2] = 0x4E
        ..[3] = 0x47
        ..[4] = 0x0D
        ..[5] = 0x0A
        ..[6] = 0x1A
        ..[7] = 0x0A;
      expect(() => SignatureService.savePng(big), throwsArgumentError);
    });
  });

  group('SignatureService — الحذف', () {
    test('deleteIfPossible يحذف الملف ولا يفشل على مفقود', () async {
      final path = await SignatureService.savePng(kTinyPng);
      final file = await SignatureService.resolveFile(path);
      expect(file, isNotNull);
      await SignatureService.deleteIfPossible(path);
      expect(await SignatureService.resolveFile(path), isNull);
      // حذف مسار غير موجود لا يُثار خطأ.
      await SignatureService.deleteIfPossible(path);
    });
  });

  group('InvoiceDoc — حقل التوقيع', () {
    test('الافتراضي فارغ ودورة toMap/fromMap تحفظ المسار', () {
      final doc = InvoiceDoc(
        docNumber: 'FTR-1',
        dateIso: '2026-12-01T10:00:00.000',
      );
      expect(doc.customerSignature, '');
      final map = doc.toMap(nowIso: '2026-12-02T00:00:00.000');
      // الفارغ لا يُكتب أصلاً — الخريطة تقبلها أي جدول قديم.
      expect(map.containsKey('customer_signature'), isFalse);
      doc.customerSignature = 'sig_1.png';
      final map2 = doc.toMap(nowIso: '2026-12-02T00:00:00.000');
      expect(map2['customer_signature'], 'sig_1.png');
      final back = InvoiceDoc.fromMap(Map<String, Object?>.from(map2), []);
      expect(back.customerSignature, 'sig_1.png');
    });

    test('قراءة متسامحة: صف قديم بلا عمود يعود فارغاً لا يُكسر', () {
      final back = InvoiceDoc.fromMap({
        'doc_number': 'FTR-2',
        'date_iso': '2026-12-01T10:00:00.000',
        'paid_amount': 100.0,
      }, []);
      expect(back.customerSignature, '');
    });
  });
}
