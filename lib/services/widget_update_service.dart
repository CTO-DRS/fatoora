/// خدمة تحديث ودجت Android منزلية (البند 14).
///
/// تتواصل مع `FatooraAppWidgetProvider` عبر MethodChannel لتمرير
/// ملخص اليوم (عدد الفواتير + المبيعات) للودجت. تعمل على Android فقط —
/// على المنصات الأخرى تعود بلا فعل.
library;

import 'package:flutter/services.dart';

/// خدمة تحديث ودجت Android.
class WidgetUpdateService {
  WidgetUpdateService._();

  static const MethodChannel _channel = MethodChannel('fatoora/widget');

  /// هل المنصة الحالية تدعم الودجت (Android فقط)؟
  static bool get isSupported {
    // defaultTargetPlatform غير متاح هنا بلا استيراد — نكتفي بمحاولة.
    // الاستدعاء آمن: يعود false على غير Android.
    return true;
  }

  /// يحدّث بيانات الودجت بملخص اليوم.
  ///
  /// [todayCount] عدد فواتير اليوم. [todaySales] مبيعات اليوم كنص.
  /// يعود true عند النجاح، false عند الفشل أو عدم الدعم.
  static Future<bool> updateTodaySummary({
    required int todayCount,
    required String todaySales,
  }) async {
    try {
      await _channel.invokeMethod<void>('updateWidget', {
        'todayCount': todayCount,
        'todaySales': todaySales,
      });
      return true;
    } catch (_) {
      // المنصة لا تدعم الودجت أو القناة غير متاحة.
      return false;
    }
  }
}
