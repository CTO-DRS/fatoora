/// توقيع صاحب المنشأة وختمها: صورتان اختياريتان (رسم أو رفع) وقالب تخطيط
/// يُطبَّق تلقائياً على كل مستند PDF يصدره التطبيق (فواتير، سندات، كشوف، تقارير).
///
/// هذا إضافة اختيارية فوق توقيع العلامة الثابت (kInvoiceSignatureLine) الذي
/// لا يتغير ولا يُستبدل أبداً.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'signature_service.dart';

/// قوالب تخطيط التوقيع والختم.
enum OwnerMarkLayout {
  sideBySide,
  overlap,
  stacked,
  captioned,
  bigStamp;

  String get label => switch (this) {
    sideBySide => 'جنباً إلى جنب',
    overlap => 'الختم خلف التوقيع',
    stacked => 'التوقيع فوق الختم',
    captioned => 'مع خط وعنوان',
    bigStamp => 'ختم كبير وتوقيع صغير',
  };

  String get hint => switch (this) {
    sideBySide => 'الختم ثم التوقيع بحجم متساوٍ.',
    overlap => 'التوقيع يعلو الختم كما في الاعتماد الورقي.',
    stacked => 'عمود مضغوط يناسب الأوراق الصغيرة.',
    captioned => 'خط تحت كل منهما مع «التوقيع» و«الختم».',
    bigStamp => 'ختم بارز وتوقيع بجانبه.',
  };
}

class OwnerMarksState {
  const OwnerMarksState({
    this.enabled = true,
    this.layout = OwnerMarkLayout.sideBySide,
    this.signature,
    this.stamp,
  });
  final bool enabled;
  final OwnerMarkLayout layout;
  final Uint8List? signature;
  final Uint8List? stamp;

  bool get hasAny => signature != null || stamp != null;

  /// هل يُطبع شيء فعلاً على المستندات؟
  bool get active => enabled && hasAny;
}

class OwnerMarksService {
  OwnerMarksService._();

  static const _kEnabled = 'owner_marks_enabled';
  static const _kLayout = 'owner_marks_layout';
  static const _sigFile = 'owner_signature.png';
  static const _stampFile = 'owner_stamp.png';
  static const int maxSide = 700;

  static Directory? _dirOverride;
  @visibleForTesting
  static void setDirOverrideForTesting(Directory? d) => _dirOverride = d;

  static Future<Directory> _dir() async {
    if (_dirOverride != null) {
      if (!await _dirOverride!.exists()) {
        await _dirOverride!.create(recursive: true);
      }
      return _dirOverride!;
    }
    final base = (await SignatureService.signaturesDirectory()).parent;
    final d = Directory(p.join(base.path, 'owner_marks'));
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// يحوّل صورة (توقيع مرسوم أو مرفوعة) إلى PNG شفاف الخلفية بحجم محدود.
  /// الخلفية البيضاء تصبح شفافة تدريجياً؛ الصورة الشفافة أصلاً تبقى كما هي.
  static Uint8List? prepare(Uint8List bytes) {
    try {
      var im = img.decodeImage(bytes);
      if (im == null || im.width < 8 || im.height < 8) return null;
      im = img.bakeOrientation(im);
      final longest = im.width > im.height ? im.width : im.height;
      if (longest > maxSide) {
        im = img.copyResize(
          im,
          width: im.width >= im.height ? maxSide : null,
          height: im.height > im.width ? maxSide : null,
        );
      }
      final out = im.convert(numChannels: 4);
      var hasAlpha = false;
      for (final px in out) {
        if (px.a < 250) {
          hasAlpha = true;
          break;
        }
      }
      if (!hasAlpha) {
        for (final px in out) {
          final w = [px.r, px.g, px.b].reduce((a, b) => a < b ? a : b);
          // أبيض/رمادي فاتح (>=215) شفاف، حبر (<=150) معتم، وبينهما تدرج.
          final a = w >= 215 ? 0 : (w <= 150 ? 255 : ((215 - w) / 65 * 255));
          px.a = a.round();
        }
      }
      // قص الحواف الشفافة.
      final trimmed = img.trim(out, mode: img.TrimMode.transparent);
      return Uint8List.fromList(img.encodePng(trimmed));
    } catch (_) {
      return null;
    }
  }

  static Future<OwnerMarksState> load() async {
    final prefs = await SharedPreferences.getInstance();
    final d = await _dir();
    Future<Uint8List?> read(String name) async {
      final f = File(p.join(d.path, name));
      return await f.exists() ? await f.readAsBytes() : null;
    }

    final layoutName = prefs.getString(_kLayout);
    return OwnerMarksState(
      enabled: prefs.getBool(_kEnabled) ?? true,
      layout: OwnerMarkLayout.values.firstWhere(
        (l) => l.name == layoutName,
        orElse: () => OwnerMarkLayout.sideBySide,
      ),
      signature: await read(_sigFile),
      stamp: await read(_stampFile),
    );
  }

  /// يحفظ بعد المعالجة. يعيد false إن تعذر فك الصورة.
  static Future<bool> saveSignature(Uint8List raw) => _save(_sigFile, raw);
  static Future<bool> saveStamp(Uint8List raw) => _save(_stampFile, raw);

  static Future<bool> _save(String name, Uint8List raw) async {
    final png = prepare(raw);
    if (png == null) return false;
    final d = await _dir();
    await File(p.join(d.path, name)).writeAsBytes(png, flush: true);
    return true;
  }

  static Future<void> clearSignature() => _clear(_sigFile);
  static Future<void> clearStamp() => _clear(_stampFile);

  static Future<void> _clear(String name) async {
    final f = File(p.join((await _dir()).path, name));
    if (await f.exists()) await f.delete();
  }

  static Future<void> setEnabled(bool v) async =>
      (await SharedPreferences.getInstance()).setBool(_kEnabled, v);

  static Future<void> setLayout(OwnerMarkLayout l) async =>
      (await SharedPreferences.getInstance()).setString(_kLayout, l.name);
}
