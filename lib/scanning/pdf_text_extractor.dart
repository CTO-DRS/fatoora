/// مستخرج نص PDF محلي نقي (best-effort) — v0.2.0.
///
/// يقرأ تدفقات المحتوى من ملف PDF، يفك ضغط FlateDecode محلياً،
/// ويستخرج النصوص من أوامر رسم النص (Tj/TJ) مع كسر الأسطر عند
/// أوامر التموضع (Td/TD/T*/Tm/ET). لا إنترنت ولا رفع ملفات.
///
/// هذا مستخرج تقريبي: يدعم أغلب PDF النصية المولدة من برامج
/// الفوترة، ويدعم UTF-16BE عبر BOM، أما الخطوط المرمزة
/// (CID دون ToUnicode) فقد تُنتج نصاً غير مفهوم — فيظهر للمستخدم
/// نص خام مع اقتراح استخدام شاشة المسح الضوئي.
library;

import 'dart:convert';
import 'dart:io' show ZLibCodec;
import 'dart:typed_data';

import '../intelligence/import_engine.dart' show decodeCp1256;

/// نتيجة استخراج نص PDF.
class PdfExtraction {
  const PdfExtraction({
    required this.lines,
    this.encrypted = false,
    this.pageCount = 0,
    this.readable = false,
    this.note,
  });

  /// أسطر النص المستخرج (فارغة إن فشل).
  final List<String> lines;

  /// الملف مشفر بـ /Encrypt.
  final bool encrypted;

  /// عدد الصفحات المكتشفة.
  final int pageCount;

  /// هل النص قابل للقراءة (نسبة عربية/لاتينية معقولة)؟
  final bool readable;

  /// ملاحظة للمستخدم عند الفشل الجزئي.
  final String? note;
}

/// المستخرج الثابت (كله دوال ساكنة).
class PdfTextExtractor {
  PdfTextExtractor._();

  /// يستخرج أسطر النص من بايتات PDF.
  static PdfExtraction extract(Uint8List bytes) {
    if (bytes.isEmpty) return const PdfExtraction(lines: [], readable: false);
    final head = latin1.decode(
      bytes.sublist(0, bytes.length > 8192 ? 8192 : bytes.length),
      allowInvalid: true,
    );
    // PDF مشفر؟
    if (RegExp(r'/Encrypt\b').hasMatch(head)) {
      return const PdfExtraction(
        lines: [],
        encrypted: true,
        readable: false,
        note: 'ملف PDF محمي بكلمة مرور — لا يمكن قراءته',
      );
    }
    final pageMatches = RegExp(r'/Type\s*/Page[^s]').allMatches(head);
    final pageCount = pageMatches.length;
    // تجميع تدفقات المحتوى.
    final contents = <String>[];
    final index = latin1.decode(bytes, allowInvalid: true);
    var pos = 0;
    while (true) {
      final streamIdx = index.indexOf('stream', pos);
      if (streamIdx < 0) break;
      // تجاهل كلمة endstream.
      if (streamIdx > 0 && index[streamIdx - 1] == 'd') {
        pos = streamIdx + 6;
        continue;
      }
      final endIdx = index.indexOf('endstream', streamIdx + 6);
      if (endIdx < 0) break;
      // الترويسة قبل stream للبحث عن الفلاتر.
      final headerStart = (streamIdx - 3000).clamp(0, streamIdx);
      final header = index.substring(headerStart, streamIdx);
      // محتوى الدفق بعد stream متبوعاً بـ CRLF/LF.
      var dataStart = streamIdx + 6;
      if (dataStart >= bytes.length) break;
      if (index[dataStart] == '\r') dataStart++;
      if (dataStart < bytes.length && index[dataStart] == '\n') dataStart++;
      if (dataStart >= endIdx) {
        pos = endIdx + 9;
        continue;
      }
      final raw = bytes.sublist(dataStart, endIdx);
      pos = endIdx + 9;
      String content;
      if (header.contains('FlateDecode')) {
        try {
          final inflated = ZLibCodec().decode(raw);
          content = latin1.decode(inflated, allowInvalid: true);
        } catch (_) {
          continue;
        }
      } else if (header.contains('/Filter') || header.contains('/ASCII')) {
        // فلاتر غير مدعومة (LZW/RunLength/ASCII85...).
        continue;
      } else {
        content = latin1.decode(raw, allowInvalid: true);
      }
      if (content.contains('Tj') ||
          content.contains('TJ') ||
          content.contains('BT')) {
        contents.add(content);
      }
    }
    if (contents.isEmpty) {
      return PdfExtraction(
        lines: const [],
        pageCount: pageCount,
        readable: false,
        note:
            'لم يُعثر على نص قابل للاستخراج في الملف — جرّب التقاط '
            'صورة للصفحة عبر المسح الضوئي',
      );
    }
    // استخراج الأسطر من كل تدفق.
    final allLines = <String>[];
    for (final c in contents) {
      allLines.addAll(_extractLines(c));
    }
    final clean = [
      for (final l in allLines) l.trim().isEmpty ? '' : l.trim(),
    ].where((l) => l.isNotEmpty).toList();
    final readable = _isReadable(clean);
    return PdfExtraction(
      lines: clean,
      pageCount: pageCount,
      readable: readable,
      note: readable
          ? null
          : 'النص المستخرج قد يكون غير دقيق (خطوط مرمزة) — '
                'راجعه قبل الاستيراد أو استخدم المسح الضوئي',
    );
  }

