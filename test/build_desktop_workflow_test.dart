import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Build Desktop workflow — بنية', () {
    final file = File('.github/workflows/build_desktop.yml');
    final content = file.readAsStringSync();

    test('الملف موجود', () {
      expect(
        file.existsSync(),
        isTrue,
        reason: 'ملف build_desktop.yml غير موجود',
      );
    });

    test('يحتوي على job لبناء Linux', () {
      expect(content, contains('build-linux'));
      expect(content, contains('runs-on: ubuntu-latest'));
      expect(
        content,
        contains('libgtk-3-dev'),
        reason: 'تبعيات GTK مطلوبة لـ Linux',
      );
      expect(content, contains('ninja-build'));
      expect(content, contains('flutter build linux --release'));
    });

    test('يحتوي على job لبناء macOS', () {
      expect(content, contains('build-macos'));
      expect(content, contains('runs-on: macos-latest'));
      expect(content, contains('flutter build macos --release'));
    });

    test('يُفعّل دعم Linux وmacOS المكتبي', () {
      expect(content, contains('--enable-linux-desktop'));
      expect(content, contains('--enable-macos-desktop'));
    });

    test('يُنشئ مجلدات المنصة', () {
      expect(content, contains('flutter create --platforms=linux'));
      expect(content, contains('flutter create --platforms=macos'));
    });

    test('يحلل الكود ويشغل الاختبارات قبل البناء', () {
      expect(content, contains('flutter analyze'));
      expect(content, contains('flutter test'));
    });

    test('يرفع الـ artifacts', () {
      expect(content, contains('upload-artifact@v4'));
      expect(content, contains('fatoora-linux-x64'));
      expect(content, contains('fatoora-macos'));
    });

    test('يرفق الإصدارات عند الـ tags', () {
      expect(content, contains('softprops/action-gh-release'));
      expect(content, contains("startsWith(github.ref, 'refs/tags/')"));
    });

    test('يُشغّل على push/PR/dispatch', () {
      expect(content, contains('on:'));
      expect(content, contains('push:'));
      expect(content, contains('pull_request:'));
      expect(content, contains('workflow_dispatch:'));
    });

    test('permissions: contents write', () {
      expect(content, contains('permissions:'));
      expect(content, contains('contents: write'));
    });

    test('يحتوي على job لبناء Windows', () {
      expect(content, contains('build-windows'));
      expect(content, contains('runs-on: windows-latest'));
      expect(content, contains('--enable-windows-desktop'));
      expect(content, contains('flutter build windows --release'));
    });

    test('Windows: رفع artifact وربط بالإصدار', () {
      expect(content, contains('fatoora-windows-x64'));
      expect(
        content,
        contains('fatoora-windows-x64.zip'),
        reason: 'الإصدار يرفق حزمة مضغوطة (exe + DLLs) لا الملف التنفيذي وحده',
      );
      expect(
        content,
        contains('Compress-Archive'),
        reason: 'ضغط مجلد Release كاملاً قبل الإرفاق',
      );
    });

    test('كل المنصات الثلاث (Linux + macOS + Windows) مغطاة', () {
      expect(content, contains('build-linux'));
      expect(content, contains('build-macos'));
      expect(content, contains('build-windows'));
      expect(content, contains('ubuntu-latest'));
      expect(content, contains('macos-latest'));
      expect(content, contains('windows-latest'));
    });
  });
}
