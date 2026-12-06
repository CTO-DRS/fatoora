/// المستخدمون والصلاحيات — نظام أدوار محلي متعدد المستخدمين.
///
/// التطبيق يعمل دون إنترنت وقاعدة بياناته محلية، لذلك يعتمد النموذج
/// على ملفات تعريف محلية لكل مستخدم مع دور يحدد ما يُسمح له به:
///
/// - المالك: كل الصلاحيات بلا استثناء.
/// - المحاسب: العمليات المالية والتقارير والحسابات والنسخ الاحتياطي،
///   ولا يدير المستخدمين أو الأمان ولا يحذف المستندات.
/// - المبيعات: إنشاء الفواتير وتسجيل التحصيل والعملاء، دون التقارير
///   المالية أو المصروفات أو الإعدادات.
/// - المشاهدة فقط: عرض اللوحة والمستندات والتقارير دون أي كتابة.
///
/// رمز PIN لكل مستخدم يُخزن بنفس آلية قفل التطبيق (SHA-256 + ملح)
/// عبر [AppLockService.hashPin] — لا يُخزن الرمز نفسه أبداً.
library;

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart' show DatabaseExecutor;

import 'app_lock.dart';

/// أدوار المستخدمين الأربعة.
enum UserRole { owner, accountant, sales, viewer }

/// الخصائص العرضية للدور: الاسم العربي والوصف والأيقونة النصية.
extension UserRolePresentation on UserRole {
  String get label => switch (this) {
    UserRole.owner => 'المالك',
    UserRole.accountant => 'المحاسب',
    UserRole.sales => 'المبيعات',
    UserRole.viewer => 'مشاهدة فقط',
  };

  String get description => switch (this) {
    UserRole.owner => 'كل الصلاحيات — إدارة كاملة بلا قيود',
    UserRole.accountant =>
      'الفواتير والمصروفات والتقارير والحسابات والنسخ الاحتياطي',
    UserRole.sales => 'إنشاء الفواتير والتحصيل والعملاء',
    UserRole.viewer => 'عرض اللوحة والمستندات والتقارير دون تعديل',
  };
}

/// تحويل نص الدور المخزن في قاعدة البيانات إلى قيمة آمنة.
UserRole roleFromStorage(String raw) => UserRole.values.firstWhere(
  (r) => r.name == raw,
  orElse: () => UserRole.viewer,
);

/// الصلاحيات القابلة للفحص في الواجهة — كل بند يحمي منطقة واحدة.
enum AppPermission {
  viewDashboard,
  viewDocuments,
  createDocuments,
  editDocuments,
  deleteDocuments,
  recordPayments,
  manageCustomers,
  manageCatalog,
  recordExpenses,
  viewReports,
  manageAccounts,
  runIntelligence,
  manageBackup,
  manageSettings,
  manageSecurity,
  manageUsers,
}

/// مصفوفة الصلاحيات المرجعية — مصدر الحقيقة الوحيد للفحص.
/// المالك يُحسب من قائمة الصلاحيات كاملة عند الفحص بدل التكرار هنا.
final Map<UserRole, Set<AppPermission>> kRolePermissions = {
  UserRole.owner: Set<AppPermission>.from(AppPermission.values),
  UserRole.accountant: {
    AppPermission.viewDashboard,
    AppPermission.viewDocuments,
    AppPermission.createDocuments,
    AppPermission.editDocuments,
    AppPermission.recordPayments,
    AppPermission.manageCustomers,
    AppPermission.manageCatalog,
    AppPermission.recordExpenses,
    AppPermission.viewReports,
    AppPermission.manageAccounts,
    AppPermission.runIntelligence,
    AppPermission.manageBackup,
  },
  UserRole.sales: {
    AppPermission.viewDashboard,
    AppPermission.viewDocuments,
    AppPermission.createDocuments,
    AppPermission.editDocuments,
    AppPermission.recordPayments,
    AppPermission.manageCustomers,
    AppPermission.runIntelligence,
  },
  UserRole.viewer: {
    AppPermission.viewDashboard,
    AppPermission.viewDocuments,
    AppPermission.viewReports,
  },
};

/// فحص مباشر: هل هذا الدور يملك هذه الصلاحية؟
bool roleCan(UserRole role, AppPermission permission) =>
    kRolePermissions[role]?.contains(permission) ?? false;

