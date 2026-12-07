/// مرفقات النسخة الاحتياطية: صور المنتجات وتوقيعات العملاء.
///
/// إغلاق البند المؤجل من الدفعة 1 — النسخة الاحتياطية JSON كانت
/// تحفظ `image_path` في صفوف الكتالوج دون ملفات الصور نفسها، فتفقد
/// الصور عند الاستعادة على جهاز آخر. الآن يُجمع الملفات الموجودة
/// فعلاً ويُرمّزها base64 داخل مفتاح `attachments` في النسخة (مفتاح
/// إضافي اختياري: الإصدارات القديمة تتجاهله، والقديم من جديد يستفيد
/// منه عند الاستعادة)، وتُكتب على القرص عند الاستعادة.
///
/// الحراسة: إجمالي محدود (16 ميجابايت: صور المنتجات وصفحات المسح) وحد لكل ملف (3 ميجابايت) حتى
/// لا تتضخم النسخة، وأسماء المفاتيح مقيدة بمجلدي الصور والتوقيعات
/// بباسم آمنة بلا اجتياز مسارات، وقارئ/كاتب قابلان للحقن للاختبارات.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// مجلد صور المنتجات داخل مفتاح المرفقات.
const String kAttachmentProductImages = 'product_images';

/// مجلد توقيعات العملاء داخل مفتاح المرفقات.
const String kAttachmentCustomerSignatures = 'customer_signatures';

/// مجلد توقيع/ختم المالك (يُنسخ دائماً إن وُجد، لا ترتبط بصفوف الجداول).
const String kAttachmentOwnerMarks = 'owner_marks';

/// ملفا توقيع وختم المالك (ثابتا الاسم).
const List<String> kOwnerMarkFiles = [
  'owner_marks/owner_signature.png',
  'owner_marks/owner_stamp.png',
];

/// أقصى إجمالي للمرفقات في نسخة واحدة (16 ميجابايت: صور المنتجات وصفحات المسح).
const int kAttachmentsMaxTotalBytes = 16 * 1024 * 1024;

/// أقصى حجم لملف مرفق واحد (3 ميجابايت).
const int kAttachmentsMaxPerFileBytes = 3 * 1024 * 1024;

/// نمط الاسم الآمن داخل المجلد (بلا فواصل ولا نقاط اجتياز).
final RegExp _safeBaseName = RegExp(r'^[A-Za-z0-9._\-]{1,120}$');

/// قارئ بايتات ملف قابل للحقن (الاختبارات تمرر ملفات وهمية).
typedef AttachmentReader = Future<List<int>?> Function(String key);

/// كاتب ملف مرفق قابل للحقن.
typedef AttachmentWriter = Future<void> Function(String key, List<int> bytes);

/// نتيجة الجمع: مفتاح → base64، وقائمة ما تُرك (تشخيص بلا كذب).
class AttachmentBundle {
  const AttachmentBundle({
    required this.files,
    required this.skipped,
    required this.totalBytes,
  });

  /// مفتاح `مجلد/اسم` → base64.
  final Map<String, String> files;

  /// المفاتيح التي تُركت مع سبب موجز (للتشخيص والاختبارات).
  final Map<String, String> skipped;

  /// إجمالي بايتات الملفات الجُمعت قبل الترميز.
  final int totalBytes;

  bool get isEmpty => files.isEmpty;
}

/// جمع مرفقات النسخة الاحتياطية — دوال ثابتة حتمية بترتيب مسح ثابت.
class BackupAttachmentsCollector {
  BackupAttachmentsCollector._();

  /// استخراج مفاتيح المرفقات المطلوبة من لقطة الجداول:
  /// `image_path` في catalog_items و`customer_signature` في invoices.
  /// الترتيب حتمي: صفوف الجداول بترتيبها، والعمودان بترتيب ثابت.
  static List<String> requiredKeys(
    Map<String, List<Map<String, Object?>>> tables,
  ) {
    final keys = <String>[];
    for (final row in tables['catalog_items'] ?? const []) {
      final v = '${row['image_path'] ?? ''}'.trim();
      if (v.isNotEmpty) keys.add('$kAttachmentProductImages/${p.basename(v)}');
    }
    for (final row in tables['invoices'] ?? const []) {
      final v = '${row['customer_signature'] ?? ''}'.trim();
      if (v.isNotEmpty) {
        keys.add('$kAttachmentCustomerSignatures/${p.basename(v)}');
      }
    }
    // صفحات المستندات الممسوحة (تُحفظ في مجلد الصور نفسه).
    for (final row in tables['scans'] ?? const []) {
      try {
        final d = jsonDecode('${row['pages_json'] ?? '[]'}');
        if (d is List) {
          for (final pg in d) {
            final v = '$pg'.trim();
            if (v.isNotEmpty) {
              keys.add('$kAttachmentProductImages/${p.basename(v)}');
            }
          }
        }
      } catch (_) {}
    }
    return keys;
  }

