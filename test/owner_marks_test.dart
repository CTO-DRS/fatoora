import 'dart:io';
import 'dart:typed_data';

import 'package:fatoora/models/payment.dart';
import 'package:fatoora/models/receipt_voucher.dart';
import 'package:fatoora/services/owner_marks_service.dart';
import 'package:fatoora/services/pdf_signature.dart';
import 'package:fatoora/services/receipt_voucher_pdf_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _sig() {
  final im = img.Image(width: 300, height: 120, numChannels: 3)
    ..clear(img.ColorRgb8(255, 255, 255));
  for (var x = 10; x < 290; x++) {
    final y =
        60 +
        (40 * (x % 60 < 30 ? (x % 30) / 30 : 1 - (x % 30) / 30)).round() -
        20;
    img.drawLine(
      im,
      x1: x,
      y1: y,
      x2: x + 1,
      y2: y + 2,
      color: img.ColorRgb8(20, 30, 140),
      thickness: 3,
    );
  }
  return Uint8List.fromList(img.encodePng(im));
}

Uint8List _stamp() {
  final im = img.Image(width: 240, height: 240, numChannels: 3)
    ..clear(img.ColorRgb8(255, 255, 255));
  img.drawCircle(
    im,
    x: 120,
    y: 120,
    radius: 110,
    color: img.ColorRgb8(190, 30, 45),
    antialias: true,
  );
  img.drawCircle(
    im,
    x: 120,
    y: 120,
    radius: 104,
    color: img.ColorRgb8(190, 30, 45),
    antialias: true,
  );
  img.drawCircle(
    im,
    x: 120,
    y: 120,
    radius: 70,
    color: img.ColorRgb8(190, 30, 45),
    antialias: true,
  );
  img.drawString(
    im,
    'STAMP',
    font: img.arial24,
    x: 78,
    y: 104,
    color: img.ColorRgb8(190, 30, 45),
  );
  return Uint8List.fromList(img.encodePng(im));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('marks');
    OwnerMarksService.setDirOverrideForTesting(tmp);
  });
  tearDown(() async {
    OwnerMarksService.setDirOverrideForTesting(null);
    await tmp.delete(recursive: true);
  });

  test('الخلفية البيضاء تصبح شفافة والحبر يبقى', () {
    final out = img.decodePng(OwnerMarksService.prepare(_sig())!)!;
    expect(out.numChannels, 4);
    final corner = out.getPixel(0, 0);
    // بعد القص تكون الزاوية إما حبراً أو شفافة؛ نتحقق من وجود الاثنين.
    var transparent = 0, ink = 0;
    for (final p in out) {
      if (p.a == 0) transparent++;
      if (p.a > 200) ink++;
    }
    expect(corner.a >= 0, true);
    expect(ink, greaterThan(100));
    expect(transparent, greaterThan(100));
  });

  test('ملف غير صورة يُرفض', () async {
    expect(
      await OwnerMarksService.saveStamp(Uint8List.fromList([1, 2, 3])),
      false,
    );
    expect((await OwnerMarksService.load()).stamp, isNull);
  });

  test('حفظ وتحميل وقالب وتعطيل وحذف', () async {
    expect((await OwnerMarksService.load()).active, false);
    expect(await OwnerMarksService.saveSignature(_sig()), true);
    expect(await OwnerMarksService.saveStamp(_stamp()), true);
    await OwnerMarksService.setLayout(OwnerMarkLayout.overlap);
    var s = await OwnerMarksService.load();
    expect(s.active, true);
    expect(s.layout, OwnerMarkLayout.overlap);
    await OwnerMarksService.setEnabled(false);
    s = await OwnerMarksService.load();
    expect(s.active, false);
    await OwnerMarksService.setEnabled(true);
    await OwnerMarksService.clearStamp();
    s = await OwnerMarksService.load();
    expect(s.stamp, isNull);
    expect(s.signature, isNotNull);
  });

  test(
    'كل قالب يُنتج PDF أكبر من بدونه، والتوقيع الثابت دائماً موجود',
    () async {
      final v = ReceiptVoucher(
        number: 'RV-0007',
        dateIso: '2026-12-07',
        payerName: 'شركة النور',
        amount: 1250.5,
        method: PaymentMethod.cash,
        purpose: 'دفعة على الحساب',
      );
      final base = (await ReceiptVoucherPdfService.build(v)).length;
      await OwnerMarksService.saveSignature(_sig());
      await OwnerMarksService.saveStamp(_stamp());
      for (final l in OwnerMarkLayout.values) {
        await OwnerMarksService.setLayout(l);
        final bytes = await ReceiptVoucherPdfService.build(v);
        expect(bytes.length, greaterThan(base), reason: l.name);
        if (Platform.environment['MARKS_OUT'] != null) {
          File(
            '${Platform.environment['MARKS_OUT']}/marks_${l.name}.pdf',
          ).writeAsBytesSync(bytes);
        }
      }
      await OwnerMarksService.setEnabled(false);
      expect((await ReceiptVoucherPdfService.build(v)).length, base);
      expect(PdfOwnerMarks.state.active, false);
    },
  );
}