/// ملف مستخدم محلي — صف في جدول app_users.
@immutable
class UserProfile {
  const UserProfile({
    this.id,
    required this.name,
    required this.role,
    this.pinHash = '',
    this.isActive = true,
    this.createdAtIso = '',
    this.lastActiveIso = '',
  });

  final int? id;
  final String name;
  final UserRole role;

  /// تجزئة PIN بصيغة salt:hash — فارغة تعني بلا رمز.
  final String pinHash;
  final bool isActive;
  final String createdAtIso;
  final String lastActiveIso;

  bool get hasPin => pinHash.isNotEmpty;

  UserProfile copyWith({
    int? id,
    String? name,
    UserRole? role,
    String? pinHash,
    bool? isActive,
    String? createdAtIso,
    String? lastActiveIso,
  }) => UserProfile(
    id: id ?? this.id,
    name: name ?? this.name,
    role: role ?? this.role,
    pinHash: pinHash ?? this.pinHash,
    isActive: isActive ?? this.isActive,
    createdAtIso: createdAtIso ?? this.createdAtIso,
    lastActiveIso: lastActiveIso ?? this.lastActiveIso,
  );

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'name': name,
    'role': role.name,
    'pin_hash': pinHash,
    'is_active': isActive ? 1 : 0,
    'created_at': createdAtIso,
    'last_active_at': lastActiveIso,
  };

  static UserProfile fromMap(Map<String, Object?> m) => UserProfile(
    id: m['id'] as int?,
    name: (m['name'] as String?) ?? '',
    role: roleFromStorage('${m['role']}'),
    pinHash: (m['pin_hash'] as String?) ?? '',
    isActive: ((m['is_active'] as int?) ?? 1) == 1,
    createdAtIso: (m['created_at'] as String?) ?? '',
    lastActiveIso: (m['last_active_at'] as String?) ?? '',
  );
}

/// التحقق من صحة بيانات مستخدم قبل الحفظ — يعيد رسالة عربية أو نصاً فارغاً.
///
/// [rawPin] هو الرمز الأصلي المقترح قبل التجزئة — تُفحص قوته هنا فقط
/// عند تعيين رمز جديد؛ التجزئة المخزنة لا تُفحص قوتها أبداً.
String validateUserProfile(
  UserProfile u, {
  List<UserProfile>? others,
  String? rawPin,
}) {
  final name = u.name.trim();
  if (name.isEmpty) return 'اسم المستخدم مطلوب';
  if (name.length > 40) return 'الاسم طويل جداً — 40 حرفاً كحد أقصى';
  if (rawPin != null && rawPin.isNotEmpty) {
    if (AppLockService.pinStrength(rawPin) < 2) {
      return 'رمز PIN يجب أن يكون 4 أرقام على الأقل';
    }
  }
  for (final o in others ?? const <UserProfile>[]) {
    // المستخدمان الجديدان كلاهما بلا معرف — يُعدّان سجلين مختلفين،
    // والتطابق يكون فقط عند تساوي معرف غير فارغ.
    final sameRecord = o.id != null && u.id != null && o.id == u.id;
    if (!sameRecord && o.name.trim() == name) {
      return 'يوجد مستخدم آخر بنفس الاسم';
    }
  }
  return '';
}

/// إعداد رمز PIN جديد لمستخدم وإرجاع التجزئة الجاهزة للتخزين.
Future<String> hashUserPin(String pin) => AppLockService.hashPin(pin);

/// التحقق من رمز مستخدم مقابل تجزئته المخزنة.
Future<bool> verifyUserPin(String pin, String stored) =>
    AppLockService.verifyPin(pin, stored);

/// مستودع المستخدمين: قراءة وكتابة جدول app_users.
///
/// يستقبل دالة تفتح قاعدة البيانات (أو معاملة) ليبقى قابلاً للاختبار
/// عبر sqflite_common_ffi دون أي افتراض عن المسار أو المنصة.
class UsersRepository {
  UsersRepository(this._open);

  /// فتح قاعدة البيانات أو معاملة كتابة واحدة.
  final Future<DatabaseExecutor> Function() _open;

  static const String table = 'app_users';

