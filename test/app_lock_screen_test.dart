import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/widgets/app_lock_screen.dart';

void main() {
  group('AppLockScreen', () {
    testWidgets(
      'Windows exposes direct PIN unlock without invoking biometrics',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        var biometricCalls = 0;
        var pinCalls = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: AppLockScreen(
              onUnlock: () => biometricCalls++,
              onPinUnlock: () => pinCalls++,
            ),
          ),
        );

        expect(find.text('إدخال رمز القفل'), findsOneWidget);
        await tester.tap(find.text('إدخال رمز القفل'));
        await tester.pump();
        expect(pinCalls, 1);
        expect(biometricCalls, 0);
      },
    );

    testWidgets('non-Windows keeps the existing single unlock action', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      var biometricCalls = 0;
      var pinCalls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: AppLockScreen(
            onUnlock: () => biometricCalls++,
            onPinUnlock: () => pinCalls++,
          ),
        ),
      );

      expect(find.text('فتح القفل'), findsOneWidget);
      expect(find.text('إدخال رمز القفل'), findsNothing);
      await tester.tap(find.text('فتح القفل'));
      await tester.pump();
      expect(biometricCalls, 1);
      expect(pinCalls, 0);
    });
  });
}
