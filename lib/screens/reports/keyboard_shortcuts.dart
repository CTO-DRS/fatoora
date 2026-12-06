part of '../reports_screen.dart';

/// تنفيذ اختصارات لوحة المفاتيح الخاصة بشاشة التقارير (بند 14).
extension _ReportsShortcuts on _ReportsScreenState {
  void _runShortcut(GeneralShortcutIntent intent) {
    if (!mounted) return;
    switch (intent) {
      case GeneralShortcutIntent.back:
        Navigator.of(context).maybePop();
        break;
      case GeneralShortcutIntent.export:
        // تصدير تقرير الفترة المخصص.
        _exportCustomPeriod();
        break;
      case GeneralShortcutIntent.search:
        // التمرير لأعلى للبحث (لا حقل بحث صريح هنا — نتركه للوحة القيادة).
        break;
      case GeneralShortcutIntent.print:
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('استخدم زر «تصدير PDF» في القسم المطلوب'),
          ),
        );
        break;
      default:
        break;
    }
  }
}
