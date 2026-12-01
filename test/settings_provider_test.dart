import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fatoora/services/settings_provider.dart';
import 'package:fatoora/voice/wake_word_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('غياب الإعداد الجديد يحافظ على مقاس A4 الافتراضي', () async {
    final settings = SettingsProvider();
    await settings.load();

    expect(settings.pdfPaperSize, PdfPaperSize.a4);
    expect(parsePdfPaperSize('unknown'), PdfPaperSize.a4);
  });

  test('اختيار المقاس الحراري يُحفظ ويُستعاد', () async {
    final settings = SettingsProvider();
    await settings.load();
    await settings.updatePdfOptions(paperSize: PdfPaperSize.thermal58mm);

    final restored = SettingsProvider();
    await restored.load();
    expect(restored.pdfPaperSize, PdfPaperSize.thermal58mm);

    await restored.updatePdfOptions(paperSize: PdfPaperSize.thermal80mm);
    final restoredAgain = SettingsProvider();
    await restoredAgain.load();
    expect(restoredAgain.pdfPaperSize, PdfPaperSize.thermal80mm);
  });

  test('بيانات المؤسسة والهوية المرئية تُحفظ وتُستعاد', () async {
    final settings = SettingsProvider();
    await settings.load();
    await settings.updateOrg(
      name: 'مؤسسة الاختبار',
      phone: '0500000000',
      email: 'test@example.com',
      website: 'https://example.com',
    );
    await settings.updatePdfOptions(
      headerColor: 0xFF123456,
      secondaryColor: 0xFF654321,
      a4MarginMm: 14,
      thermalMarginMm: 4,
      fontScale: 1.2,
    );

    final restored = SettingsProvider();
    await restored.load();
    expect(restored.org.name, 'مؤسسة الاختبار');
    expect(restored.org.phone, '0500000000');
    expect(restored.org.email, 'test@example.com');
    expect(restored.org.website, 'https://example.com');
    expect(restored.headerColor, 0xFF123456);
    expect(restored.secondaryColor, 0xFF654321);
    expect(restored.a4MarginMm, 14);
    expect(restored.thermalMarginMm, 4);
    expect(restored.fontScale, 1.2);
  });

  test('الهوامش ومقياس الخط غير الصالح تُحصر ضمن الحدود', () async {
    final settings = SettingsProvider();
    await settings.load();
    await settings.updatePdfOptions(
      a4MarginMm: 99,
      thermalMarginMm: 0,
      fontScale: 3,
    );

    expect(settings.a4MarginMm, 24);
    expect(settings.thermalMarginMm, 1);
    expect(settings.fontScale, 1.4);
  });

  test('تقدم معالج البداية يُحفظ ويمكن تأجيله واستئنافه', () async {
    final settings = SettingsProvider();
    await settings.load();
    await settings.startOnboarding();
    await settings.saveOnboardingStep(2);

    final restored = SettingsProvider();
    await restored.load();
    expect(restored.onboardingStarted, isTrue);
    expect(restored.onboardingStep, 2);
    expect(restored.onboardingDeferred, isFalse);

    await restored.deferOnboarding();
    final deferred = SettingsProvider();
    await deferred.load();
    expect(deferred.onboardingDeferred, isTrue);
    expect(deferred.onboardingStep, 2);

    await deferred.prepareOnboardingFromSettings();
    expect(deferred.onboardingStep, 2);
    await deferred.completeOnboarding();
    final completed = SettingsProvider();
    await completed.load();
    expect(completed.onboardingCompleted, isTrue);
    expect(completed.onboardingDeferred, isFalse);
  });

  test('الإعدادات القديمة تمنع فرض المعالج على مستخدم الترقية', () async {
    SharedPreferences.setMockInitialValues({'orgName': 'متجر قائم'});
    final settings = SettingsProvider();
    await settings.load();

    expect(settings.settingsLoaded, isTrue);
    expect(settings.hasExistingPreferences, isTrue);
    expect(settings.org.name, 'متجر قائم');
    expect(settings.onboardingCompleted, isFalse);
  });

  group('عبارة كلمة السحرية المخصصة (v0.3.16)', () {
    test('الافتراضية «يا فاتورة» تُستخدم عند غياب الإعداد', () async {
      final settings = SettingsProvider();
      await settings.load();
      expect(settings.voiceWakePhrase, 'يا فاتورة');
    });

    test('عبارة مخصصة صالحة تُحفظ وتُستعاد', () async {
      final settings = SettingsProvider();
      await settings.load();
      await settings.updateVoiceOptions(wakePhrase: 'يا مساعد');
      expect(settings.voiceWakePhrase, 'يا مساعد');

      final restored = SettingsProvider();
      await restored.load();
      expect(restored.voiceWakePhrase, 'يا مساعد');
    });

    test('عبارة غير صالحة تُرفض فلا تتغير القيمة ولا تُحفظ', () async {
      final settings = SettingsProvider();
      await settings.load();
      await settings.updateVoiceOptions(wakePhrase: 'يا مساعد');
      // فارغة وأطول من الحد وأكثر من الكلمات — كلها تُرفض.
      await settings.updateVoiceOptions(wakePhrase: '   ');
      await settings.updateVoiceOptions(wakePhrase: 'أ' * 41);
      await settings.updateVoiceOptions(
        wakePhrase: List.filled(7, 'كلمة').join(' '),
      );
      expect(settings.voiceWakePhrase, 'يا مساعد');

      final restored = SettingsProvider();
      await restored.load();
      expect(restored.voiceWakePhrase, 'يا مساعد');
    });

    test('قيمة تالفة من التخزين تعود للافتراضية عند التحميل', () async {
      SharedPreferences.setMockInitialValues({
        'voiceWakeWordPhrase': '«» ؟؟',
      });
      final settings = SettingsProvider();
      await settings.load();
      expect(settings.voiceWakePhrase, 'يا فاتورة');
    });

    test('الفراغات الزائدة تُجتز قبل الحفظ', () async {
      final settings = SettingsProvider();
      await settings.load();
      await settings.updateVoiceOptions(wakePhrase: '  يا  مساعد  ');
      expect(settings.voiceWakePhrase, 'يا  مساعد');
      // المطابقة الفعلية تعمل بالعبارة المحفوظة رغم الفراغ المضاعف.
      final engine = WakeWordEngine(wakePhrase: settings.voiceWakePhrase);
      expect(engine.evaluate('يا مساعد افتح المخزون').matched, isTrue);
    });
  });
}