  /// جمع الملفات الموجودة فعلاً ضمن الحدود المعلنة — الترتيب حتمي
  /// (مفاتيح مرتبة) فيعطي نفس اللقطة نفس المرفقات بايتاً بايتاً.
  static Future<AttachmentBundle> collect(
    Map<String, List<Map<String, Object?>>> tables, {
    AttachmentReader? reader,
    int maxTotalBytes = kAttachmentsMaxTotalBytes,
    int maxPerFile = kAttachmentsMaxPerFileBytes,
  }) async {
    final read = reader ?? _defaultReader;
    final files = <String, String>{};
    final skipped = <String, String>{};
    var total = 0;
    final keys = requiredKeys(tables)..sort();
    for (final key in keys) {
      if (files.containsKey(key)) continue; // تكرار طبيعي بين الصفوف.
      if (!isValidKey(key)) {
        skipped[key] = 'اسم غير آمن';
        continue;
      }
      final bytes = await read(key);
      if (bytes == null || bytes.isEmpty) {
        skipped[key] = 'الملف غير موجود';
        continue;
      }
      if (bytes.length > maxPerFile) {
        skipped[key] = 'يتجاوز حد الملف الواحد';
        continue;
      }
      if (total + bytes.length > maxTotalBytes) {
        skipped[key] = 'تجاوز الإجمالي المسموح';
        continue;
      }
      files[key] = base64Encode(bytes);
      total += bytes.length;
    }
    // توقيع/ختم المالك: يُضافان إن وُجدا (بلا تسجيل «غير موجود» حين لا يوجدان).
    for (final key in kOwnerMarkFiles) {
      final bytes = await read(key);
      if (bytes == null || bytes.isEmpty) continue;
      if (bytes.length > maxPerFile || total + bytes.length > maxTotalBytes) {
        skipped[key] = 'يتجاوز الحد المسموح';
        continue;
      }
      files[key] = base64Encode(bytes);
      total += bytes.length;
    }
    return AttachmentBundle(files: files, skipped: skipped, totalBytes: total);
  }

  /// صلاحية المفتاح: مجلد معروف + اسم أساسي آمن بلا اجتياز مسارات.
  static bool isValidKey(String key) {
    final parts = key.split('/');
    if (parts.length != 2) return false;
    final folder = parts[0];
    final name = parts[1];
    final folderOk =
        folder == kAttachmentProductImages ||
        folder == kAttachmentCustomerSignatures ||
        (folder == kAttachmentOwnerMarks && kOwnerMarkFiles.contains(key));
    return folderOk &&
        _safeBaseName.hasMatch(name) &&
        !name.startsWith('.') &&
        !name.contains('..');
  }

  /// القارئ الافتراضي: يحل المفتاح إلى مجلد صور المنتجات أو التوقيعات
  /// في ذاكرة التطبيق نفسها التي تكتبها الخدمتان — أي فشل يعود null.
  static Future<List<int>?> _defaultReader(String key) async {
    try {
      final parts = key.split('/');
      final base = await _appBaseDir();
      final file = File(p.join(base.path, parts[0], parts[1]));
      if (!await file.exists()) return null;
      return await file.readAsBytes();
    } catch (_) {
      return null;
    }
  }
}

/// استعادة المرفقات: كتابة الملفات في مجلديها بعد فك الترميز.
class BackupAttachmentsRestorer {
  BackupAttachmentsRestorer._();

  /// كتابة كل مرفق صالح — المفاتيح غير الآمنة تُتخطى صامتاً، وكل
  /// فشل كتابة لملف واحد لا يوقف البقية. يعيد عدد الملفات المكتوبة.
  static Future<int> restore(
    Map<String, String> attachments, {
    AttachmentWriter? writer,
  }) async {
    final write = writer ?? _defaultWriter;
    var written = 0;
    final keys = attachments.keys.toList()..sort();
    for (final key in keys) {
      if (!BackupAttachmentsCollector.isValidKey(key)) continue;
      final b64 = attachments[key];
      if (b64 == null || b64.isEmpty) continue;
      List<int> bytes;
      try {
        bytes = base64Decode(b64);
      } catch (_) {
        continue; // ترميز تالف — يُتخطى.
      }
      try {
        await write(key, bytes);
        written++;
      } catch (_) {
        // فشل ملف واحد لا يوقف الاستعادة.
      }
    }
    return written;
  }

  /// الكاتب الافتراضي: يكتب في مجلدات التطبيق نفسها.
  static Future<void> _defaultWriter(String key, List<int> bytes) async {
    final parts = key.split('/');
    final base = await _appBaseDir();
    final dir = Directory(p.join(base.path, parts[0]));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final file = File(p.join(dir.path, parts[1]));
    await file.writeAsBytes(bytes, flush: true);
  }
}

/// الدليل الجذري المشترك للمرفقات على الجهاز.
Future<Directory> _appBaseDir() async {
  try {
    return (await getExternalStorageDirectory()) ??
        (await getApplicationDocumentsDirectory());
  } catch (_) {
    return getApplicationDocumentsDirectory();
  }
}
