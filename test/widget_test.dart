import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:fatoora/main.dart';

void main() {
  setUpAll(() {
    // مصنع SQLite عبر FFI لبيئة الاختبار — جلسة المستخدمين تفتح قاعدة
    // حقيقية عند إقلاع التطبيق في الاختبار.
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    // بيانات وهمية للتفضيلات المحلية في بيئة الاختبار.
    SharedPreferences.setMockInitialValues({'onboardingCompleted': true});
  });

  testWidgets('تتكيف قسيمة التنقل مع الهاتف وسطح المكتب', (tester) async {
    tester.view.devicePixelRatio = 1;
    const sizes = [
      Size(320, 568),
      Size(390, 844),
      Size(768, 1024),
      Size(1280, 800),
    ];
    await tester.pumpWidget(const FatooraAppRoot());
    for (final size in sizes) {
      tester.view.physicalSize = size;
      await tester.pump(const Duration(milliseconds: 300));
      if (size.width >= 960) {
        expect(find.byType(NavigationRail), findsOneWidget);
        expect(find.byType(NavigationBar), findsNothing);
        expect(find.text('Fatoora'), findsOneWidget);
      } else {
        expect(find.byType(NavigationBar), findsOneWidget);
        expect(find.byType(NavigationRail), findsNothing);
      }
      expect(find.text('المستندات'), findsWidgets);
      expect(find.text('العملاء'), findsWidgets);
      expect(find.text('الأصناف'), findsWidgets);
      expect(find.text('المساعد'), findsWidgets);
      expect(tester.takeException(), isNull);
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
