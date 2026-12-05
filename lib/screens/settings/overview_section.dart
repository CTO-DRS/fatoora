part of '../settings_screen.dart';

/// قسم النظرة العامة في شاشة الإعدادات: بناء بطاقة الترحيب وشبكة
/// بطاقات الأقسام المصفّاة حسب الصلاحيات، وودجة بطاقة القسم
/// [_SettingsCategoryCard].

extension _SettingsOverviewSection on _SettingsScreenState {
  Widget _buildOverview(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final width = MediaQuery.sizeOf(context).width;
    final columns = width >= 760 ? 3 : (width < 350 ? 1 : 2);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: AppTheme.primaryGradient,
            borderRadius: BorderRadius.circular(22),
            boxShadow: AppTheme.softShadow(alpha: 0.16),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: const Icon(Icons.tune_rounded, color: Colors.white),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'كل شيء في مكانه',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      'اختر القسم الذي تريد ضبطه',
                      style: TextStyle(color: Colors.white, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: Theme.of(context).colorScheme.primaryContainer,
              child: Icon(
                Icons.tour_outlined,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            title: const Text('معالج الإعداد الأولي'),
            subtitle: Text(
              settings.onboardingCompleted
                  ? 'راجع بيانات المنشأة وتفضيلات المستندات'
                  : 'استكمال الإعداد المحفوظ — الخطوة ${settings.onboardingStep + 1}',
            ),
            trailing: const Icon(Icons.arrow_forward_rounded),
            onTap: _openOnboarding,
          ),
        ),
        const SizedBox(height: 16),
        Builder(
          builder: (gridCtx) {
            final session = gridCtx.watch<AccessSession>();
            final visibleSections = [
              for (final s in SettingsSection.values)
                if (s.requiredPermission == null ||
                    session.can(s.requiredPermission!))
                  s,
            ];
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: visibleSections.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                mainAxisExtent: 148,
              ),
              itemBuilder: (context, index) {
                final section = visibleSections[index];
                return _SettingsCategoryCard(
                  section: section,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => SettingsScreen(initialSection: section),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }
}

class _SettingsCategoryCard extends StatelessWidget {
  const _SettingsCategoryCard({required this.section, required this.onTap});

  final SettingsSection section;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.75),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(section.icon, color: scheme.primary, size: 20),
              ),
              const Spacer(),
              Text(
                section.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.bold,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                section.description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 9.5,
                  height: 1.3,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
