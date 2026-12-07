import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/services/backup_attachments.dart';
import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/services/backup_service.dart';

/// لقطة كاملة بجميع جداول الأعمال (فارغة ما عدا المطلوب).
Map<String, List<Map<String, Object?>>> _fullTables({
  List<String> imagePaths = const [''],
  String signature = '',
}) => {
  for (final t in DbHelper.backupTableNames) t: <Map<String, Object?>>[],
  ..._tables(imagePaths: imagePaths, signature: signature),
};

/// لقطة جداول مصغرة بصف كتالوج بلا صورة وصف فاتورة بتوقيع.
Map<String, List<Map<String, Object?>>> _tables({
  List<String> imagePaths = const [''],
  String signature = '',
}) => {
  'catalog_items': [
    for (var i = 0; i < imagePaths.length; i++)
      {
        'id': i + 1,
        'key': 'D-00${i + 1}',
        'name': 'صنف ${i + 1}',
        'image_path': imagePaths[i],
      },
  ],
  'invoices': [
    {
      'id': 1,
      'doc_number': 'FTR-0001',
      'doc_type': 'invoice',
      'date_iso': '2026-12-01T10:00:00.000',
      'customer_signature': signature,
    },
  ],
};

void main() {
  ownerMarksBackup();
  skippedReported();
  scanPagesBackup();
  group('BackupAttachmentsCollector — الجمع', () {
    test('مفاتيح مطلوبة من الصفوف: صورة الكتالوج وتوقيع الفاتورة', () {
      final keys = BackupAttachmentsCollector.requiredKeys(
        _tables(imagePaths: ['prod_1.jpg'], signature: 'sig_1.png'),
      );
      expect(
        keys,
        containsAll([
          'product_images/prod_1.jpg',
          'customer_signatures/sig_1.png',
        ]),
      );
      // الصفوف بلا مرفقات لا تنتج مفاتيح.
      expect(BackupAttachmentsCollector.requiredKeys(_tables()), isEmpty);
      // مسار مجلد كامل يُختزل للاسم الأساسي.
      final keys2 = BackupAttachmentsCollector.requiredKeys(
        _tables(imagePaths: ['product_images/prod_2.jpg']),
      );
      expect(keys2, ['product_images/prod_2.jpg']);
    });

    test('الجمع يقرأ الملفات الموجودة ويرمزها base64 حتمياً', () async {
      final files = <String, List<int>>{
        'product_images/prod_1.jpg': utf8.encode('JPEG-BYTES-1'),
        'customer_signatures/sig_1.png': utf8.encode('PNG-BYTES'),
      };
      final bundle = await BackupAttachmentsCollector.collect(
        _tables(imagePaths: ['prod_1.jpg'], signature: 'sig_1.png'),
        reader: (key) async => files[key],
      );
      expect(bundle.files.keys.toList()..sort(), [
        'customer_signatures/sig_1.png',
        'product_images/prod_1.jpg',
      ]);
      expect(
        bundle.files['product_images/prod_1.jpg'],
        base64Encode(utf8.encode('JPEG-BYTES-1')),
      );
      expect(bundle.totalBytes, 'JPEG-BYTES-1'.length + 'PNG-BYTES'.length);
      expect(bundle.skipped, isEmpty);
    });

    test('الملف المفقود والفارغ يُتخطى مع سبب — لا فشل ولا كذب', () async {
      final bundle = await BackupAttachmentsCollector.collect(
        _tables(imagePaths: ['prod_missing.jpg']),
        reader: (key) async => null,
      );
      expect(bundle.isEmpty, isTrue);
      expect(
        bundle.skipped['product_images/prod_missing.jpg'],
        'الملف غير موجود',
      );
    });

    test('ملف يتجاوز حد الملف الواحد يُتخطى', () async {
      final big = List<int>.filled(kAttachmentsMaxPerFileBytes + 1, 65);
      final bundle = await BackupAttachmentsCollector.collect(
        _tables(imagePaths: ['prod_big.jpg']),
        reader: (key) async => big,
      );
      expect(bundle.isEmpty, isTrue);
      expect(
        bundle.skipped['product_images/prod_big.jpg'],
        'يتجاوز حد الملف الواحد',
      );
    });

    test('ميزانية الإجمالي توقف الجمع بترتيب حتمي', () async {
      final files = <String, List<int>>{
        'product_images/a.jpg': List<int>.filled(600, 65),
        'product_images/b.jpg': List<int>.filled(600, 66),
      };
      final bundle = await BackupAttachmentsCollector.collect(
        _tables(imagePaths: ['a.jpg', 'b.jpg']),
        reader: (key) async => files[key],
        maxTotalBytes: 1000,
      );
      // أ مُجمعاً (600) و b تُرك (1200 > 1000).
      expect(bundle.files.keys, ['product_images/a.jpg']);
      expect(bundle.totalBytes, 600);
      expect(bundle.skipped['product_images/b.jpg'], 'تجاوز الإجمالي المسموح');
    });

    test('مفاتيح غير آمنة تُرفض: اجتياز مسار أو مجلد غريب أو مخفي', () async {
      expect(
        BackupAttachmentsCollector.isValidKey('product_images/../db.sqlite'),
        isFalse,
      );
      expect(
        BackupAttachmentsCollector.isValidKey('secret_folder/x.jpg'),
        isFalse,
      );
      expect(
        BackupAttachmentsCollector.isValidKey('product_images/.hidden'),
        isFalse,
      );
      expect(
        BackupAttachmentsCollector.isValidKey('product_images/ح.jpg'),
        isFalse,
        reason: 'الاسم الآمن لاتيني/أرقام فقط كما تكتبه الخدمتان',
      );
      expect(
        BackupAttachmentsCollector.isValidKey('product_images/prod_1.jpg'),
        isTrue,
      );
    });
  });

  group('BackupAttachmentsRestorer — الاستعادة', () {
    test('كتابة المرفقات الصالحة عبر الكاتب المحقون', () async {
      final written = <String, List<int>>{};
      final count = await BackupAttachmentsRestorer.restore({
        'product_images/prod_1.jpg': base64Encode([1, 2, 3]),
        'customer_signatures/sig_1.png': base64Encode([4, 5]),
      }, writer: (key, bytes) async => written[key] = bytes);
      expect(count, 2);
      expect(written['product_images/prod_1.jpg'], [1, 2, 3]);
      expect(written['customer_signatures/sig_1.png'], [4, 5]);
    });

    test('مفاتيح غير آمنة وترميز تالف تُتخطى ولا تُفشل الاستعادة', () async {
      final written = <String, List<int>>{};
      final count = await BackupAttachmentsRestorer.restore({
        'product_images/../evil': base64Encode([1]),
        'evil_folder/x': base64Encode([1]),
        'product_images/broken.png': 'ليس base64!!',
        'product_images/good.png': base64Encode([9]),
      }, writer: (key, bytes) async => written[key] = bytes);
      expect(count, 1);
      expect(written.keys, ['product_images/good.png']);
    });

    test('خريطة فارغة = صفر كتابة بلا استثناء', () async {
      final count = await BackupAttachmentsRestorer.restore(
        const {},
        writer: (key, bytes) async {},
      );
      expect(count, 0);
    });
  });

  group('التكامل مع صيغة النسخة الاحتياطية', () {
    test('buildFullBackupJson بمرفقات يضيف مفتاح attachments', () {
      final json = BackupService.buildFullBackupJson(
        _fullTables(imagePaths: ['prod_1.jpg']),
        defaultCurrency: 'ر.س',
        attachments: {'product_images/prod_1.jpg': 'QUJD'},
      );
      expect(json['attachments'], {'product_images/prod_1.jpg': 'QUJD'});
      // بلا مرفقات لا يظهر المفتاح أصلاً (توافق تام مع القديم).
      final plain = BackupService.buildFullBackupJson(
        _fullTables(),
        defaultCurrency: 'ر.س',
      );
      expect(plain.containsKey('attachments'), isFalse);
    });

    test('parseBackup يقرأ المرفقات من نسخة كاملة ويتسامح مع غيابها', () {
      final withAtt = const JsonEncoder().convert(
        BackupService.buildFullBackupJson(
          _fullTables(imagePaths: ['prod_1.jpg']),
          defaultCurrency: 'ر.س',
          attachments: {'product_images/prod_1.jpg': 'QUJD', 'bad/key': 'QUJD'},
        ),
      );
      final data = BackupService.parseBackup(withAtt);
      expect(data.hasFullSnapshot, isTrue);
      // المفتاح غير الآمن يُرفض عند التحليل فلا يدخل الخريطة.
      expect(data.attachments, {'product_images/prod_1.jpg': 'QUJD'});

      final withoutAtt = const JsonEncoder().convert(
        BackupService.buildFullBackupJson(
          _fullTables(),
          defaultCurrency: 'ر.س',
        ),
      );
      final data2 = BackupService.parseBackup(withoutAtt);
      expect(data2.attachments, isEmpty);
    });
  });
}

