/// خدمة إدارة ملفات تعريف المتاجر — إنشاء/قراءة/تعديل/حذف/تبديل.
///
/// تخزّن قائمة الملفات في SharedPreferences بصيغة JSON. المتجر النشط
/// يحدد ملف قاعدة البيانات المستخدم (انظر DbHelper.switchStore).
///
/// المتجر الافتراضي (id='default') يستخدم `fatoora.db` الموجودة —
/// توافق خلفي كامل بلا ترحيل. المتاجر الإضافية تستخدم ملفات منفصلة.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' show getDatabasesPath;

import '../commerce/store_profile.dart';
import '../database/db_helper.dart';
import 'settings_provider.dart';

class StoreProfileService {
  StoreProfileService._();

  static const String _profilesKey = 'store_profiles_v1';
  static const String _activeKey = 'active_store_id_v1';

  /// المعرّف النشط المحفوظ محلياً (يُهيّأ في init).
  static String activeStoreId = 'default';

  /// يهيّأ المعرّف النشط من التفضيلات. يُستدعى مرة واحدة عند بدء التطبيق
  /// قبل إنشاء المزودين لضمان فتح قاعدة البيانات الصحيحة.
  static Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      activeStoreId = prefs.getString(_activeKey) ?? 'default';
    } catch (_) {
      activeStoreId = 'default';
    }
    DbHelper.activeStoreId = activeStoreId;
    SettingsProvider.activeStoreId = activeStoreId;
  }

  /// يقرأ كل ملفات التعريف المحفوظة. يضمّن المتجر الافتراضي دائماً
  /// (إن لم يكن محفوظاً يُنشأ بقيم فارغة يملؤها المستخدم لاحقاً).
  static Future<List<StoreProfile>> loadProfiles() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_profilesKey);
      List<StoreProfile> profiles = [];
      if (raw != null && raw.isNotEmpty) {
        final list = jsonDecode(raw);
        if (list is List) {
          for (final m in list) {
            if (m is Map) {
              profiles.add(StoreProfile.fromMap(Map<String, Object?>.from(m)));
            }
          }
        }
      }
      // ضمان وجود المتجر الافتراضي دائماً.
      if (!profiles.any((p) => p.isDefault)) {
        final def = StoreProfile(
          id: 'default',
          name: 'المتجر الافتراضي',
          createdAtIso: DateTime.now().toIso8601String(),
        );
        profiles.insert(0, def);
        await saveProfiles(profiles);
      }
      return profiles;
    } catch (_) {
      return [
        StoreProfile(
          id: 'default',
          name: 'المتجر الافتراضي',
          createdAtIso: DateTime.now().toIso8601String(),
        ),
      ];
    }
  }

  /// يحفظ قائمة الملفات كاملة.
  static Future<void> saveProfiles(List<StoreProfile> profiles) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = jsonEncode([for (final p in profiles) p.toMap()]);
      await prefs.setString(_profilesKey, raw);
    } catch (_) {
      // تجاهل — الحفظ اجتهادي.
    }
  }

  /// الملف النشط من القائمة (أو الافتراضي إن لم يُعثر عليه).
  static StoreProfile? activeProfile(List<StoreProfile> profiles) {
    for (final p in profiles) {
      if (p.id == activeStoreId) return p;
    }
    for (final p in profiles) {
      if (p.isDefault) return p;
    }
    return profiles.isEmpty ? null : profiles.first;
  }

  /// ينشئ متجراً جديداً بمعرّف فريد ويضيفه للقائمة ويعيد المعرّف.
  static Future<String> createProfile({
    required String name,
    String phone = '',
    String address = '',
    String currency = 'SAR',
    String activityId = 'general',
    String locale = 'ar',
    String timeZoneId = 'system',
    int accentColorValue = 0xFF12B886,
    int darkColorValue = 0xFF0F766E,
  }) async {
    final profiles = await loadProfiles();
    final id = StoreProfile.generateId();
    profiles.add(
      StoreProfile(
        id: id,
        name: name.trim().isEmpty ? 'متجر جديد' : name.trim(),
        phone: phone,
        address: address,
        currency: currency,
        activityId: activityId,
        locale: locale,
        timeZoneId: timeZoneId,
        accentColorValue: accentColorValue,
        darkColorValue: darkColorValue,
        createdAtIso: DateTime.now().toIso8601String(),
      ),
    );
    await saveProfiles(profiles);
    return id;
  }

  /// يحدّث ملف تعريف موجود (بالمعرّف).
  static Future<void> updateProfile(StoreProfile profile) async {
    final profiles = await loadProfiles();
    for (var i = 0; i < profiles.length; i++) {
      if (profiles[i].id == profile.id) {
        profiles[i] = profile;
        break;
      }
    }
    await saveProfiles(profiles);
  }

  /// يحذف متجراً — يرفض حذف الافتراضي أو النشط. يعود true عند النجاح.
  static Future<bool> deleteProfile(String id) async {
    if (id == 'default' || id == activeStoreId) return false;
    final profiles = await loadProfiles();
    final before = profiles.length;
    profiles.removeWhere((p) => p.id == id);
    if (profiles.length == before) return false;
    await saveProfiles(profiles);
    // حذف ملف قاعدة بيانات المتجر نهائياً (بيانات خاصة تبقى على الجهاز
    // بعد الحذف دون هذا التنظيف). المتجر الافتراضي محمي أعلاه.
    await _deleteStoreDatabase(id);
    return true;
  }

  /// يحذف ملف قاعدة بيانات متجر محدد (`fatoora_<id>.db`) إن وُجد.
  /// اجتهادي: الفشل لا يوقف الحذف من قائمة الملفات.
  static Future<void> _deleteStoreDatabase(String storeId) async {
    try {
      final dbName = storeId == 'default'
          ? 'fatoora.db'
          : 'fatoora_$storeId.db';
      final path = p.join(await _databasesRootPath(), dbName);
      final f = File(path);
      if (await f.exists()) {
        await f.delete();
      }
      // حذف ملفات WAL/SHM المرافقة إن وُجدت.
      for (final suffix in ['-wal', '-shm']) {
        final aux = File('$path$suffix');
        if (await aux.exists()) {
          await aux.delete();
        }
      }
    } catch (_) {
      // تجاهل — الحذف اجتهادي.
    }
  }

  /// مسار جذر قواعد بيانات sqflite على الجهاز.
  static Future<String> _databasesRootPath() async {
    try {
      return await getDatabasesPath();
    } catch (_) {
      return '';
    }
  }

  /// يبدّل المتجر النشط — يحدّث المعرّف المحفوظ ويوجه DbHelper لقاعدة
  /// البيانات الجديدة. يعود true إن تغير المتجر (احتاج إعادة تحميل).
  /// يعود false إن لم يتغير، أو يرمي [StoreSwitchBusyException] إن كانت
  /// هناك عملية كتابة جارية على قاعدة البيانات (لمنع فقدان البيانات).
  ///
  /// ملاحظة: إعادة تحميل المزودين (InvoicesProvider/InventoryProvider/
  /// SettingsProvider) مسؤولية الطالب بعد هذا الاستدعاء.
  static Future<bool> switchTo(String id) async {
    if (id == activeStoreId) return false;
    // منع التبديل أثناء عملية كتابة جارية لتجنب فقدان البيانات أو
    // الكتابة على قاعدة مُغلقة.
    if (DbHelper.isWriteInProgress) {
      throw StoreSwitchBusyException();
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_activeKey, id);
      activeStoreId = id;
      DbHelper.activeStoreId = id;
      SettingsProvider.activeStoreId = id;
      await DbHelper.instance.switchStore(id);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// يحفظ المعرّف النشط الحالي (دون تبديل قاعدة البيانات) — يُستخدم
  /// بعد init لضمان اتساق التخزين.
  static Future<void> persistActiveId() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_activeKey, activeStoreId);
    } catch (_) {
      // تجاهل.
    }
  }
}

/// يُرمى عند محاولة تبديل المتجر أثناء عملية كتابة جارية على قاعدة
/// البيانات. يجب على الطالب الانتظار ثم إعادة المحاولة.
class StoreSwitchBusyException implements Exception {
  StoreSwitchBusyException();
  @override
  String toString() => 'StoreSwitchBusyException: عملية كتابة جارية';
}