  /// كل المستخدمين مرتبين: المالك أولاً ثم بحسب الإنشاء.
  Future<List<UserProfile>> listAll() async {
    final db = await _open();
    final rows = await db.query(
      table,
      orderBy: "CASE role WHEN 'owner' THEN 0 ELSE 1 END, id",
    );
    return [for (final r in rows) UserProfile.fromMap(r)];
  }

  /// مستخدم واحد بالمعرف، أو null عند عدم الوجود.
  Future<UserProfile?> byId(int id) async {
    final db = await _open();
    final rows = await db.query(
      table,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : UserProfile.fromMap(rows.first);
  }

  /// إضافة مستخدم جديد — يعيد المعرّف.
  Future<int> add(UserProfile u) async {
    final db = await _open();
    return db.insert(table, u.toMap());
  }

  /// تحديث مستخدم قائم.
  Future<int> update(UserProfile u) async {
    final db = await _open();
    final id = u.id;
    if (id == null) return 0;
    return db.update(table, u.toMap(), where: 'id = ?', whereArgs: [id]);
  }

  /// حذف مستخدم — يُمنع حذف المالك على مستوى الجلسة.
  Future<int> delete(int id) async {
    final db = await _open();
    return db.delete(table, where: 'id = ?', whereArgs: [id]);
  }

  /// تحديث آخر نشاط للمستخدم.
  Future<void> touch(int id, String iso) async {
    final db = await _open();
    await db.update(
      table,
      {'last_active_at': iso},
      where: 'id = ?',
      whereArgs: [id],
    );
  }
}

/// جلسة الوصول الحالية: من هو المستخدم الفعّال وماذا يستطيع؟
///
/// ChangeNotifier حتى تعيد الواجهة الحساب فور تبديل المستخدم أو
/// تغيير دور الملف النشط.
class AccessSession extends ChangeNotifier {
  AccessSession(this._repo, {required this.nowIso});

  final UsersRepository _repo;
  final String Function() nowIso;

  List<UserProfile> _users = const [];
  UserProfile? _current;
  bool _loaded = false;

  /// كل المستخدمين المحملين.
  List<UserProfile> get users => List.unmodifiable(_users);

  /// المستخدم الفعّال — غير فارغ بعد أول تحميل ناجح.
  UserProfile? get current => _current;

  /// دور المستخدم الفعّال (مشاهدة فقط كقيمة آمنة قبل التحميل).
  UserRole get role => _current?.role ?? UserRole.viewer;

  /// هل اكتمل التحميل الأول؟
  bool get loaded => _loaded;

  /// هل المستخدم الحالي يملك الصلاحية المطلوبة؟
  bool can(AppPermission p) => roleCan(role, p);

  /// هل يوجد أكثر من مستخدم؟ (تُخفى واجهة التبديل عند مستخدم واحد)
  bool get multiUser => _users.length > 1;

  /// التحميل الأول: يبذر المالك تلقائياً في تثبيت جديد.
  ///
  /// مرن أمام تعذر قاعدة البيانات: عند الفشل يعمل بجلسة مالك مؤقتة
  /// في الذاكرة حتى لا يتعطل إقلاع التطبيق، ويُعاد التحميل لاحقاً.
  Future<void> load() async {
    try {
      _users = await _repo.listAll();
      if (_users.isEmpty) {
        final owner = UserProfile(
          name: 'المالك',
          role: UserRole.owner,
          createdAtIso: nowIso(),
          lastActiveIso: nowIso(),
        );
        final id = await _repo.add(owner);
        _users = [owner.copyWith(id: id)];
      }
    } catch (_) {
      // قاعدة البيانات غير جاهزة (أو بيئة بلا مصنع SQLite) —
      // جلسة مالك مؤقتة بلا معرف حتى تظل الواجهة صالحة.
      _users = [
        UserProfile(
          name: 'المالك',
          role: UserRole.owner,
          createdAtIso: nowIso(),
          lastActiveIso: nowIso(),
        ),
      ];
    }
    if (_current == null) {
      _current = _users.firstWhere(
        (u) => u.role == UserRole.owner,
        orElse: () => _users.first,
      );
    } else {
      // مزامنة الملف الفعّال مع أحدث بياناته بعد أي تعديل.
      final id = _current!.id;
      _current = _users.firstWhere(
        (u) => u.id == id,
        orElse: () => _users.first,
      );
    }
    _loaded = true;
    notifyListeners();
  }