void ownerMarksBackup() {
  test(
    'توقيع وختم المالك يدخلان النسخة ويُستعادان، وغيرهما من المجلد يُرفض',
    () async {
      final files = <String, List<int>>{
        'owner_marks/owner_signature.png': [1, 2, 3],
        'owner_marks/owner_stamp.png': [4, 5],
      };
      final b = await BackupAttachmentsCollector.collect(
        const {},
        reader: (k) async => files[k],
      );
      expect(b.files.keys.toSet(), files.keys.toSet());
      expect(b.skipped, isEmpty);
      expect(
        BackupAttachmentsCollector.isValidKey('owner_marks/evil.png'),
        isFalse,
      );
      final written = <String, List<int>>{};
      final n = await BackupAttachmentsRestorer.restore(
        b.files,
        writer: (k, bytes) async => written[k] = bytes,
      );
      expect(n, 2);
      expect(written['owner_marks/owner_stamp.png'], [4, 5]);
      final none = await BackupAttachmentsCollector.collect(
        const {},
        reader: (k) async => null,
      );
      expect(none.files, isEmpty);
      expect(none.skipped, isEmpty);
    },
  );
}

void scanPagesBackup() {
  test('صفحات المستندات الممسوحة تدخل مفاتيح المرفقات', () async {
    final tables = <String, List<Map<String, Object?>>>{
      'scans': [
        {'pages_json': '["a1.jpg","/x/y/a2.jpg"]'},
        {'pages_json': 'تالف'},
      ],
    };
    expect(BackupAttachmentsCollector.requiredKeys(tables), [
      'product_images/a1.jpg',
      'product_images/a2.jpg',
    ]);
    final b = await BackupAttachmentsCollector.collect(
      tables,
      reader: (k) async => k.startsWith('product_images/') ? [1, 2] : null,
    );
    expect(b.files.length, 2);
  });
}

void skippedReported() {
  test('الملفات الكبيرة تظهر في skipped ليُنبَّه المستخدم', () async {
    final tables = <String, List<Map<String, Object?>>>{
      'catalog_items': [
        {'image_path': 'big.jpg'},
      ],
    };
    final big = List<int>.filled(kAttachmentsMaxPerFileBytes + 1, 1);
    final b = await BackupAttachmentsCollector.collect(
      tables,
      reader: (k) async => k.startsWith('product_images/') ? big : null,
    );
    expect(b.files, isEmpty);
    expect(b.skipped.keys, ['product_images/big.jpg']);
  });
}
