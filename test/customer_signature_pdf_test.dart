/// اختبار انحدار: تضمين توقيع العميل في PDF الفاتورة.
///
/// يبني صورة PNG حقيقية بترميز نقي في دارت (IHDR + IDAT zlib عبر
/// ZLibEncoder + IEND مع CRC32 صحيحة — بلا محرك رسم)، يكتبها بمسار
/// مطلق، ويستخدمها في `customerSignature` — ثم يتحقق من أن
/// `buildPdf` ينتج ملفاً سليماً أكبر من نسخة بلا توقيع (الصورة
/// أُضيفت فعلاً)، وأن مساراً تالفاً لا يكسر التوليد أبداً.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/services/pdf_service.dart';

// ---------------------------------------------------------------------------
// ترميز PNG نقي (بلا محرك): كافٍ لفك ترميز pdf package و flutter.
// ---------------------------------------------------------------------------

/// جدول CRC32 القياسي.
List<int> _crcTable() {
  final table = List<int>.filled(256, 0);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1;
    }
    table[n] = c;
  }
  return table;
}

int _crc32(List<int> bytes, List<int> table) {
  var crc = 0xFFFFFFFF;
  for (final b in bytes) {
    crc = table[(crc ^ b) & 0xFF] ^ (crc >>> 8);
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

/// قطعة PNG واحدة: طول + نوع + بيانات + CRC.
List<int> _chunk(String type, List<int> data, List<int> table) {
  final out = BytesBuilder();
  final typeBytes = latin1.encode(type);
  out.add([
    (data.length >>> 24) & 0xFF,
    (data.length >>> 16) & 0xFF,
    (data.length >>> 8) & 0xFF,
    data.length & 0xFF,
  ]);
  out.add(typeBytes);
  out.add(data);
  final crc = _crc32([...typeBytes, ...data], table);
  out.add([
    (crc >>> 24) & 0xFF,
    (crc >>> 16) & 0xFF,
    (crc >>> 8) & 0xFF,
    crc & 0xFF,
  ]);
  return out.toBytes();
}

/// توليد PNG حقيقي (خط أفقي على خلفية بيضاء) بترميز دارت نقي.
Uint8List encodeSignaturePng({int width = 90, int height = 40}) {
  final table = _crcTable();
  final signature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

  // IHDR: عرض، ارتفاع، عمق 8، RGBA، فلترة 0، تداخل بلا.
  final ihdr = BytesBuilder();
  void u32(BytesBuilder sink, int v) => sink.add([
    (v >>> 24) & 0xFF,
    (v >>> 16) & 0xFF,
    (v >>> 8) & 0xFF,
    v & 0xFF,
  ]);
  u32(ihdr, width);
  u32(ihdr, height);
  ihdr.add([8, 6, 0, 0, 0]);

  // IDAT: أسطر بفلتر 0 + خط أسود أفقي في المنتصف.
  final raw = BytesBuilder();
  final midStart = height ~/ 3;
  final midEnd = height - height ~/ 3;
  for (var y = 0; y < height; y++) {
    raw.add([0]); // فلتر لا شيء.
    for (var x = 0; x < width; x++) {
      final inStroke = y >= midStart && y <= midEnd && x >= 8 && x < width - 8;
      if (inStroke) {
        raw.add([0x11, 0x18, 0x27, 0xFF]);
      } else {
        raw.add([0xFF, 0xFF, 0xFF, 0xFF]);
      }
    }
  }
  final compressed = ZLibEncoder().convert(raw.toBytes());

  final png = BytesBuilder()
    ..add(signature)
    ..add(_chunk('IHDR', ihdr.toBytes(), table))
    ..add(_chunk('IDAT', compressed, table))
    ..add(_chunk('IEND', <int>[], table));
  return png.toBytes();
}

/// بناء فاتورة سليمة لبناء PDF منها.
InvoiceDoc buildDoc() => InvoiceDoc(
  docNumber: 'FTR-SIG-1',
  docType: DocType.invoice,
  dateIso: '2026-12-02T10:00:00.000',
  clientName: 'عميل التوقيع',
  currency: 'ر.س',
  vatRate: 15,
  paidAmount: 57.5,
  items: [
    InvoiceItem(
      id: 'i1',
      type: 'أرز بسمتي 5 كجم',
      code: 'D-001',
      quantity: 2,
      unitPrice: 25.0,
      unit: 'كيس',
    ),
  ],
);

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  test('الترميز النقي ينتج PNG بترويسة سليمة وبيانات مضغوطة', () {
    final png = encodeSignaturePng();
    expect(png.lengthInBytes, greaterThan(100));
    expect(png[0], 0x89);
    expect(png[1], 0x50); // P
    expect(png[2], 0x4E); // N
    expect(png[3], 0x47); // G
  });

  test('buildPdf يضمّن صورة التوقيع وينتج ملفاً أكبر من غيره', () async {
    final png = encodeSignaturePng();
    final temp = await Directory.systemTemp.createTemp('sig_pdf_');
    try {
      final file = File('${temp.path}/sig_test.png');
      await file.writeAsBytes(png, flush: true);

      final withSig = buildDoc()..customerSignature = file.absolute.path;
      final bytesWith = await PdfService.buildPdf(withSig);
      expect(bytesWith.lengthInBytes, greaterThan(5000));

      final bytesWithout = await PdfService.buildPdf(buildDoc());
      // إضافة الصورة تزيد الحجم فعلاً (PNG مضغوط لصورة صلبة صغيرة
      // يضيف مئات البايتات كحد أدنى موثوق).
      expect(
        bytesWith.lengthInBytes,
        greaterThan(bytesWithout.lengthInBytes + 200),
        reason: 'الصورة المضمّنة يجب أن تزيد الحجم',
      );
    } finally {
      try {
        await temp.delete(recursive: true);
      } catch (_) {}
    }
  });

  test('مسار توقيع غير موجود لا يكسر التوليد', () async {
    final broken = buildDoc()..customerSignature = 'sig_missing_9.png';
    final bytes = await PdfService.buildPdf(broken);
    expect(bytes.lengthInBytes, greaterThan(5000));
    final base = await PdfService.buildPdf(buildDoc());
    final diff = (bytes.lengthInBytes - base.lengthInBytes).abs();
    expect(diff, lessThan(300), reason: 'بلا صورة الحجم يقارب الأساس');
  });

  test('صورة تالفة (بعد الترويسة) لا تكسر التوليد — تعود بلا صورة', () async {
    // ترويسة PNG سليمة مع بيانات تالفة بعد الترويسة.
    final corrupt = Uint8List.fromList([
      0x89,
      0x50,
      0x4E,
      0x47,
      0x0D,
      0x0A,
      0x1A,
      0x0A,
      ...List<int>.filled(64, 0x00),
    ]);
    final temp = await Directory.systemTemp.createTemp('sig_bad_');
    try {
      final file = File('${temp.path}/bad.png');
      await file.writeAsBytes(corrupt, flush: true);
      final doc = buildDoc()..customerSignature = file.absolute.path;
      final bytes = await PdfService.buildPdf(doc);
      expect(bytes.lengthInBytes, greaterThan(5000));
      final base = await PdfService.buildPdf(buildDoc());
      final diff = (bytes.lengthInBytes - base.lengthInBytes).abs();
      expect(
        diff,
        lessThan(300),
        reason: 'صورة تالفة تُتجاهل ولا تزيد الحجم ولا تكسر الملف',
      );
    } finally {
      try {
        await temp.delete(recursive: true);
      } catch (_) {}
    }
  });
}
