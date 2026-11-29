import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fatoora/screens/onboarding_screen.dart';
import 'package:fatoora/services/settings_provider.dart';
import 'package:fatoora/utils/app_theme.dart';
import 'package:fatoora/widgets/common.dart';

Widget _host(SettingsProvider settings) {
  return ChangeNotifierProvider<SettingsProvider>.value(
    value: settings,
    child: MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: AppTheme.light,
      home: const OnboardingScreen(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(2)),
        child: child!,
      ),
    ),
  );
}

double _linearize(int channel) {
  final value = channel / 255;
  return value <= 0.04045
      ? value / 12.92
      : ((value + 0.055) / 1.055) *
            ((value + 0.055) / 1.055) *
            ((value + 0.055) / 1.055);
}

double _luminance(Color color) =>
    0.2126 * _linearize(color.red) +
    0.7152 * _linearize(color.green) +
    0.0722 * _linearize(color.blue);

double _contrast(Color a, Color b) {
  final values = [_luminance(a), _luminance(b)]..sort();
  return (values.last + 0.05) / (values.first + 0.05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('ألوان الأزرار والنص فوق تدرجات الهوية تحقق تباين WCAG AA', () {
    final light = AppTheme.light.colorScheme;
    final dark = AppTheme.dark.colorScheme;

    expect(
      _contrast(light.onPrimary, light.primary),
      greaterThanOrEqualTo(4.5),
    );
    expect(_contrast(dark.onPrimary, dark.primary), greaterThanOrEqualTo(4.5));
    expect(_contrast(light.primary, light.surface), greaterThanOrEqualTo(4.5));
    for (final color in AppTheme.primaryGradient.colors) {
      expect(_contrast(Colors.white, color), greaterThanOrEqualTo(4.5));
    }
  });

  testWidgets('RTL وتكبير النص 200% يعملان على عروض وارتفاعات مختلفة', (
    tester,
  ) async {
    const sizes = [Size(320, 568), Size(390, 844), Size(768, 1024)];

    for (final size in sizes) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      SharedPreferences.setMockInitialValues({});
      final settings = SettingsProvider();
      await settings.load();
      await tester.pumpWidget(_host(settings));
      await tester.pumpAndSettle();

      final welcome = find.text('لنجهّز فاتورة لنشاطك');
      expect(
        welcome,
        findsOneWidget,
        reason: 'العرض ${size.width}×${size.height}',
      );
      expect(Directionality.of(tester.element(welcome)), TextDirection.rtl);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('التالي'));
      await tester.pumpAndSettle();
      expect(find.text('بيانات المنشأة'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final nameField = find.byKey(const ValueKey('onboarding-business-name'));
      await tester.ensureVisible(nameField);
      await tester.tap(nameField);
      await tester.pump();
      expect(tester.widget<TextField>(nameField).focusNode?.hasFocus, isTrue);
      expect(tester.takeException(), isNull);
      tester.testTextInput.hide();
      await tester.pump();

      await tester.tap(find.text('التالي'));
      await tester.pumpAndSettle();
      expect(find.text('العملة وتخطيط الفاتورة'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('التالي'));
      await tester.pumpAndSettle();
      expect(find.text('الإعداد جاهز'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      settings.dispose();
    }

    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('الإعداد يحفظ بيانات المنشأة وتفضيلات PDF ثم يمكن إنهاؤه', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    final settings = SettingsProvider();
    await settings.load();
    await settings.startOnboarding();
    await settings.saveOnboardingStep(1);

    await tester.pumpWidget(_host(settings));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('onboarding-business-name')),
      'متجر النخيل',
    );
    await tester.tap(find.text('التالي'));
    await tester.pumpAndSettle();
    expect(settings.org.name, 'متجر النخيل');
    expect(settings.onboardingStep, 2);

    await tester.tap(find.text('التالي'));
    await tester.pumpAndSettle();
    expect(settings.pdfPaperSize, PdfPaperSize.a4);
    expect(find.text('الإعداد جاهز'), findsOneWidget);

    await tester.tap(find.text('ابدأ الاستخدام'));
    await tester.pumpAndSettle();
    expect(settings.onboardingCompleted, isTrue);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    settings.dispose();
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('حالات التحميل والفراغ والخطأ مفهومة وقابلة للاستخدام', (
    tester,
  ) async {
    const sizes = [Size(320, 568), Size(390, 844), Size(768, 1024)];
    var retried = false;
    for (final size in sizes) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: LoadingState(message: 'جارٍ تحميل الفواتير…'),
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(2)),
            child: child!,
          ),
        ),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('جارٍ تحميل الفواتير…'), findsOneWidget);
      final loadingSemantics = tester.widget<Semantics>(
        find
            .descendant(
              of: find.byType(LoadingState),
              matching: find.byType(Semantics),
            )
            .first,
      );
      expect(loadingSemantics.properties.label, 'جارٍ تحميل الفواتير…');
      expect(loadingSemantics.properties.liveRegion, isTrue);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: EmptyState(
              title: 'لا توجد فواتير بعد',
              message: 'أنشئ أول فاتورة لتظهر هنا.',
            ),
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(2)),
            child: child!,
          ),
        ),
      );
      expect(find.text('لا توجد فواتير بعد'), findsOneWidget);
      expect(find.text('أنشئ أول فاتورة لتظهر هنا.'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: EmptyState(
              title: 'تعذر تحميل الفواتير',
              message: 'تحقق من البيانات المحلية ثم أعد المحاولة.',
              isError: true,
              actionLabel: 'إعادة المحاولة',
              onAction: () => retried = true,
            ),
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(2)),
            child: child!,
          ),
        ),
      );
      expect(find.text('تعذر تحميل الفواتير'), findsOneWidget);
      expect(
        find.text('تحقق من البيانات المحلية ثم أعد المحاولة.'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('إعادة المحاولة'));
      await tester.tap(find.text('إعادة المحاولة'));
      expect(retried, isTrue);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
