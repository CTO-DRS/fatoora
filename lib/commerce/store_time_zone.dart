import 'package:timezone/data/latest.dart' as timezone_data;
import 'package:timezone/timezone.dart' as tz;

/// أدوات التوقيت المحلي لكل متجر؛ القيمة `system` تحفظ التوافق مع سلوك
/// الإصدارات السابقة وتستخدم المنطقة الحالية للجهاز.
class StoreTimeZone {
  StoreTimeZone._();

  static const String systemId = 'system';
  static bool _initialized = false;

  static void _ensureInitialized() {
    if (_initialized) return;
    timezone_data.initializeTimeZones();
    _initialized = true;
  }

  /// معرّفات المناطق المعروفة، مع خيار توقيت الجهاز أولاً.
  static List<String> get supportedIds {
    _ensureInitialized();
    final zones = tz.timeZoneDatabase.locations.keys.toList()..sort();
    return [systemId, ...zones];
  }

  static bool isValid(String id) {
    if (id == systemId) return true;
    _ensureInitialized();
    return tz.timeZoneDatabase.locations.containsKey(id);
  }

  /// ينظف أي قيمة غير معروفة من ملف قديم أو تالف إلى التوقيت الآمن للجهاز.
  static String normalize(String id) => isValid(id) ? id : systemId;

  static tz.Location? _location(String id) {
    final normalized = normalize(id);
    if (normalized == systemId) return null;
    return tz.timeZoneDatabase.get(normalized);
  }

  /// اللحظة نفسها معروضة في المنطقة المطلوبة، لا مجرد تحويل رقم الساعة.
  static DateTime at(DateTime instant, String timeZoneId) {
    final location = _location(timeZoneId);
    if (location == null) return instant.toLocal();
    return tz.TZDateTime.from(instant.toUtc(), location);
  }

  /// تاريخ اليوم كبداية يوم تقويمية في المنطقة المختارة.
  static DateTime today(String timeZoneId, {DateTime? now}) {
    final current = at(now ?? DateTime.now(), timeZoneId);
    return DateTime(current.year, current.month, current.day);
  }

  /// هل لحظة السجل تقع في تاريخ التقرير وفق تقويم المتجر؟
  static bool isSameDay(
    DateTime instant,
    DateTime reportDate,
    String timeZoneId,
  ) {
    final local = at(instant, timeZoneId);
    return local.year == reportDate.year &&
        local.month == reportDate.month &&
        local.day == reportDate.day;
  }

  /// يفسر ISO بلا إزاحة على أنه وقت تقويمي محلي محفوظ من الإصدارات
  /// السابقة، بينما يحول الطوابع ذات Z/offset كأوقات مطلقة إلى توقيت المتجر.
  static bool isIsoSameDay(String iso, DateTime reportDate, String timeZoneId) {
    final parsed = DateTime.tryParse(iso.trim());
    if (parsed == null) return false;
    final hasOffset = RegExp(
      r'(?:[zZ]|[+-]\d{2}:?\d{2})$',
    ).hasMatch(iso.trim());
    if (hasOffset) return isSameDay(parsed, reportDate, timeZoneId);
    final local = normalize(timeZoneId) == systemId ? parsed.toLocal() : parsed;
    return local.year == reportDate.year &&
        local.month == reportDate.month &&
        local.day == reportDate.day;
  }

  /// تاريخ العرض المقابل لقيمة ISO، مع نفس دلالة الوقت المحلي القديمة.
  static DateTime dateForIso(String iso, String timeZoneId) {
    final parsed = DateTime.tryParse(iso.trim()) ?? DateTime.now();
    final hasOffset = RegExp(
      r'(?:[zZ]|[+-]\d{2}:?\d{2})$',
    ).hasMatch(iso.trim());
    if (hasOffset) return at(parsed, timeZoneId);
    return normalize(timeZoneId) == systemId ? parsed.toLocal() : parsed;
  }

  /// فرق UTC للظهر في يوم التقرير، لتجنب أوقات الانتقال عند منتصف الليل.
  static int offsetMinutes(String timeZoneId, DateTime reportDate) {
    final location = _location(timeZoneId);
    final noon = location == null
        ? DateTime(reportDate.year, reportDate.month, reportDate.day, 12)
        : tz.TZDateTime(
            location,
            reportDate.year,
            reportDate.month,
            reportDate.day,
            12,
          );
    return noon.timeZoneOffset.inMinutes;
  }

  static String label(String timeZoneId) {
    final normalized = normalize(timeZoneId);
    return normalized == systemId ? 'توقيت الجهاز' : normalized;
  }

  static String reportLabel(String timeZoneId, DateTime reportDate) {
    final normalized = normalize(timeZoneId);
    final offset = offsetMinutes(normalized, reportDate);
    final sign = offset < 0 ? '-' : '+';
    final absolute = offset.abs();
    final hours = (absolute ~/ 60).toString().padLeft(2, '0');
    final minutes = (absolute % 60).toString().padLeft(2, '0');
    final zone = normalized == systemId ? 'توقيت الجهاز' : normalized;
    return '$zone (UTC$sign$hours:$minutes)';
  }
}
