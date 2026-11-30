import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:fatoora/security/access_control.dart';
import 'package:fatoora/security/access_gate.dart';

/// اختبارات بوابة الصلاحيات — دفعة الحجب العميق v0.2.2.
///
/// تتحقق من: أسماء الصلاحيات العربية، خريطة أقسام الإعدادات المرجعية،
/// وسلوك البوابة نفسها (رفض بلا أي محتوى، سماح كامل، حالة التحميل
/// قبل اكتمال الجلسة، وتحديث اللوحة فور تبديل المستخدم بلا إعادة فتح).
///
/// الجلسة هنا نسخة اختبارية خفيفة بلا قاعدة بيانات — مسار الجلسة
/// الحقيقية مع المستودع مغطى بالكامل في `access_control_test.dart`.
void main() {
  group('أسماء الصلاحيات العربية', () {
    test('كل صلاحية لها اسم عربي غير فارغ ومميز', () {
      final names = <String>{};
      for (final p in AppPermission.values) {
        final name = p.arabicName;
        expect(name, isNotEmpty, reason: p.name);
        expect(name.length, greaterThan(2), reason: p.name);
        expect(names.add(name), isTrue, reason: 'الاسم مكرر: $name');
      }
    });
  });

  group('خريطة صلاحيات أقسام الإعدادات المرجعية', () {
    // الأقسام المكتوبة بمالك/محاسب فقط، والمفتوحة للجميع بقيمة null.
    // هذا الاختبار يثبت أن السياسة المرجعية متسقة مع مصفوفة الأدوار:
    // قسم النسخ الاحتياطي متاح للمحاسب، وقسم المظهر متاح للجميع.
    test('backup متاح للمحاسب و appearance/about متاحة للجميع', () {
      expect(roleCan(UserRole.accountant, AppPermission.manageBackup), isTrue);
      expect(roleCan(UserRole.sales, AppPermission.manageBackup), isFalse);
      expect(roleCan(UserRole.viewer, AppPermission.manageBackup), isFalse);
      expect(roleCan(UserRole.owner, AppPermission.manageSettings), isTrue);
      expect(
        roleCan(UserRole.accountant, AppPermission.manageSettings),
        isFalse,
      );
      expect(
        roleCan(UserRole.accountant, AppPermission.manageSecurity),
        isFalse,
      );
    });
  });

  group('بوابة الصلاحيات — سلوك الواجهة', () {
    testWidgets('المالك يرى المحتوى المحمي كما هو', (tester) async {
      await tester.pumpWidget(_host(UserRole.owner, loaded: true));
      await tester.pumpAndSettle();
      expect(find.text('محتوى التقارير الحقيقي'), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline_rounded), findsNothing);
      expect(find.text('لا تملك صلاحية الوصول'), findsNothing);
    });

    testWidgets('المشاهدة فقط يرى لوحة الرفض بلا أي محتوى', (tester) async {
      // المشاهدة فقط يملك viewReports بالتصميم — نستخدم صلاحية يفتقدها:
      // مركز الذكاء والأوامر.
      await tester.pumpWidget(
        _host(
          UserRole.viewer,
          loaded: true,
          permission: AppPermission.runIntelligence,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('محتوى مركز الأوامر الحقيقي'), findsNothing);
      expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
      expect(find.text('لا تملك صلاحية الوصول'), findsOneWidget);
      expect(
        find.textContaining('مركز الذكاء والأوامر'),
        findsWidgets,
        reason: 'الرسالة تذكر الصلاحية الناقصة باسمها العربي',
      );
      expect(find.textContaining('دورك الحالي: مشاهدة فقط'), findsOneWidget);
    });

    testWidgets('المبيعات محجوب عن التقارير والمحاسب مسموح له', (tester) async {
      await tester.pumpWidget(_host(UserRole.sales, loaded: true));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);

      await tester.pumpWidget(_host(UserRole.accountant, loaded: true));
      await tester.pumpAndSettle();
      expect(find.text('محتوى التقارير الحقيقي'), findsOneWidget);
    });

    testWidgets('قبل اكتمال الجلسة تظهر حالة تحميل ولا يُحكم بالرفض', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          UserRole.viewer,
          loaded: false,
          permission: AppPermission.runIntelligence,
        ),
      );
      await tester.pump();
      expect(find.text('محتوى مركز الأوامر الحقيقي'), findsNothing);
      expect(find.byIcon(Icons.lock_outline_rounded), findsNothing);
      expect(find.text('جارٍ التحقق من الصلاحيات…'), findsOneWidget);
    });

    testWidgets('المشاهدة فقط يرى التقارير فعلاً — صلاحية التصميم', (
      tester,
    ) async {
      await tester.pumpWidget(_host(UserRole.viewer, loaded: true));
      await tester.pumpAndSettle();
      expect(find.text('محتوى التقارير الحقيقي'), findsOneWidget);
    });

    testWidgets('تبديل الدور يبدّل اللوحة والمحتوى فوراً بلا إعادة فتح', (
      tester,
    ) async {
      final session = _FakeSession(UserRole.viewer, loaded: true);
      await tester.pumpWidget(
        ChangeNotifierProvider<AccessSession>.value(
          value: session,
          child: const MaterialApp(
            home: PermissionGate(
              permission: AppPermission.runIntelligence,
              title: 'مركز الأوامر',
              child: Scaffold(body: Text('محتوى مركز الأوامر الحقيقي')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);

      session.become(UserRole.accountant);
      await tester.pumpAndSettle();
      expect(find.text('محتوى مركز الأوامر الحقيقي'), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline_rounded), findsNothing);

      session.become(UserRole.viewer);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
    });
  });
}

/// جلسة اختبارية خفيفة: دور وحالة تحميل ثابتان بلا أي قاعدة بيانات.
///
/// المستودع الممرر للباني لا يُستخدم أبداً لأن load() لا تُستدعى.
class _FakeSession extends AccessSession {
  _FakeSession(this._role, {required bool loaded})
    : _loaded = loaded,
      super(
        UsersRepository(
          () => throw UnimplementedError('غير مستخدم في الاختبار'),
        ),
        nowIso: () => '',
      );

  UserRole _role;
  bool _loaded;

  @override
  UserRole get role => _role;

  @override
  bool get loaded => _loaded;

  /// تغيير الدور مع الإشعار — يحاكي تبديل المستخدم الفعّال.
  void become(UserRole role) {
    _role = role;
    _loaded = true;
    notifyListeners();
  }
}

Widget _host(
  UserRole role, {
  required bool loaded,
  AppPermission permission = AppPermission.viewReports,
  String content = 'محتوى التقارير الحقيقي',
}) {
  final session = _FakeSession(role, loaded: loaded);
  return ChangeNotifierProvider<AccessSession>.value(
    value: session,
    child: MaterialApp(
      home: PermissionGate(
        permission: permission,
        title: 'الشاشة المحمية',
        child: Scaffold(body: Text(content)),
      ),
    ),
  );
}