  /// تبديل المستخدم الفعّال — يتحقق من PIN تلقائياً إن وُجد.
  ///
  /// يعيد نص خطأ عربياً أو نصاً فارغاً عند النجاح.
  Future<String> switchTo(int userId, {String pin = ''}) async {
    final target = _users.where((u) => u.id == userId).toList();
    if (target.isEmpty) return 'المستخدم غير موجود';
    final u = target.first;
    if (!u.isActive) return 'هذا المستخدم معطّل';
    if (u.hasPin && pin.isEmpty) return 'PIN_REQUIRED';
    if (u.hasPin && pin.isNotEmpty) {
      final ok = await verifyUserPin(pin, u.pinHash);
      if (!ok) return 'رمز المستخدم غير صحيح';
      // ترحيل كسول: إن كانت التجزئة قديمة (SHA-256) أعِد تجزئتها بـ PBKDF2.
      if (AppLockService.isLegacyPinHash(u.pinHash)) {
        try {
          final upgraded = await hashUserPin(pin);
          final migrated = u.copyWith(pinHash: upgraded);
          await _repo.update(migrated);
          _users = [
            for (final old in _users)
              if (old.id == u.id) migrated.copyWith(id: u.id) else old,
          ];
        } catch (_) {
          // الترقية اختيارية — لا توقف التبديل.
        }
      }
    }
    _current = u;
    await _repo.touch(userId, nowIso());
    notifyListeners();
    return '';
  }

  /// حفظ مستخدم (إضافة أو تعديل) مع فحص التكرار والصلاحيات.
  ///
  /// [actor] هو ملف المستخدم المنفّذ — يُشترط أن يملك manageUsers.
  Future<String> saveUser(
    UserProfile u, {
    required UserProfile? actor,
    String? newPin,
  }) async {
    if (actor == null || !roleCan(actor.role, AppPermission.manageUsers)) {
      return 'لا تملك صلاحية إدارة المستخدمين';
    }
    final withPin = (newPin != null && newPin.isNotEmpty)
        ? u.copyWith(pinHash: await hashUserPin(newPin))
        : u;
    final error = validateUserProfile(withPin, others: _users, rawPin: newPin);
    if (error.isNotEmpty) return error;
    if (u.id == null) {
      final id = await _repo.add(withPin);
      _users = [..._users, withPin.copyWith(id: id)];
    } else {
      await _repo.update(withPin);
      _users = [
        for (final old in _users)
          if (old.id == u.id) withPin.copyWith(id: u.id) else old,
      ];
      if (_current?.id == u.id) {
        _current = withPin.copyWith(id: u.id);
      }
    }
    notifyListeners();
    return '';
  }

  /// حذف مستخدم — المالك وحده يفعل ذلك، والمالك لا يُحذف أبداً.
  Future<String> deleteUser(int id, {required UserProfile? actor}) async {
    if (actor == null || !roleCan(actor.role, AppPermission.manageUsers)) {
      return 'لا تملك صلاحية إدارة المستخدمين';
    }
    final target = _users.where((u) => u.id == id).toList();
    if (target.isEmpty) return 'المستخدم غير موجود';
    if (target.first.role == UserRole.owner) return 'لا يمكن حذف المالك';
    if (_current?.id == id) return 'لا يمكن حذف المستخدم الفعّال حالياً';
    await _repo.delete(id);
    _users = [
      for (final u in _users)
        if (u.id != id) u,
    ];
    notifyListeners();
    return '';
  }

  /// تعطيل أو تفعيل مستخدم — المالك لا يُعطَّل.
  Future<String> setActive(
    int id,
    bool active, {
    required UserProfile? actor,
  }) async {
    if (actor == null || !roleCan(actor.role, AppPermission.manageUsers)) {
      return 'لا تملك صلاحية إدارة المستخدمين';
    }
    final target = _users.where((u) => u.id == id).toList();
    if (target.isEmpty) return 'المستخدم غير موجود';
    if (target.first.role == UserRole.owner && !active) {
      return 'لا يمكن تعطيل المالك';
    }
    final updated = target.first.copyWith(isActive: active);
    await _repo.update(updated);
    _users = [
      for (final u in _users)
        if (u.id == id) updated else u,
    ];
    notifyListeners();
    return '';
  }
}
