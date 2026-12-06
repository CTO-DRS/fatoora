part of '../settings_screen.dart';

/// بطاقات وودجات مشتركة بين أقسام الإعدادات: بطاقة مساعدة
/// الاختصارات وإطار القسم [_Section]، ودالة تنسيق HEX المشتركة.

/// بطاقة مساعدة الاختصارات — تفتح شاشة شاملة لكل الاختصارات.
class _ShortcutsHelpCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(
              Icons.keyboard_rounded,
              color: const Color(0xFF0F766E),
              size: 22,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'اختصارات لوحة المفاتيح',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                  Text(
                    'عرض كل اختصارات المحرر والتقارير والكاشير والعامة.',
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0F766E),
              ),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const ShortcutsHelpScreen()),
              ),
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: const Text('عرض'),
            ),
          ],
        ),
      ),
    );
  }
}

/// قسم بعنوان وشريط ملون.
class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child, this.subtitle});

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(title: title),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
            ),
          ],
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// تنسيق لون int إلى نص HEX سداسي بأحرف كبيرة.
String _hexColor(int value) =>
    (value & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();
