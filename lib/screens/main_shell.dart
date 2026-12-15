import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../intelligence/models.dart' show InsightSeverity;
import '../security/access_control.dart';
import '../services/intelligence_provider.dart';
import '../services/theme_provider.dart';
import '../widgets/ui_kit.dart' show PressableScale;
import 'catalog_screen.dart';
import 'customers_screen.dart';
import 'dashboard_screen.dart';
import 'documents_screen.dart';
import 'command_center_screen.dart';
import 'expenses_screen.dart';
import 'assistant_screen.dart';
import 'payment_vouchers_screen.dart';
import 'receipt_vouchers_screen.dart';
import 'import_center_screen.dart';
import 'pos_screen.dart';
import 'business_templates_screen.dart';
import 'intelligence_screen.dart';
import 'reports_screen.dart';
import 'document_hub_screen.dart';
import 'debts_screen.dart';
import 'scan_screen.dart';
import 'settings_screen.dart';

/// فهرس التبويب النشط في القسيمة (تراقبه الشاشات للتنقل الذكي).
final ValueNotifier<int> mainTabIndex = ValueNotifier<int>(0);

/// قسيمة التنقل الرئيسية 2.3: خمسة تبويبات سفلية (الرئيسية،
/// المستندات، العملاء، الأصناف، الذكاء) مع حفظ حالة كل تبويب،
/// وشريط تنقل فاخر بحواف علوية مقوسة، وزر مركز الأوامر رفوعاً
/// فوق الشريط بلمسة تطبيقات عالمية، وقائمة إجراءات شبكية.
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;

  static const _screens = [
    DashboardScreen(),
    DocumentsScreen(),
    CustomersScreen(),
    CatalogScreen(),
    AssistantScreen(),
  ];

  void _goTab(int i) {
    if (_index == i) return;
    mainTabIndex.value = i;
    setState(() => _index = i);
  }

  /// مركز الأوامر الموحد (بحث + أوامر عربية) — يُستدعى من الإجراءات السريعة
  /// ومن الكوكب المرفوع. محمي بصلاحية runIntelligence: الحساب بلا
  /// هذه الصلاحية يرى رسالة توضيحية بدل الشاشة.
  void _openCommandCenter() {
    final session = context.read<AccessSession>();
    if (!session.can(AppPermission.runIntelligence)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'لا تملك صلاحية مركز الذكاء والأوامر — اطلبها من المالك',
          ),
        ),
      );
      return;
    }
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const CommandCenterScreen()));
  }

  /// قائمة الإجراءات السريعة الشبكية الفاخرة — مرشّحة حسب
  /// صلاحيات المستخدم الفعّال (المالك يرى الكل).
  void _openQuickActions() {
    final scheme = Theme.of(context).colorScheme;
    // ترشيح حسب دور المستخدم الفعّال — المالك يرى كل الإجراءات.
    final session = context.read<AccessSession>();
    bool can(AppPermission p) => session.can(p);
    final actions = <_QuickAction>[
      if (can(AppPermission.createDocuments))
        _QuickAction(
          label: 'سند قبض',
          subtitle: 'استلام مبلغ من عميل وإصدار سند PDF',
          icon: Icons.request_quote_rounded,
          color: const Color(0xFF059669),
          onTap: () => _push(const ReceiptVouchersScreen()),
        ),
      _QuickAction(
        label: 'سند صرف',
        subtitle: 'دفع مبلغ لمورد أو مصروف وإصدار سند PDF',
        icon: Icons.payments_rounded,
        color: const Color(0xFFEA580C),
        onTap: () => _push(const PaymentVouchersScreen()),
      ),
      _QuickAction(
        label: 'مركز الذكاء والتنبيهات',
        subtitle: 'تنبيهات وتحليلات نشاطك',
        icon: Icons.insights_rounded,
        color: const Color(0xFF7C3AED),
        onTap: () => _push(const IntelligenceScreen()),
      ),
      if (can(AppPermission.manageCatalog))
        _QuickAction(
          label: 'استيراد ذكي',
          subtitle: 'Excel و CSV و PDF وصور',
          icon: Icons.upload_file_rounded,
          color: const Color(0xFFD97706),
          onTap: () => _push(const ImportCenterScreen()),
        ),
      if (can(AppPermission.createDocuments))
        _QuickAction(
          label: 'كاشير سريع',
          subtitle: 'بيع بلمسة وفاتورة فورية',
          icon: Icons.point_of_sale_rounded,
          color: const Color(0xFF059669),
          onTap: () => _push(const PosScreen()),
        ),
      if (can(AppPermission.manageCatalog))
        _QuickAction(
          label: 'قوالب الأنشطة',
          subtitle: 'أصناف جاهزة لنشاطك',
          icon: Icons.dashboard_customize_rounded,
          color: const Color(0xFF0EA5E9),
          onTap: () => _push(const BusinessTemplatesScreen()),
        ),
      if (can(AppPermission.recordExpenses))
        _QuickAction(
          label: 'مصروفات',
          subtitle: 'تسجيل وتصنيف ذكي',
          icon: Icons.payments_rounded,
          color: const Color(0xFFDC2626),
          onTap: () => _push(const ExpensesScreen()),
        ),
      if (can(AppPermission.createDocuments))
        _QuickAction(
          label: 'مسح فاتورة',
          subtitle: 'قراءة ضوئية على الجهاز',
          icon: Icons.document_scanner_rounded,
          color: const Color(0xFF2563EB),
          onTap: () => _push(const ScanScreen(mode: 'invoice')),
        ),
      if (can(AppPermission.createDocuments))
        _QuickAction(
          label: 'مسح المستندات',
          subtitle: 'أي مستند: قص وقراءة وPDF وأرشفة',
          icon: Icons.document_scanner_outlined,
          color: const Color(0xFF0EA5E9),
          onTap: () => _push(const DocumentHubScreen()),
        ),
      if (can(AppPermission.viewReports))
        _QuickAction(
          label: 'الديون',
          subtitle: 'لي وعليّ، تذكير، كشف حساب',
          icon: Icons.handshake_rounded,
          color: const Color(0xFFD97706),
          onTap: () => _push(const DebtsScreen()),
        ),
      if (can(AppPermission.viewReports))
        _QuickAction(
          label: 'التقارير',
          subtitle: 'كشوف وتحليلات PDF',
          icon: Icons.assessment_rounded,
          color: const Color(0xFF8B5CF6),
          onTap: () => _push(const ReportsScreen()),
        ),
      if (can(AppPermission.runIntelligence))
        _QuickAction(
          label: 'مركز الأوامر',
          subtitle: 'اسأل ونفّذ بالعربية',
          icon: Icons.terminal_rounded,
          color: scheme.primary,
          onTap: () {
            Navigator.pop(context);
            _openCommandCenter();
          },
        ),
      if (can(AppPermission.manageSettings))
        _QuickAction(
          label: 'الإعدادات',
          subtitle: 'المؤسسة والضريبة والقفل',
          icon: Icons.settings_rounded,
          color: AppIconFallback.color,
          onTap: () => _push(const SettingsScreen()),
        ),
    ];
    if (actions.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'حسابك الحالي (مشاهدة فقط) لا يملك أي إجراء كتابة — اطلب من المالك ترقية صلاحيتك',
          ),
        ),
      );
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: scheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 12, right: 4),
                child: Text(
                  'إجراءات سريعة',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.85,
                children: [for (final a in actions) _QuickActionTile(a: a)],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// فتح شاشة داخلية مع إغلاق الورقة إن كانت مفتوحة.
  void _push(Widget screen) {
    Navigator.pop(context);
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
  }

  @override
  void initState() {
    super.initState();
    mainTabIndex.addListener(_onTabSignal);
  }

  @override
  void dispose() {
    mainTabIndex.removeListener(_onTabSignal);
    super.dispose();
  }

  void _onTabSignal() {
    if (!mounted) return;
    final v = mainTabIndex.value;
    if (v != _index) setState(() => _index = v);
  }

  Widget _buildDesktopNavigationRail(
    BuildContext context, {
    required bool extended,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Consumer<IntelligenceProvider>(
      builder: (context, intelligence, _) {
        final criticalCount = (intelligence.report?.insights ?? const [])
            .where(
              (i) =>
                  i.severity == InsightSeverity.critical ||
                  i.severity == InsightSeverity.warning,
            )
            .length;
        final hasAlerts = criticalCount > 0;
        return NavigationRail(
          selectedIndex: _index,
          onDestinationSelected: _goTab,
          extended: extended,
          labelType: extended ? null : NavigationRailLabelType.all,
          backgroundColor: scheme.surface,
          indicatorColor: scheme.secondaryContainer,
          leading: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Tooltip(
              message: 'فاتورة | Fatoora',
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.asset(
                      'assets/icon/fatoora_windows_icon.png',
                      width: 48,
                      height: 48,
                      fit: BoxFit.contain,
                    ),
                  ),
                  if (extended) ...[
                    const SizedBox(height: 8),
                    Text(
                      'فاتورة',
                      style: TextStyle(
                        color: scheme.onSurface,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    Text(
                      'Fatoora',
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          trailing: Padding(
            padding: const EdgeInsets.only(top: 20, bottom: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _CommandOrb(
                  hasAlerts: hasAlerts,
                  alertCount: criticalCount,
                  onTap: _openCommandCenter,
                  onLongPress: _openQuickActions,
                ),
                if (extended) ...[
                  const SizedBox(height: 6),
                  Text(
                    'مركز الأوامر',
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 11,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                IconButton(
                  tooltip: 'إجراءات سريعة',
                  onPressed: _openQuickActions,
                  icon: const Icon(Icons.grid_view_rounded),
                ),
                if (extended)
                  Text(
                    'إجراءات سريعة',
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 11,
                    ),
                  ),
              ],
            ),
          ),
          destinations: [
            const NavigationRailDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: Text('الرئيسية'),
            ),
            const NavigationRailDestination(
              icon: Icon(Icons.receipt_long_outlined),
              selectedIcon: Icon(Icons.receipt_long_rounded),
              label: Text('المستندات'),
            ),
            const NavigationRailDestination(
              icon: Icon(Icons.people_alt_outlined),
              selectedIcon: Icon(Icons.people_alt_rounded),
              label: Text('العملاء'),
            ),
            const NavigationRailDestination(
              icon: Icon(Icons.inventory_2_outlined),
              selectedIcon: Icon(Icons.inventory_2_rounded),
              label: Text('الأصناف'),
            ),
            NavigationRailDestination(
              icon: _IntelligenceIcon(hasAlerts: hasAlerts),
              selectedIcon: const Icon(Icons.auto_awesome),
              label: const Text('المساعد'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 960;
        final isExtendedRail = constraints.maxWidth >= 1280;
        return Scaffold(
          body: isDesktop
              ? Row(
                  children: [
                    _buildDesktopNavigationRail(
                      context,
                      extended: isExtendedRail,
                    ),
                    SizedBox(
                      width: 1,
                      height: double.infinity,
                      child: ColoredBox(color: scheme.outlineVariant),
                    ),
                    Expanded(
                      child: ColoredBox(
                        color: scheme.surfaceContainerLowest,
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1480),
                            child: IndexedStack(
                              index: _index,
                              children: _screens,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                )
              : IndexedStack(index: _index, children: _screens),
          bottomNavigationBar: isDesktop
              ? null
              : Consumer<IntelligenceProvider>(
                  builder: (context, intelligence, _) {
                    final criticalCount =
                        (intelligence.report?.insights ?? const [])
                            .where(
                              (i) =>
                                  i.severity == InsightSeverity.critical ||
                                  i.severity == InsightSeverity.warning,
                            )
                            .length;
                    final hasAlerts = criticalCount > 0;
                    return SizedBox(
                      height: 86,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          // الشريط الرئيسي بحواف علوية مقوسة وظل ناعم.
                          Align(
                            alignment: Alignment.bottomCenter,
                            child: Container(
                              height: 74,
                              decoration: BoxDecoration(
                                color: scheme.surface,
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(24),
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(
                                      alpha: isDark ? 0.42 : 0.07,
                                    ),
                                    blurRadius: 18,
                                    offset: const Offset(0, -5),
                                  ),
                                ],
                              ),
                              child: NavigationBar(
                                selectedIndex: _index,
                                onDestinationSelected: _goTab,
                                height: 74,
                                backgroundColor: Colors.transparent,
                                destinations: [
                                  const NavigationDestination(
                                    icon: Icon(Icons.home_outlined),
                                    selectedIcon: Icon(Icons.home_rounded),
                                    label: 'الرئيسية',
                                  ),
                                  const NavigationDestination(
                                    icon: Icon(Icons.receipt_long_outlined),
                                    selectedIcon: Icon(
                                      Icons.receipt_long_rounded,
                                    ),
                                    label: 'المستندات',
                                  ),
                                  const NavigationDestination(
                                    icon: Icon(Icons.people_alt_outlined),
                                    selectedIcon: Icon(
                                      Icons.people_alt_rounded,
                                    ),
                                    label: 'العملاء',
                                  ),
                                  const NavigationDestination(
                                    icon: Icon(Icons.inventory_2_outlined),
                                    selectedIcon: Icon(
                                      Icons.inventory_2_rounded,
                                    ),
                                    label: 'الأصناف',
                                  ),
                                  NavigationDestination(
                                    icon: _IntelligenceIcon(
                                      hasAlerts: hasAlerts,
                                    ),
                                    selectedIcon: const Icon(
                                      Icons.auto_awesome,
                                    ),
                                    label: 'المساعد',
                                  ),
                                ],
                              ),
                            ),
                          ),
                          // كوكب الذكاء: زر مركز الأوامر رفوع فوق الشريط (نهاية RTL).
                          Positioned(
                            top: -14,
                            left: 14,
                            child: _CommandOrb(
                              hasAlerts: hasAlerts,
                              alertCount: criticalCount,
                              onTap: _openCommandCenter,
                              onLongPress: _openQuickActions,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        );
      },
    );
  }
}

/// إجراء سريع ضمن القائمة الشبكية.
class _QuickAction {
  const _QuickAction({
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String label;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
}

/// لون احتياطي ثابت (لون الهوية) لقائمة الإجراءات.
class AppIconFallback {
  static const Color color = Color(0xFF059669);
}

/// بلاطة الإجراء السريع داخل الورقة الشبكية.
class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({required this.a});

  final _QuickAction a;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PressableScale(
      onTap: a.onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: a.color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(a.icon, size: 19, color: a.color),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    a.label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                      color: scheme.onSurface,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 1),
                  Text(
                    a.subtitle,
                    style: TextStyle(
                      fontSize: 9.5,
                      color: scheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// زر مركز الأوامر المرفوع: دائرة بتدرج زمردي وإطار ذهبي
/// مع نقطة تنبيه ذهبية عند وجود رؤى حرجة.
class _CommandOrb extends StatelessWidget {
  const _CommandOrb({
    required this.hasAlerts,
    required this.alertCount,
    required this.onTap,
    required this.onLongPress,
  });

  final bool hasAlerts;
  final int alertCount;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Tooltip(
      message: 'مركز الأوامر — اضغط طويلاً للإجراءات السريعة',
      child: GestureDetector(
        onLongPress: onLongPress,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                  colors: [Color(0xFF059669), Color(0xFF065F46)],
                ),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFFE3B65A).withValues(alpha: 0.75)
                      : const Color(0xFFD9A441),
                  width: 2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.20),
                    blurRadius: 14,
                    offset: const Offset(0, 5),
                  ),
                  BoxShadow(
                    color: const Color(0xFF059669).withValues(alpha: 0.30),
                    blurRadius: 22,
                    spreadRadius: -4,
                  ),
                ],
              ),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Center(
                    child: Icon(
                      Icons.terminal_rounded,
                      color: Colors.white,
                      size: 24,
                    ),
                  ),
                  if (hasAlerts)
                    Positioned(
                      top: 5,
                      left: 5,
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        constraints: const BoxConstraints(minWidth: 17),
                        decoration: const BoxDecoration(
                          color: Color(0xFFD9A441),
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          alertCount > 9 ? '9+' : '$alertCount',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 8.5,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF064E3B),
                            height: 1.1,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// أيقونة الذكاء مع نقطة تنبيه عند وجود رؤى حرجة.
class _IntelligenceIcon extends StatelessWidget {
  const _IntelligenceIcon({required this.hasAlerts});

  final bool hasAlerts;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        const Icon(Icons.auto_awesome_outlined),
        if (hasAlerts)
          Positioned(
            top: -2,
            left: -2,
            child: Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: const Color(0xFFDC2626),
                shape: BoxShape.circle,
                border: Border.all(
                  color: Theme.of(context).colorScheme.surface,
                  width: 1.2,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// زر تبديل الوضع الليلي الموحد (يُستخدم في رؤوس الشاشات).
Widget themeToggleAction(BuildContext context) {
  return Consumer<ThemeProvider>(
    builder: (context, theme, _) => IconButton(
      icon: Icon(
        theme.isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
      ),
      tooltip: theme.isDark ? 'الوضع النهاري' : 'الوضع الليلي',
      onPressed: () => context.read<ThemeProvider>().toggle(),
    ),
  );
}

/// غلاف بسيط لعناوين الشاشات الداخلية (عملاء/أصناف/تقارير).
class ScreenTitle extends StatelessWidget {
  const ScreenTitle({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(title);
  }
}