  /// هل الأسطر تبدو نصاً حقيقياً؟
  static bool _isReadable(List<String> lines) {
    if (lines.isEmpty) return false;
    var good = 0;
    for (final l in lines.take(20)) {
      var arabic = arabicCharCountLocal(l);
      var latin = RegExp(r'[A-Za-z]').allMatches(l).length;
      var digits = RegExp(r'[0-9]').allMatches(l).length;
      var other = l.runes.length - arabic - latin - digits;
      if (arabic + latin + digits > other) good++;
    }
    return good >= (lines.take(20).length / 3).floor() && good > 0;
  }

  /// استخراج الأسطر من تدفق محتوى واحد.
  static List<String> _extractLines(String content) {
    final events = _tokenize(content);
    final lines = <String>[];
    final current = StringBuffer();
    final pending = <String>[];
    void flush() {
      final t = current.toString().trim();
      if (t.isNotEmpty) lines.add(t);
      current.clear();
    }

    var i = 0;
    while (i < events.length) {
      final ev = events[i];
      if (ev is _StrEvent) {
        // انظر للعملية التالية: Tj/TJ/'/" تعني إخراج نص.
        String? nextOp;
        for (var j = i + 1; j < events.length; j++) {
          final e2 = events[j];
          if (e2 is _StrEvent) continue; // سلاسل ضمن مصفوفة TJ.
          if (e2 is _OpEvent) {
            nextOp = e2.name;
            break;
          }
          if (e2 is _NumEvent) continue;
          break;
        }
        if (nextOp != null &&
            (nextOp == 'Tj' ||
                nextOp == 'TJ' ||
                nextOp == "'" ||
                nextOp == '"')) {
          pending.add(ev.text);
        } else if (nextOp == null) {
          pending.add(ev.text);
        }
      } else if (ev is _OpEvent) {
        const newlineOps = {'Td', 'TD', 'T*', 'Tm', 'ET', 'BT'};
        final isStringOp =
            ev.name == 'Tj' ||
            ev.name == 'TJ' ||
            ev.name == "'" ||
            ev.name == '"';
        if (isStringOp) {
          for (final s in pending) {
            current.write(s);
          }
          pending.clear();
        } else {
          pending.clear();
          if (newlineOps.contains(ev.name)) {
            flush();
          }
        }
      }
      i++;
    }
    for (final s in pending) {
      current.write(s);
    }
    pending.clear();
    flush();
    return lines;
  }

