/// خدمة توقيع العميل — حفظ صور التوقيع PNG محلياً بمسارات نسبية.
///
/// نفس نمط خدمة صور المنتجات: اسم الملف النسبي يُخزَّن في قاعدة
/// البيانات (عمود customer_signature على الفواتير بعد ترحيل v19)
/// ويُحل إلى ملف عند العرض، فتبقى صلاحية النسخ الاحتياطي والنقل
/// بين الأجهزة. مجلد التوقيعات يُنشأ تلقائياً.
///
/// فحوصات الأمان: PNG فقط، وحجم رسوم التوقيع محدود (حد 300 كيلوبايت
/// بعد الترميز)، والدليل الجذري قابل للحقن للاختبارات.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// اسم مجلد توقيعات العملاء داخل ذاكرة التطبيق.
const String kSignaturesFolder = 'customer_signatures';

/// بادئة أسماء ملفات التوقيعات.
const String kSignatureFilePrefix = 'sig_';

/// أقصى حجم مقبول لملف التوقيع بالبايت (300 كيلوبايت).
const int kMaxSignatureBytes = 300 * 1024;

class SignatureService {
  SignatureService._();

  /// دليل جذري بديل للاختبارات (null = الطبيعي من path_provider).
  static Directory? _baseDirOverride;

  @visibleForTesting
  static void setBaseDirOverrideForTesting(Directory? dir) {
    _baseDirOverride = dir;
  }

  /// مجلد التوقيعات داخل ذاكرة التطبيق — يُنشأ إن لم يكن موجوداً.
  static Future<Directory> signaturesDirectory() async {
    Directory baseDir;
    final override = _baseDirOverride;
    if (override != null) {
      baseDir = override;
    } else {
      try {
        baseDir =
            (await getExternalStorageDirectory()) ??
            (await getApplicationDocumentsDirectory());
      } catch (_) {
        baseDir = await getApplicationDocumentsDirectory();
      }
    }
    final dir = Directory(p.join(baseDir.path, kSignaturesFolder));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// حفظ بايتات PNG للتوقيع ويعيد اسم الملف فقط (نفس نمط صور
  /// المنتجات: الاسم النسبي يُحل عبر signaturesDirectory عند العرض).
  /// يرفع `ArgumentError` على غير PNG أو الحجم المتجاوز للحد.
  static Future<String> savePng(Uint8List bytes) async {
    if (bytes.isEmpty) {
      throw ArgumentError('بايتات التوقيع فارغة');
    }
    // ترويسة PNG الثابتة: 89 50 4E 47 0D 0A 1A 0A.
    const header = <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
    for (var i = 0; i < header.length; i++) {
      if (bytes[i] != header[i]) {
        throw ArgumentError('التوقيع يجب أن يكون ملف PNG صالحاً');
      }
    }
    if (bytes.length > kMaxSignatureBytes) {
      throw ArgumentError('حجم التوقيع يتجاوز الحد المسموح');
    }
    final dir = await signaturesDirectory();
    final name =
        '$kSignatureFilePrefix'
        '${DateTime.now().microsecondsSinceEpoch}.png';
    final file = File(p.join(dir.path, name));
    await file.writeAsBytes(bytes, flush: true);
    return name;
  }

  /// المسار الكامل لتوقيع من اسمه النسبي المُخزَّن — null إن غير موجود.
  /// المسار المطلق (حالات ترقية/اختبارات) يُقبل كما هو إن وُجد الملف.
  static Future<File?> resolveFile(String relativePath) async {
    final trimmed = relativePath.trim();
    if (trimmed.isEmpty) return null;
    if (p.isAbsolute(trimmed)) {
      final f = File(trimmed);
      return await f.exists() ? f : null;
    }
    final dir = await signaturesDirectory();
    final f = File(p.join(dir.path, trimmed));
    return await f.exists() ? f : null;
  }

  /// تحميل بايتات صورة التوقيع من اسمه النسبي — null عند التعذر.
  /// تُستخدم من خدمة PDF لتضمين الصورة؛ أي فشل يعود null ولا يُثار.
  static Future<Uint8List?> loadBytes(String relativePath) async {
    try {
      final f = await resolveFile(relativePath);
      if (f == null) return null;
      final bytes = await f.readAsBytes();
      if (bytes.isEmpty) return null;
      return Uint8List.fromList(bytes);
    } catch (_) {
      return null;
    }
  }

  /// حذف ملف التوقيع إن وُجد — لا يُثار خطأ عند الفشل.
  static Future<void> deleteIfPossible(String relativePath) async {
    try {
      final f = await resolveFile(relativePath);
      if (f != null && await f.exists()) {
        await f.delete();
      }
    } catch (_) {
      // حذف التوقيع لا يفشل أبداً بصوت مسموع.
    }
  }
}
