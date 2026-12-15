part of '../dashboard_screen.dart';

/// ترويسة لوحة القيادة: تحية حسب الوقت، والترويسة المتدرجة بأزرار
/// الملف التجاري والإعدادات وتبديل الوضع الليلي — منقولة
/// حرفياً من الملف الأصلي.

extension _DashboardHeader on DashboardScreen {
  String _greetingLabel() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'صباح الخير';
    if (hour < 17) return 'نهارك سعيد';
    return 'مساء الخير';
  }

  Widget _header(BuildContext context, String greeting, String orgName) {
    final dateLabel = fmtDate(nowIso());
    final headerTop = MediaQuery.of(context).size.width >= 960 ? 28.0 : 52.0;
    return Container(
      padding: EdgeInsets.fromLTRB(20, headerTop, 20, 24),
      decoration: BoxDecoration(
        gradient: AppTheme.primaryGradient,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
        boxShadow: AppTheme.softShadow(alpha: 0.25),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _headerAction(
                context,
                icon: Icons.storefront_outlined,
                tooltip: 'الملف الشخصي والنشاط التجاري',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const SettingsScreen(
                      initialSection: SettingsSection.business,
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  _headerAction(
                    context,
                    icon: Icons.settings_outlined,
                    tooltip: 'الإعدادات',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const SettingsScreen()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _headerAction(
                    context,
                    icon: Theme.of(context).brightness == Brightness.dark
                        ? Icons.light_mode_outlined
                        : Icons.dark_mode_outlined,
                    tooltip: Theme.of(context).brightness == Brightness.dark
                        ? 'الوضع النهاري'
                        : 'الوضع الليلي',
                    onTap: () => context.read<ThemeProvider>().toggle(),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  greeting,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  orgName.trim().isEmpty ? 'نشاطك التجاري' : orgName.trim(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Icon(
                Icons.calendar_today_rounded,
                size: 13,
                color: Colors.white.withValues(alpha: 0.7),
              ),
              const SizedBox(width: 6),
              Text(
                dateLabel,
                style: TextStyle(color: Colors.white, fontSize: 11.5),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _headerAction(
    BuildContext context, {
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(icon, size: 20, color: Colors.white),
          ),
        ),
      ),
    );
  }
}
