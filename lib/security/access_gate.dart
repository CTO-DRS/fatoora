/// بوابة الصلاحيات في الواجهة — الحجب الفعلي على مستوى الشاشات.
///
/// دفعة v0.2.2 تكمل ما بدأته دفعة v0.2.1: كانت الصلاحيات تحمي نقاط
/// الدخول الرئيسية (الإجراءات السريعة وزر المستند الجديد) فقط، أما
/// الشاشات نفسها فكانت تفتح لمن يصل إليها من أي مسار آخر. هذه
/// البوابة تجعل كل شاشة محمية تعرض لوحة «لا تملك صلاحية» بدل
/// محتواها عند غياب الصلاحية المطلوبة، مع حالة تحميل صريحة قبل
/// اكتمال جلسة الوصول حتى لا تومض المحمية قبل الحكم.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'access_control.dart';

/// الاسم العربي الودّي لكل صلاحية — يظهر في لوحة الرفض ليوضح
/// للمستخدم ماذا ينقصه بالضبط بدل اسم تقني إنجليزي.
extension AppPermissionArabic on AppPermission {
  String get arabicName => switch (this) {
    AppPermission.viewDashboard => 'عرض لوحة القيادة',
    AppPermission.viewDocuments => 'عرض المستندات',
    AppPermission.createDocuments => 'إنشاء المستندات',
    AppPermission.editDocuments => 'تعديل المستندات',
    AppPermission.deleteDocuments => 'حذف المستندات',
    AppPermission.recordPayments => 'تسجيل الدفعات والتحصيل',
    AppPermission.manageCustomers => 'إدارة العملاء',
    AppPermission.manageCatalog => 'إدارة الأصناف والمخزون',
    AppPermission.recordExpenses => 'المصروفات',
    AppPermission.viewReports => 'التقارير المالية',
    AppPermission.manageAccounts => 'دليل الحسابات والقيود',
    AppPermission.runIntelligence => 'مركز الذكاء والأوامر',
    AppPermission.manageBackup => 'النسخ الاحتياطي والاستعادة',
    AppPermission.manageSettings => 'إعدادات المنشأة والطباعة',
    AppPermission.manageSecurity => 'الأمان وقفل التطبيق',
    AppPermission.manageUsers => 'إدارة المستخدمين والصلاحيات',
  };
}

/// لوحة «لا تملك صلاحية» — أيقونة قفل ورسالة تحدد الدور الحالي
/// والصلاحية الناقصة وإرشاد لطلب الترقية من المالك.
///
/// قابلة لإعادة الاستخدام داخل أي شاشة أو قسم (تستعملها البوابة
/// الكاملة للأشاشات وأقسام الإعدادات العميقة معاً).
class NoPermissionPanel extends StatelessWidget {
  const NoPermissionPanel({
    super.key,
    required this.permission,
    this.title = 'لا تملك صلاحية الوصول',
    this.compact = false,
  });

  /// الصلاحية الناقصة التي يُبنى عليها نص الرسالة.
  final AppPermission permission;

  /// عنوان أعلى اللوحة.
  final String title;

  /// الوضع المضغوط للأقسام الداخلية (بلا أيقونة كبيرة وبلا مساحات واسعة).
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final session = context.watch<AccessSession>();
    final roleLabel = session.loaded
        ? 'دورك الحالي: ${session.role.label}'
        : 'جارٍ تحميل حسابك…';
    return Center(
      child: Padding(
        padding: EdgeInsets.all(compact ? 14 : 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!compact) ...[
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: scheme.errorContainer.withValues(alpha: 0.55),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.lock_outline_rounded,
                  size: 34,
                  color: scheme.onErrorContainer,
                ),
              ),
              const SizedBox(height: 16),
            ],
            Text(
              title,
              style: TextStyle(
                fontSize: compact ? 14 : 16.5,
                fontWeight: FontWeight.bold,
                color: scheme.onSurface,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'هذه الشاشة تحتاج صلاحية «${permission.arabicName}».',
              style: TextStyle(
                fontSize: compact ? 11.5 : 13,
                height: 1.5,
                color: scheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              '$roleLabel — لترقية صلاحيتك تواصل مع المالك '
              'أو غيّر الحساب من الإعدادات ← الأمان ← المستخدمون.',
              style: TextStyle(
                fontSize: compact ? 10.5 : 12,
                height: 1.6,
                color: scheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

/// بوابة شاشة كاملة: تُبني مكان السكافولد المحمي.
///
/// - قبل اكتمال جلسة الوصول: سكافولد تحميل صغير (لا يكشف المحتوى
///   المحمي ولا يحكم بالرفض قبل الجلسة).
/// - مع الصلاحية: يبني [child] كما هو.
/// - بلا الصلاحية: سكافولد بعنوان الشاشة ولوحة الرفض.
///
/// تستمع لجلسة الوصول عبر Consumer فتتحدث الواجهة فور تبديل
/// المستخدم أو تغيير دور الملف النشط دون إعادة فتح الشاشة.
class PermissionGate extends StatelessWidget {
  const PermissionGate({
    super.key,
    required this.permission,
    required this.title,
    required this.child,
    this.actions,
  });

  /// الصلاحية المطلوبة لرؤية المحتوى.
  final AppPermission permission;

  /// عنوان الشاشة الظاهر في شريط الحمولة ولوحة الرفض.
  final String title;

  /// المحتوى المحمي.
  final Widget child;

  /// أزرار شريط التطبيق الظاهرة فقط عند السماح.
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Consumer<AccessSession>(
      builder: (context, session, _) {
        if (!session.loaded) {
          return Scaffold(
            appBar: AppBar(title: Text(title)),
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(strokeWidth: 2.4),
                  const SizedBox(height: 14),
                  Text(
                    'جارٍ التحقق من الصلاحيات…',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        if (!session.can(permission)) {
          return Scaffold(
            appBar: AppBar(title: Text(title)),
            body: NoPermissionPanel(permission: permission),
          );
        }
        return child;
      },
    );
  }
}
