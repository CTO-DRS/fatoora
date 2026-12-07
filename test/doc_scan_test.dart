import 'dart:io';
import 'dart:typed_data';

import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/models/scan_record.dart';
import 'package:fatoora/scanning/doc_image.dart';
import 'package:fatoora/scanning/document_kind.dart';
import 'package:fatoora/scanning/scan_pdf.dart';
import 'package:fatoora/scanning/scanned_doc.dart';
import 'package:fatoora/scanning/zatca_qr.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// ورقة بيضاء بنص رمادي على طاولة داكنة.
Uint8List _photo({int w = 800, int h = 1000}) {
  final im = img.Image(width: w, height: h);
  for (final p in im) {
    final inPaper = p.x > 120 && p.x < w - 120 && p.y > 150 && p.y < h - 150;
    var v = inPaper ? 215 : 60;
    if (inPaper && p.y % 40 < 6 && p.x > 200 && p.x < w - 200) v = 90;
    p
      ..r = v
      ..g = v
      ..b = v;
  }
  return Uint8List.fromList(img.encodeJpg(im, quality: 92));
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  tearDown(DbHelper.clearInstanceForTesting);

  test('القص التلقائي يزيل الطاولة ويبقي الورقة', () {
    final out = DocImage.prepare(_photo())!;
    final r = img.decodeImage(out)!;
    expect(r.width, lessThan(700));
    expect(r.height, lessThan(900));
    expect(r.width, greaterThan(500));
    // الورقة تقترب من الأبيض بعد التنظيف.
    final c = r.getPixel(12, r.height ~/ 2);
    expect(c.r, greaterThan(200));
  });

  test('صورة بلا فرق بين الورقة والخلفية لا تُقصّ، ولا تكبير', () {
    final flat = img.Image(
      width: 300,
      height: 400,
      backgroundColor: img.ColorRgb8(180, 180, 180),
    );
    final out = img.decodeImage(
      DocImage.prepare(Uint8List.fromList(img.encodePng(flat)))!,
    )!;
    expect([out.width, out.height], [300, 400]);
  });

  test('الرمادي يعطي قنوات متساوية؛ وتالف يعيد null', () {
    final g = img.decodeImage(
      DocImage.prepare(_photo(), mode: DocScanMode.gray)!,
    )!;
    final p = g.getPixel(g.width ~/ 2, g.height ~/ 3);
    expect((p.r - p.g).abs(), lessThan(6));
    expect(DocImage.prepare(Uint8List.fromList([1, 2, 3])), isNull);
  });

  test('ScannedDoc من JSON الخادم + دمج ZATCA يتقدم على القراءة', () {
    final d = ScannedDoc.fromJson({
      'doc_type': 'invoice',
      'text': 'abc',
      'fields': {'vendor': 'مورد غلط', 'total': 100, 'date': '2026-01-01'},
      'items': [
        {'name': 'سكر', 'qty': 2, 'price': 5},
        {'name': ''},
      ],
    });
    expect(d.kind, DocKind.invoice);
    expect(d.items.length, 1);
    final z = ZatcaQr.decode(
      ZatcaQr.encode(
        seller: 'النور',
        vatNumber: '310122393500003',
        timestamp: '2026-12-01T10:30:00Z',
        total: '115.00',
        vat: '15.00',
      ),
    )!;
    final m = d.withZatca(z);
    expect(m.vendor, 'النور');
    expect(m.total, 115);
    expect(m.subtotal, 100);
    expect(m.dateIso, '2026-12-01');
    expect(m.items.length, 1);
  });

  test('PDF: صفحة لكل صورة وبصيغة PDF صالحة', () async {
    final pdf = await ScanPdf.build([_photo(), _photo()], title: 't');
    expect(String.fromCharCodes(pdf.sublist(0, 5)), '%PDF-');
    final s = String.fromCharCodes(pdf);
    expect(RegExp(r'/Type\s*/Page\b').allMatches(s).length, 2);
  });

  test(
    'قاعدة البيانات: حفظ المسح وربطه بسجل وحذفه، والنسخ الاحتياطي يشمله',
    () async {
      final db = await DbHelper.openForTesting(
        path:
            '${Directory.systemTemp.path}/fatoora_scan_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      expect(DbHelper.backupTableNames, contains('scans'));
      final saved = await db.saveScan(
        ScanRecord(
          createdAtIso: '2026-12-07T10:00:00',
          kind: 'invoice',
          title: 'فاتورة النور',
          text: 'نص',
          fields: {'total': 115.0},
          pages: ['prod_1.jpg', 'prod_2.jpg'],
        ),
      );
      expect(saved.id, isNotNull);
      var all = await db.getScans();
      expect(all.single.pages.length, 2);
      expect(all.single.fields['total'], 115.0);
      await db.saveScan(saved.copyWith(linkedType: 'invoice', linkedId: 7));
      expect((await db.getScans(linkedType: 'invoice', linkedId: 7)).length, 1);
      expect((await db.getScans(linkedType: 'invoice', linkedId: 8)).length, 0);
      final snap = await db.readBackupSnapshot();
      expect(snap['scans'], hasLength(1));
      await db.deleteScan(saved.id!);
      all = await db.getScans();
      expect(all, isEmpty);
    },
  );
}