  /// تقسيم تدفق المحتوى إلى أحداث: سلاسل، أرقام، عمليات.
  static List<Object> _tokenize(String content) {
    final events = <Object>[];
    var i = 0;
    final n = content.length;
    while (i < n) {
      final c = content[i];
      if (c == ' ' || c == '\n' || c == '\r' || c == '\t') {
        i++;
        continue;
      }
      if (c == '(') {
        final bytes = <int>[];
        var depth = 1;
        i++;
        while (i < n && depth > 0) {
          final ch = content[i];
          if (ch == '\\' && i + 1 < n) {
            final esc = content[i + 1];
            switch (esc) {
              case 'n':
                bytes.add(10);
                i += 2;
                break;
              case 'r':
                bytes.add(13);
                i += 2;
                break;
              case 't':
                bytes.add(9);
                i += 2;
                break;
              case 'b':
                bytes.add(8);
                i += 2;
                break;
              case 'f':
                bytes.add(12);
                i += 2;
                break;
              case '(':
                bytes.add(40);
                i += 2;
                break;
              case ')':
                bytes.add(41);
                i += 2;
                break;
              case '\\':
                bytes.add(92);
                i += 2;
                break;
              case '\n':
                i += 2; // استمرار سطر.
                break;
              case '\r':
                if (i + 2 < n && content[i + 2] == '\n') {
                  i += 3;
                } else {
                  i += 2;
                }
                break;
              default:
                if (RegExp(r'[0-7]').hasMatch(esc)) {
                  // ثماني حتى 3 أرقام.
                  var oct = '';
                  var j = i + 1;
                  while (j < n &&
                      oct.length < 3 &&
                      RegExp(r'[0-7]').hasMatch(content[j])) {
                    oct += content[j];
                    j++;
                  }
                  final code = int.tryParse(oct, radix: 8) ?? 0;
                  bytes.add(code & 0xFF);
                  i = j;
                } else {
                  bytes.add(esc.codeUnitAt(0));
                  i += 2;
                }
            }
            continue;
          }
          if (ch == '(') {
            depth++;
            bytes.add(40);
            i++;
            continue;
          }
          if (ch == ')') {
            depth--;
            if (depth > 0) bytes.add(41);
            i++;
            continue;
          }
          bytes.add(ch.codeUnitAt(0));
          i++;
        }
        events.add(_StrEvent(_decodePdfString(bytes)));
        continue;
      }
      if (c == '<' && i + 1 < n && content[i + 1] != '<') {
        final close = content.indexOf('>', i);
        if (close < 0) break;
        final hexBody = content
            .substring(i + 1, close)
            .replaceAll(RegExp(r'[\s]'), '');
        final bytes = <int>[];
        for (var h = 0; h + 1 < hexBody.length; h += 2) {
          final b = int.tryParse(hexBody.substring(h, h + 2), radix: 16);
          if (b != null) bytes.add(b);
        }
        if (hexBody.length.isOdd && hexBody.isNotEmpty) {
          final b = int.tryParse(
            hexBody.substring(hexBody.length - 1),
            radix: 16,
          );
          if (b != null) bytes.add(b << 4);
        }
        events.add(_StrEvent(_decodePdfString(bytes)));
        i = close + 1;
        continue;
      }
      if (c == '<' || c == '>') {
        // << أو >> قاموس.
        i += c == '<' && i + 1 < n && content[i + 1] == '<' ? 2 : 1;
        continue;
      }
      if (c == '[' || c == ']' || c == ')' || c == '{' || c == '}') {
        i++;
        continue;
      }
      if (RegExp(r'[0-9.\-+]').hasMatch(c)) {
        final m = RegExp(r'[0-9.\-+]+').firstMatch(content.substring(i));
        final num = m?.group(0) ?? '';
        if (num.isNotEmpty) {
          events.add(_NumEvent());
          i += num.length;
          continue;
        }
      }
      // معرف عملية.
      final m = RegExp('[A-Za-z\'"*]+').firstMatch(content.substring(i));
      if (m == null) {
        i++;
        continue;
      }
      final id = m.group(0) ?? '';
      if (id.isNotEmpty) {
        events.add(_OpEvent(id));
        i += id.length;
      } else {
        i++;
      }
    }
    return events;
  }

  /// فك سلسلة PDF بالترتيب: UTF-16BE عبر BOM، ثم UTF-8 صالح،
  /// ثم كشف UTF-16BE بالأنماط، ثم Windows-1256، وأخيراً latin1.
  static String _decodePdfString(List<int> bytes) {
    if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return _utf16be(bytes.sublist(2));
    }
    var hasHigh = false;
    for (final b in bytes) {
      if (b > 0x7F) {
        hasHigh = true;
        break;
      }
    }
    if (hasHigh) {
      // UTF-8 صالح؟ (أغلب المولدات الحديثة).
      try {
        return utf8.decode(bytes);
      } on FormatException {
        // متابعة.
      }
      // كشف UTF-16BE: طول زوجي وبايتات أولى عالية أو أزواج عربية.
      if (bytes.length >= 4 && bytes.length.isEven) {
        var high = 0;
        for (var i = 0; i < bytes.length; i += 2) {
          final cu = (bytes[i] << 8) | bytes[i + 1];
          if ((cu >= 0x0600 && cu <= 0x06FF) ||
              (cu >= 0x0020 && cu <= 0x007E)) {
            high++;
          }
        }
        if (high == bytes.length ~/ 2) {
          return _utf16be(bytes);
        }
      }
      // ترميز خطوط عربية كلاسيكي (cp1256).
      return decodeCp1256(bytes);
    }
    final buffer = StringBuffer();
    for (final b in bytes) {
      buffer.writeCharCode(b & 0xFF);
    }
    return buffer.toString();
  }

  static String _utf16be(List<int> bytes) {
    final buffer = StringBuffer();
    var i = 0;
    while (i + 1 < bytes.length) {
      buffer.writeCharCode((bytes[i] << 8) | bytes[i + 1]);
      i += 2;
    }
    return buffer.toString();
  }
}

class _StrEvent {
  const _StrEvent(this.text);
  final String text;
}

class _NumEvent {
  const _NumEvent();
}

class _OpEvent {
  const _OpEvent(this.name);
  final String name;
}

/// نسخة محلية من عدّاد الأحرف العربية (تفادي تبعية بين الوحدات).
int arabicCharCountLocal(String s) {
  var count = 0;
  for (final rune in s.runes) {
    if (rune >= 0x0600 && rune <= 0x06FF) count++;
  }
  return count;
}
