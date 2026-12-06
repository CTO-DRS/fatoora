part of '../settings_screen.dart';

/// قسم الوصول والقراءة: مجموعة بناء بطاقة إعدادات الوصول ضمن قسم
/// المظهر، وبطاقة [_AccessibilitySettingsCard] مع رقيقات نمط
/// الأيقونات وحجم الخط وتباين الوضع الداكن.

extension _SettingsAccessibilitySection on _SettingsScreenState {
  List<Widget> _buildAccessibilityGroup(BuildContext context) {
    return [
      if (widget.initialSection == SettingsSection.appearance) ...[
        _AccessibilitySettingsCard(),
        const SizedBox(height: 16),
      ],
    ];
  }
}

/// بطاقة إعدادات الوصول (أحجام خطوط + تباين عالٍ + تقليل حركة).
class _AccessibilitySettingsCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Consumer<ThemeProvider>(
      builder: (context, theme, _) {
        return _Section(
          title: 'الوصول والقراءة',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // حجم الخط.
              Row(
                children: [
                  Icon(
                    Icons.format_size_rounded,
                    size: 18,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'حجم الخط',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final level in FontSizeLevel.values)
                    _FontSizeChip(
                      level: level,
                      selected: theme.fontSizeLevel == level,
                      onTap: () => theme.setFontSizeLevel(level),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                theme.fontSizeLevel.description,
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
              const Divider(height: 24),
              // تباين عالٍ.
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Icon(Icons.contrast_rounded, color: scheme.primary),
                title: const Text(
                  'تباين عالٍ',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
                subtitle: Text(
                  'يزيد تباين الألوان لضعاف البصر.',
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                value: theme.highContrast,
                onChanged: (v) => theme.setHighContrast(v),
                activeColor: const Color(0xFF0F766E),
              ),
              // تقليل الحركة.
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Icon(
                  Icons.motion_photos_off_rounded,
                  color: scheme.primary,
                ),
                title: const Text(
                  'تقليل الحركة',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
                subtitle: Text(
                  'يعطّل الانتقالات والحركات التزيينية.',
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                value: theme.reduceMotion,
                onChanged: (v) => theme.setReduceMotion(v),
                activeColor: const Color(0xFF0F766E),
              ),
              // تسميات قارئ الشاشة.
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Icon(
                  Icons.record_voice_over_outlined,
                  color: scheme.primary,
                ),
                title: const Text(
                  'تسميات قارئ الشاشة',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
                subtitle: Text(
                  'يضيف أوصافاً عربية للعناصر التفاعلية (TalkBack/VoiceOver).',
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                value: theme.screenReaderLabels,
                onChanged: (v) => theme.setScreenReaderLabels(v),
                activeColor: const Color(0xFF0F766E),
              ),
              // حركة لونية (بند 14 — دفعة 52).
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Icon(Icons.palette_rounded, color: scheme.primary),
                title: const Text(
                  'حركة لونية',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
                subtitle: Text(
                  'تدرجات لونية وحركات تزيينية — عطّلها لواجهة أبسط.',
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                value: theme.colorMotion,
                onChanged: (v) => theme.setColorMotion(v),
                activeColor: const Color(0xFF0F766E),
              ),
              // نمط الأيقونات (بند 14 — دفعة 52).
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 8),
                child: Row(
                  children: [
                    Icon(Icons.style_rounded, size: 18, color: scheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'نمط الأيقونات',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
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
                  for (final style in IconStyle.values)
                    _IconStyleChip(
                      style: style,
                      selected: theme.iconStyle == style,
                      onTap: () => theme.setIconStyle(style),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => theme.resetAccessibility(),
                  icon: const Icon(Icons.restore_rounded, size: 18),
                  label: const Text('إعادة الضبط'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// رقيقة اختيار نمط أيقونات (بند 14).
class _IconStyleChip extends StatelessWidget {
  const _IconStyleChip({
    required this.style,
    required this.selected,
    required this.onTap,
  });

  final IconStyle style;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFF0F766E) : Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected
                  ? const Color(0xFF0F766E)
                  : const Color(0xFF12B886).withValues(alpha: 0.4),
            ),
          ),
          child: Text(
            style.label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: selected
                  ? Colors.white
                  : Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

/// رقيقة اختيار حجم خط.
class _FontSizeChip extends StatelessWidget {
  const _FontSizeChip({
    required this.level,
    required this.selected,
    required this.onTap,
  });

  final FontSizeLevel level;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFF0F766E) : Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected
                  ? const Color(0xFF0F766E)
                  : const Color(0xFF12B886).withValues(alpha: 0.4),
            ),
          ),
          child: Text(
            level.label,
            style: TextStyle(
              fontSize: 12 * level.scale, // معاينة الحجم!
              fontWeight: FontWeight.w600,
              color: selected
                  ? Colors.white
                  : Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

/// رقيقة اختيار مستوى تباين الوضع الداكن.
class _ContrastChip extends StatelessWidget {
  const _ContrastChip({
    required this.level,
    required this.selected,
    required this.onTap,
  });

  final DarkContrastLevel level;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const mint = Color(0xFF12B886);
    const teal = Color(0xFF0F766E);
    return Material(
      color: selected ? teal : Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? teal : mint.withValues(alpha: 0.4),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(level.icon, size: 16, color: selected ? Colors.white : teal),
              const SizedBox(width: 6),
              Text(
                level.label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: selected ? Colors.white : scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
