/// خدمة الإشعارات المحلية الفورية — تغليف رفيع حول flutter_local_notifications.
///
/// تعرض تذكيرات محلية فورية محفّزة بمنطق التطبيق (ملخص أسبوعي مستحق،
/// نسخة احتياطية مستحقة، فاتورة متأخرة). لا تستخدم الجدولة الزمنية
/// المعقّدة (zonedSchedule) فلا تحتاج أذونات المنبّهات الدقيقة — فقط
/// إذن POST_NOTIFICATIONS على Android 13+. كل الاستدعاءات مُحصّنة
/// بـ try/catch حتى لا يتعطل التطبيق إن فشلت الإشعارات (ويب/اختبارات).
library;

import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:fatoora/intelligence/notification_schedule_engine.dart';

class LocalNotificationsService {
  LocalNotificationsService._();
  static final LocalNotificationsService instance =
      LocalNotificationsService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  static const String _channelId = 'fatoora_reminders';
  static const String _channelName = 'تذكيرات فاتورة';

  /// تهيئة المكون — لا تفعل شيئاً على المنصات غير المدعومة (ويب/سطح المكتب).
  Future<void> init() async {
    if (_initialized) return;
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const iosInit = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      );
      await _plugin.initialize(
        const InitializationSettings(android: androidInit, iOS: iosInit),
      );
      if (Platform.isAndroid) {
        final android = _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        await android?.requestNotificationsPermission();
      }
      _initialized = true;
    } catch (_) {
      // الإشعارات اختيارية — لا نوقف التطبيق.
    }
  }

  /// عرض إشعار فوري واحد.
  Future<void> show(Reminder reminder) async {
    if (!_initialized) return;
    try {
      const androidDetails = AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription:
            'تذكيرات الملخص الأسبوعي والنسخ الاحتياطي والفواتير المتأخرة',
        importance: Importance.high,
        priority: Priority.high,
      );
      const iosDetails = DarwinNotificationDetails();
      const details = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );
      await _plugin.show(reminder.id, reminder.title, reminder.body, details);
    } catch (_) {
      // تجاهل بأمان.
    }
  }

  /// عرض قائمة تذكيرات دفعة واحدة (كل تذكير بمعرّفه الخاص).
  Future<void> showAll(Iterable<Reminder> reminders) async {
    for (final r in reminders) {
      await show(r);
    }
  }
}
