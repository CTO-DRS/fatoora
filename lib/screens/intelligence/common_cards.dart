part of '../intelligence_screen.dart';

/// بطاقة القسم العام [_SectionCard] (عنوان + محتوى) المشتركة بين
/// تبويبات الشاشة كلها — منقولة حرفياً من الملف الأصلي.

/// بطاقة قسم عام (عنوان + محتوى).
class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.child});

  final String title;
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
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}
