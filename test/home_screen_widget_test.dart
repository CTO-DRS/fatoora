import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Home Screen Widget — بنية', () {
    test('ملف تخطيط الودجت موجود', () {
      final file = File('android/app/src/main/res/layout/fatoora_widget.xml');
      expect(file.existsSync(), isTrue, reason: 'ملف تخطيط الودجت غير موجود');
      final content = file.readAsStringSync();
      expect(content, contains('LinearLayout'));
      expect(content, contains('widget_icon'));
      expect(content, contains('widget_title'));
      expect(content, contains('widget_subtitle'));
    });

    test('ملف إعدادات الودجت موجود', () {
      final file = File('android/app/src/main/res/xml/fatoora_widget_info.xml');
      expect(file.existsSync(), isTrue, reason: 'ملف إعدادات الودجت غير موجود');
      final content = file.readAsStringSync();
      expect(content, contains('appwidget-provider'));
      expect(content, contains('fatoora_widget'));
      expect(content, contains('home_screen'));
    });

    test('ملف خلفية الودجت موجود', () {
      final file = File('android/app/src/main/res/drawable/widget_background.xml');
      expect(file.existsSync(), isTrue);
      final content = file.readAsStringSync();
      expect(content, contains('shape'));
      expect(content, contains('#12B886')); // لون النعناعي.
    });

    test('السلاسل النصية للودجت موجودة', () {
      final file = File('android/app/src/main/res/values/widget_strings.xml');
      expect(file.existsSync(), isTrue);
      final content = file.readAsStringSync();
      expect(content, contains('widget_title'));
      expect(content, contains('فاتورة'));
      expect(content, contains('widget_description'));
    });

    test('Kotlin AppWidgetProvider موجود', () {
      final file = File('android/app/src/main/kotlin/com/fatoora/fatoora/FatooraAppWidgetProvider.kt');
      expect(file.existsSync(), isTrue);
      final content = file.readAsStringSync();
      expect(content, contains('AppWidgetProvider'));
      expect(content, contains('FatooraAppWidgetProvider'));
      expect(content, contains('MainActivity'));
    });

    test('AndroidManifest يسجّل الودجت', () {
      final file = File('android/app/src/main/AndroidManifest.xml');
      final content = file.readAsStringSync();
      expect(content, contains('FatooraAppWidgetProvider'));
      expect(content, contains('APPWIDGET_UPDATE'));
      expect(content, contains('fatoora_widget_info'));
      expect(content, contains('widget_title'));
    });
  });
}
