import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// حفظ ملفات التطبيق (PDF، نسخ احتياطي، CSV) في ذاكرة الهاتف داخل
/// مجلدات مستقلة يمكن الوصول إليها من إدارة الملفات ثم مشاركتها
/// عبر واتساب أو غيره.
class FileService {
  FileService._();

  /// يحفظ الملف داخل مجلد فرعي مسمى ويعيد المسار الكامل.
  ///
  /// التخزين الخارجي الخاص بالتطبيق هو الافتراضي، وإن تعذر
  /// فسيُحفظ في مجلد مستندات التطبيق الداخلي.
  static Future<String> saveBytes(
    Uint8List bytes,
    String fileName, {
    String folder = 'Fatoora_Files',
  }) async {
    Directory baseDir;
    try {
      baseDir =
          (await getExternalStorageDirectory()) ??
          (await getApplicationDocumentsDirectory());
    } catch (_) {
      baseDir = await getApplicationDocumentsDirectory();
    }
    final dir = Directory(p.join(baseDir.path, folder));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final file = File(p.join(dir.path, fileName));
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  /// حفظ ملف PDF داخل مجلد Fatoora_PDF.
  static Future<String> savePdfBytes(Uint8List bytes, String fileName) =>
      saveBytes(bytes, fileName, folder: 'Fatoora_PDF');

  /// حفظ نسخة احتياطية داخل مجلد Fatoora_Backup.
  static Future<String> saveBackupBytes(Uint8List bytes, String fileName) =>
      saveBytes(bytes, fileName, folder: 'Fatoora_Backup');

  /// مجلد النسخ الاحتياطي مع إنشائه إن لم يكن موجوداً — يستخدمه
  /// التشغيل التلقائي لسرد النسخ القديمة وحذف ما فات من الاحتفاظ.
  static Future<Directory> backupFolder() async {
    Directory baseDir;
    try {
      baseDir =
          (await getExternalStorageDirectory()) ??
          (await getApplicationDocumentsDirectory());
    } catch (_) {
      baseDir = await getApplicationDocumentsDirectory();
    }
    final dir = Directory(p.join(baseDir.path, 'Fatoora_Backup'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// أسماء ملفات النسخ التلقائية الموجودة حالياً في مجلد النسخ
  /// (بلا مسارات — الانتقاء النقي يتم بالاسم). فشل السرد يعود قائمة فارغة.
  static Future<List<String>> listAutoBackupNames() async {
    try {
      final dir = await backupFolder();
      return await dir
          .list()
          .where((e) => e is File)
          .map((e) => p.basename(e.path))
          .toList();
    } catch (_) {
      return const <String>[];
    }
  }

  /// حذف ملف بمساره الكامل — يفشل بصمت (الحذف اجتهادي لا يوقف النسخة الجديدة).
  static Future<void> deleteFileIfPossible(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {
      // تجاهل — الاحتفاظ القديم لا يجب أن يكسر النسخ الجديد.
    }
  }
}

/// حماية حقن صيغ CSV (CSV Injection / Formula Injection).
///
/// أي قيمة تبدأ بـ = + - @ أو تحوي فاصلة منقوطة مع أمر قد تُنفذ عند
/// فتح الملف في Excel. الحماية: بادئة ' قبل القيم الخطرة، وتطويب
/// علامات الاقتباس والفواصل داخل القيم.
class CsvGuard {
  CsvGuard._();

  /// أحرف البداية الخطرنة.
  static const String _dangerous = '=+-@\t\r';

  /// تطويب قيمة واحدة (نقية قابلة للاختبار).
  static String sanitize(String value) {
    var v = value;
    // إزالة الأحرف التحكمية عدا الأسطر الجديدة داخل الخلية.
    v = v.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');
    if (v.isNotEmpty && _dangerous.contains(v[0])) {
      // بادئة اقتباس أحادي تمنع تفسيرها كصيغة.
      v = "'$v";
    }
    // تطويب الاقتباس المزدوج.
    v = v.replaceAll('"', '""');
    return v;
  }

  /// بناء سطر CSV كامل من قائمة قيم (نقية قابلة للاختبار).
  static String row(List<Object?> cells) {
    return [
      for (final c in cells)
        c == null ? '' : sanitize(c.toString()),
    ].map((v) => v.contains(',') || v.contains('"') ? '"$v"' : v).join(',');
  }

  /// هل القيمة تبدو خطرنة (للعرض في فحص الصحة)؟
  static bool isDangerous(String value) {
    final v = value.trim();
    return v.isNotEmpty && _dangerous.contains(v[0]);
  }
}
