part of '../settings_screen.dart';

/// أقسام الإعدادات — المحتوى (ج): مجموعات الأمان والمظهر
/// والنسخ الاحتياطي وحول التطبيق.

extension _SettingsContentC on _SettingsScreenState {
  List<Widget> _buildSecurityGroup(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return [
      if (widget.initialSection == SettingsSection.security) ...[
        _Section(
          title: 'قفل التطبيق والأمان',
          subtitle:
              'حماية بياناتك برمز أو بصمة، مع إخفاء المحتوى من معاينة التطبيقات.',
          child: Consumer<SettingsProvider>(
            builder: (context, settings, _) {
              return Column(
                children: [
                  if (!settings.appLockConfigured)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.lock_outline_rounded,
                        color: scheme.primary,
                      ),
                      title: const Text('تعيين رمز القفل'),
                      subtitle: const Text(
                        'رمز رقمي يُخزن كتجزئة فقط + بصمة إن دعم جهازك',
                        style: TextStyle(fontSize: 11.5),
                      ),
                      trailing: const Icon(Icons.chevron_left_rounded),
                      onTap: _setLockPin,
                    )
                  else ...[
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      secondary: Icon(
                        Icons.lock_outline_rounded,
                        color: scheme.primary,
                      ),
                      title: const Text(
                        'قفل التطبيق',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(
                        settings.appLockEnabled
                            ? 'مُفعّل — يُفتح بالبصمة أو الرمز'
                            : 'مُعطّل — الرمز محفوظ',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      value: settings.appLockEnabled,
                      onChanged: (v) => settings.updateAppLock(enabled: v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      secondary: Icon(
                        Icons.visibility_off_outlined,
                        color: scheme.primary,
                      ),
                      title: const Text(
                        'إخفاء المحتوى من معاينة التطبيقات',
                        style: TextStyle(fontSize: 12.5),
                      ),
                      value: settings.hideAppPreview,
                      onChanged: (v) {
                        settings.updateAppLock(hideAppPreview: v);
                        AppLockService.instance.hidePreview(v);
                      },
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.timer_outlined,
                        color: scheme.primary,
                      ),
                      title: const Text('مهلة القفل التلقائي'),
                      trailing: DropdownButton<int>(
                        value: settings.autoLockSeconds,
                        items: const [
                          DropdownMenuItem(
                            value: 30,
                            child: Text('30 ثانية'),
                          ),
                          DropdownMenuItem(value: 60, child: Text('دقيقة')),
                          DropdownMenuItem(
                            value: 180,
                            child: Text('3 دقائق'),
                          ),
                          DropdownMenuItem(
                            value: 300,
                            child: Text('5 دقائق'),
                          ),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            settings.updateAppLock(autoLockSeconds: v);
                          }
                        },
                      ),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.no_encryption_outlined,
                        color: scheme.error,
                      ),
                      title: const Text('إلغاء القفل نهائياً'),
                      onTap: _disableLock,
                    ),
                  ],
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 16),
        const _Section(
          title: 'المستخدمون والصلاحيات',
          subtitle:
              'أدوار محلية: المالك يرى كل شيء، والمحاسب والمبيعات يرون ما يخصهم، والمشاهدة فقط قراءة.',
          child: _UsersManagerCard(),
        ),
        const SizedBox(height: 16),
      ],
    ];
  }

  List<Widget> _buildAppearanceGroup(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return [
      if (widget.initialSection == SettingsSection.appearance) ...[
        _Section(
          title: 'المظهر',
          child: Consumer<ThemeProvider>(
            builder: (context, theme, _) {
              return Column(
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: Icon(
                      theme.isDark ? Icons.dark_mode : Icons.light_mode,
                      color: scheme.primary,
                    ),
                    title: const Text(
                      'الوضع الليلي',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(
                      theme.isDark
                          ? 'مُفعّل — مظهر داكن مريح للعين'
                          : 'مُعطّل — مظهر فاتح',
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    value: theme.isDark,
                    onChanged: (v) => theme.set(v),
                  ),
                  // مستوى تباين الوضع الداكن (يظهر فقط في الوضع الداكن).
                  if (theme.isDark) ...[
                    const Divider(height: 20),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Icon(
                            Icons.contrast_rounded,
                            size: 18,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'مستوى تباين الوضع الداكن',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final level in DarkContrastLevel.values)
                          _ContrastChip(
                            level: level,
                            selected: theme.darkContrast == level,
                            onTap: () => theme.setDarkContrast(level),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      theme.darkContrast.description,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: scheme.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 16),
      ],
    ];
  }

  List<Widget> _buildBackupGroup(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final settings = context.watch<SettingsProvider>();
    return [
      if (widget.initialSection == SettingsSection.backup) ...[
        _Section(
          title: 'النسخ الاحتياطي التلقائي',
          subtitle:
              'نسخة صامتة عند بدء التطبيق وفق التكرار المختار — بلا إنترنت.',
          child: Column(
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: settings.autoBackupEnabled,
                onChanged: _busy ? null : _toggleAutoBackup,
                activeColor: scheme.primary,
                title: const Text('تفعيل النسخ التلقائي'),
                subtitle: Text(
                  BackupScheduleEngine.humanizeDue(
                    frequency: settings.autoBackupFrequency,
                    lastRunIso: settings.autoBackupLastRunIso,
                    now: DateTime.now(),
                  ),
                  style: const TextStyle(fontSize: 11.5),
                ),
              ),
              if (settings.autoBackupEnabled) ...[
                for (final freq in const [
                  AutoBackupFrequency.daily,
                  AutoBackupFrequency.weekly,
                  AutoBackupFrequency.monthly,
                ])
                  RadioListTile<AutoBackupFrequency>(
                    contentPadding: EdgeInsets.zero,
                    value: freq,
                    groupValue: settings.autoBackupFrequency,
                    onChanged: _busy
                        ? null
                        : (v) {
                            if (v != null) _setAutoBackupFrequency(v);
                          },
                    activeColor: scheme.primary,
                    dense: true,
                    title: Text(
                      freq.arabicName,
                      style: const TextStyle(fontSize: 13.5),
                    ),
                  ),
              ],
              // حالة آخر تشغيل — نجاح أو فشل مع الوقت والمسار.
              if (settings.autoBackupLastRunOk != null)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: (settings.autoBackupLastRunOk == true
                            ? Colors.green
                            : Colors.orange)
                        .withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: (settings.autoBackupLastRunOk == true
                              ? Colors.green
                              : Colors.orange)
                          .withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    settings.autoBackupLastRunOk == true
                        ? 'آخر نسخة تلقائية: '
                            '${_fmtAutoStamp(settings.autoBackupLastRunIso)}'
                        : (settings.autoBackupLastRunMsg ??
                            'فشل آخر تشغيل تلقائي'),
                    style: const TextStyle(fontSize: 11.5, height: 1.4),
                  ),
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  Icons.play_circle_outline,
                  color: scheme.primary,
                ),
                title: const Text('تشغيل نسخة تلقائية الآن'),
                subtitle: const Text(
                  'إنشاء نسخة فورية بغضّ النظر عن موعد الاستحقاق',
                  style: TextStyle(fontSize: 11.5),
                ),
                trailing: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.chevron_left),
                onTap: _busy ? null : _runAutoBackupNow,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _Section(
          title: 'النسخ الاحتياطي والبيانات',
          subtitle:
              'كل البيانات تُحفظ محلياً على جهازك — صدّرها دورياً حتى لا تفقد أي شيء.',
          child: Column(
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.backup_outlined, color: scheme.primary),
                title: const Text('تصدير نسخة احتياطية (JSON)'),
                subtitle: const Text(
                  'ملف شامل لكل المستندات والأصناف — يمكنك مشاركته فوراً',
                  style: TextStyle(fontSize: 11.5),
                ),
                trailing: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.chevron_left),
                onTap: _busy ? null : _exportJson,
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.restore_outlined, color: scheme.primary),
                title: const Text('استعادة نسخة احتياطية'),
                subtitle: const Text(
                  'اختيار ملف JSON واستبدال البيانات الحالية به',
                  style: TextStyle(fontSize: 11.5),
                ),
                trailing: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.chevron_left),
                onTap: _busy ? null : _importJson,
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  Icons.table_view_outlined,
                  color: scheme.primary,
                ),
                title: const Text('تصدير المستندات (CSV)'),
                subtitle: const Text(
                  'جدول ملخص لكل المستندات يفتح في Excel — محمي من حقن الصيغ',
                  style: TextStyle(fontSize: 11.5),
                ),
                trailing: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.chevron_left),
                onTap: _busy ? null : _exportCsv,
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  Icons.enhanced_encryption_outlined,
                  color: scheme.primary,
                ),
                title: const Text('تصدير نسخة مشفرة (AES-256)'),
                subtitle: const Text(
                  'نسخة بكلمة مرور لا تُفتح إلا بها — حتى لو تسرب الملف',
                  style: TextStyle(fontSize: 11.5),
                ),
                trailing: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.chevron_left),
                onTap: _busy ? null : _exportEncrypted,
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.key_off_outlined, color: scheme.primary),
                title: const Text('استعادة نسخة مشفرة'),
                subtitle: const Text(
                  'اختيار ملف .ftrenc وكلمة المرور الخاصة به',
                  style: TextStyle(fontSize: 11.5),
                ),
                trailing: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.chevron_left),
                onTap: _busy ? null : _importEncrypted,
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  Icons.ios_share_rounded,
                  color: scheme.primary,
                ),
                title: const Text('مركز التصدير الشامل'),
                subtitle: const Text(
                  'الأصناف والعملاء والمستندات بصيغ CSV وJSON — '
                  'للمحاسب وExcel وغيرها',
                  style: TextStyle(fontSize: 11.5),
                ),
                trailing: const Icon(Icons.chevron_left),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const ExportCenterScreen(),
                    ),
                  );
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  Icons.bug_report_rounded,
                  color: scheme.primary,
                ),
                title: const Text('تقرير الأعطال المحلي'),
                subtitle: const Text(
                  'سجل الأعطال الملتقطة على الجهاز — نسخه ومشاركته للمطور',
                  style: TextStyle(fontSize: 11.5),
                ),
                trailing: const Icon(Icons.chevron_left),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const CrashReportsScreen(),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
      ],
    ];
  }

  List<Widget> _buildAboutGroup(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return [
      if (widget.initialSection == SettingsSection.about) ...[
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          leading: Icon(Icons.info_outline, color: scheme.primary),
          title: const Text('حول التطبيق'),
          subtitle: Text(
            '${AppMeta.appName} - الإصدار ${AppMeta.version}\n'
            '${AppMeta.tagline}\n'
            'يعمل بالكامل دون إنترنت وبياناتك على جهازك فقط',
            style: const TextStyle(fontSize: 11.5, height: 1.5),
          ),
        ),
        const SizedBox(height: 12),
        // بطاقة المطور.
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: scheme.primaryContainer,
                child: Icon(
                  Icons.code_rounded,
                  size: 20,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppMeta.developer,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'فاتورة 2.1 — صُنع بعناية لأصحاب الأعمال العربية',
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    ];
  }
}
