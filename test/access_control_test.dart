import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fatoora/database/db_helper.dart';
import 'package:fatoora/security/access_control.dart';

void main() {
  group('مصفوفة الصلاحيات', () {
    test('المالك يملك كل الصلاحيات بلا استثناء', () {
      for (final p in AppPermission.values) {
        expect(roleCan(UserRole.owner, p), isTrue, reason: p.name);
      }
    });

    test('المحاسب: مالي وتقارير وحسابات، ولا يدير المستخدمين أو الأمان', () {
      expect(
        roleCan(UserRole.accountant, AppPermission.createDocuments),
        isTrue,
      );
      expect(
        roleCan(UserRole.accountant, AppPermission.recordExpenses),
        isTrue,
      );
      expect(roleCan(UserRole.accountant, AppPermission.viewReports), isTrue);
      expect(
        roleCan(UserRole.accountant, AppPermission.manageAccounts),
        isTrue,
      );
      expect(roleCan(UserRole.accountant, AppPermission.manageBackup), isTrue);
      expect(
        roleCan(UserRole.accountant, AppPermission.deleteDocuments),
        isFalse,
      );
      expect(roleCan(UserRole.accountant, AppPermission.manageUsers), isFalse);
      expect(
        roleCan(UserRole.accountant, AppPermission.manageSecurity),
        isFalse,
      );
      expect(
        roleCan(UserRole.accountant, AppPermission.manageSettings),
        isFalse,
      );
    });

    test('المبيعات: فواتير وتحصيل وعملاء، بلا تقارير أو مصروفات', () {
      expect(roleCan(UserRole.sales, AppPermission.createDocuments), isTrue);
      expect(roleCan(UserRole.sales, AppPermission.recordPayments), isTrue);
      expect(roleCan(UserRole.sales, AppPermission.manageCustomers), isTrue);
      expect(roleCan(UserRole.sales, AppPermission.viewReports), isFalse);
      expect(roleCan(UserRole.sales, AppPermission.recordExpenses), isFalse);
      expect(roleCan(UserRole.sales, AppPermission.manageBackup), isFalse);
      expect(roleCan(UserRole.sales, AppPermission.manageUsers), isFalse);
    });

    test('المشاهدة فقط: قراءة فقط — لا كتابة إطلاقاً', () {
      expect(roleCan(UserRole.viewer, AppPermission.viewDashboard), isTrue);
      expect(roleCan(UserRole.viewer, AppPermission.viewDocuments), isTrue);
      expect(roleCan(UserRole.viewer, AppPermission.viewReports), isTrue);
      for (final p in AppPermission.values) {
        if (p == AppPermission.viewDashboard ||
            p == AppPermission.viewDocuments ||
            p == AppPermission.viewReports) {
          continue;
        }
        expect(roleCan(UserRole.viewer, p), isFalse, reason: p.name);
      }
    });
  });

  group('تحويل الأدوار والمستخدمين', () {
    test('roleFromStorage يعيد المشاهدة للقيم غير المعروفة', () {
      expect(roleFromStorage('owner'), UserRole.owner);
      expect(roleFromStorage('accountant'), UserRole.accountant);
      expect(roleFromStorage('sales'), UserRole.sales);
      expect(roleFromStorage('viewer'), UserRole.viewer);
      expect(roleFromStorage('bogus'), UserRole.viewer);
    });

    test('التحويل إلى صف قاعدة البيانات وعودته يحفظ كل الحقول', () {
      final u = UserProfile(
        id: 7,
        name: 'أحمد',
        role: UserRole.accountant,
        pinHash: 'salt:hash',
        createdAtIso: '2026-01-01T00:00:00.000',
        lastActiveIso: '2026-01-02T00:00:00.000',
      );
      final back = UserProfile.fromMap(u.toMap());
      expect(back.id, 7);
      expect(back.name, 'أحمد');
      expect(back.role, UserRole.accountant);
      expect(back.pinHash, 'salt:hash');
      expect(back.isActive, isTrue);
      expect(back.hasPin, isTrue);
    });

    test('التحقق من بيانات المستخدم يلتقط الاسم الفارغ والتكرار', () {
      final a = UserProfile(name: 'سالم', role: UserRole.sales);
      final b = UserProfile(name: 'سالم', role: UserRole.viewer);
      expect(validateUserProfile(a), '');
      expect(validateUserProfile(b, others: [a]), 'يوجد مستخدم آخر بنفس الاسم');
      expect(
        validateUserProfile(
          const UserProfile(name: '  ', role: UserRole.viewer),
        ),
        'اسم المستخدم مطلوب',
      );
    });
  });

  group('الجلسة والمستودع على قاعدة معزولة', () {
    late DbHelper helper;
    TargetPlatform? previousPlatform;

    setUp(() async {
      previousPlatform = debugDefaultTargetPlatformOverride;
      // مصنع FFI للقاعدة داخل بيئة الاختبار — كما في اختبار التهيئة.
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      helper = await DbHelper.openForTesting();
    });

    tearDown(() async {
      await (await helper.database).close();
      debugDefaultTargetPlatformOverride = previousPlatform;
    });

    test('بذر المالك تلقائياً في قاعدة جديدة وحجب حذفه', () async {
      final session = AccessSession(
        UsersRepository(() => helper.database),
        nowIso: () => '2026-01-01T00:00:00.000',
      );
      await session.load();
      expect(session.users.length, 1);
      expect(session.current!.role, UserRole.owner);
      expect(session.can(AppPermission.manageUsers), isTrue);

      final error = await session.deleteUser(
        session.current!.id!,
        actor: session.current,
      );
      expect(error, 'لا يمكن حذف المالك');
    });

    test('إضافة محاسب والتبديل إليه يقلص الصلاحيات فعلياً', () async {
      final session = AccessSession(
        UsersRepository(() => helper.database),
        nowIso: () => '2026-01-01T00:00:00.000',
      );
      await session.load();
      final err = await session.saveUser(
        const UserProfile(name: 'المحاسب فهد', role: UserRole.accountant),
        actor: session.current,
      );
      expect(err, '');
      expect(session.users.length, 2);

      final accountant = session.users.firstWhere(
        (u) => u.role == UserRole.accountant,
      );
      final switchErr = await session.switchTo(accountant.id!);
      expect(switchErr, '');
      expect(session.role, UserRole.accountant);
      expect(session.can(AppPermission.createDocuments), isTrue);
      expect(session.can(AppPermission.manageUsers), isFalse);

      // المحاسب لا يستطيع إدارة المستخدمين.
      final denied = await session.saveUser(
        const UserProfile(name: 'محاول', role: UserRole.viewer),
        actor: session.current,
      );
      expect(denied, 'لا تملك صلاحية إدارة المستخدمين');
    });

    test('مستخدم برمز PIN يطلب الرمز عند التبديل ويرفض الخطأ', () async {
      final session = AccessSession(
        UsersRepository(() => helper.database),
        nowIso: () => '2026-01-01T00:00:00.000',
      );
      await session.load();
      final err = await session.saveUser(
        const UserProfile(name: 'بائع', role: UserRole.sales),
        actor: session.current,
        newPin: '4321',
      );
      expect(err, '');
      final seller = session.users.firstWhere((u) => u.role == UserRole.sales);
      expect(seller.hasPin, isTrue);

      // بدون رمز: PIN_REQUIRED.
      expect(await session.switchTo(seller.id!), 'PIN_REQUIRED');
      // رمز خاطئ يُرفض.
      final wrong = await session.switchTo(seller.id!, pin: '0000');
      expect(wrong, 'رمز المستخدم غير صحيح');
      // رمز صحيح ينجح.
      final ok = await session.switchTo(seller.id!, pin: '4321');
      expect(ok, '');
      expect(session.role, UserRole.sales);
    });

    test('تعطيل مستخدم يمنع التبديل إليه، والمالك لا يُعطَّل', () async {
      final session = AccessSession(
        UsersRepository(() => helper.database),
        nowIso: () => '2026-01-01T00:00:00.000',
      );
      await session.load();
      await session.saveUser(
        const UserProfile(name: 'مشاهد', role: UserRole.viewer),
        actor: session.current,
      );
      final viewer = session.users.firstWhere((u) => u.role == UserRole.viewer);

      final err = await session.setActive(
        viewer.id!,
        false,
        actor: session.current,
      );
      expect(err, '');
      expect(await session.switchTo(viewer.id!), 'هذا المستخدم معطّل');

      final ownerErr = await session.setActive(
        session.current!.id!,
        false,
        actor: session.current,
      );
      expect(ownerErr, 'لا يمكن تعطيل المالك');
    });

    test('الترحيل v12 يبني الجدول بقيوده — إدخال دور غير معروف يفشل', () async {
      final db = await helper.database;
      expect(
        () => db.insert('app_users', {
          'name': 'متسلل',
          'role': 'superadmin',
          'pin_hash': '',
          'is_active': 1,
          'created_at': '2026-01-01T00:00:00.000',
          'last_active_at': '',
        }),
        throwsException,
      );
    });
  });
}
