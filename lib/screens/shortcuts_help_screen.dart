/// شاشة مساعدة عامة للاختصارات في كل التطبيق (البند 14).
///
/// تعرض كل اختصارات [GeneralShortcutsEngine] و [PosShortcuts] مجمّعة
/// حسب الشاشة (عام، محرر، تقارير، إعدادات، كاشير)، مع بحث وفلترة.
/// تُفتح من أي شاشة عبر زر مساعدة.
///
/// ألوان النعناعي #12B886 والتيل #0F766E بلا ذهبي.
library;

import 'package:flutter/material.dart';

import '../intelligence/general_shortcuts.dart';
import '../intelligence/pos_shortcuts.dart';

/// شاشة مساعدة الاختصارات.
class ShortcutsHelpScreen extends StatefulWidget {
  const ShortcutsHelpScreen({super.key});

  @override
  State<ShortcutsHelpScreen> createState() => _ShortcutsHelpScreenState();
}

class _ShortcutsHelpScreenState extends State<ShortcutsHelpScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('اختصارات لوحة المفاتيح'),
      ),
      body: Column(
        children: [
          // حقل البحث.
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              onChanged: (v) => setState(() => _query = v.trim()),
              decoration: InputDecoration(
                hintText: 'ابحث عن اختصار...',
                prefixIcon: const Icon(Icons.search_rounded),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                isDense: true,
              ),
            ),
          ),
          // القائمة.
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              children: _buildSections(scheme),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildSections(ColorScheme scheme) {
    final sections = <Widget>[];

    // قسم عام (GeneralShortcuts).
    sections.add(_sectionHeader('اختصارات عامة', scheme));
    for (final screen in ShortcutScreen.values) {
      final bindings = GeneralShortcutsEngine.bindingsFor(screen);
      final filtered = _filterGeneral(bindings);
      if (filtered.isEmpty) continue;
      sections.add(_subHeader('${screen.label} (${filtered.length})', scheme));
      for (final b in filtered) {
        sections.add(_shortcutTile(
          b.label,
          b.intent.label,
          b.intent.description,
          scheme,
        ));
      }
    }
    // Escape.
    if (_matches('Esc', 'رجوع', 'إغلاق')) {
      sections.add(_shortcutTile('Esc', 'رجوع', 'إغلاق الحوار أو الرجوع', scheme));
    }

    // قسم الكاشير (PosShortcuts).
    final posFiltered = _filterPos();
    if (posFiltered.isNotEmpty) {
      sections.add(_sectionHeader('كاشير سريع', scheme));
      for (final d in posFiltered) {
        sections.add(_shortcutTile(d.keyLabel, d.label, d.description, scheme));
      }
    }

    return sections;
  }

  List<GeneralShortcutBinding> _filterGeneral(List<GeneralShortcutBinding> bindings) {
    if (_query.isEmpty) return bindings;
    return bindings.where((b) {
      return _matches(b.label, b.intent.label, b.intent.description);
    }).toList();
  }

  List<ShortcutDescription> _filterPos() {
    if (_query.isEmpty) return kShortcutDescriptions;
    return kShortcutDescriptions.where((d) {
      return _matches(d.keyLabel, d.label, d.description);
    }).toList();
  }

  bool _matches(String a, String b, String c) {
    if (_query.isEmpty) return true;
    final q = _query.toLowerCase();
    return a.toLowerCase().contains(q) ||
        b.toLowerCase().contains(q) ||
        c.toLowerCase().contains(q);
  }

  Widget _sectionHeader(String title, ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Text(
        title,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 15,
          color: const Color(0xFF0F766E),
        ),
      ),
    );
  }

  Widget _subHeader(String title, ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: Text(
        title,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: 12,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _shortcutTile(
    String key,
    String label,
    String description,
    ColorScheme scheme,
  ) {
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFF12B886).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: const Color(0xFF0F766E).withValues(alpha: 0.3),
                ),
              ),
              child: Text(
                key,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 11,
                  color: Color(0xFF0F766E),
                  fontFamily: 'monospace',
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      color: scheme.onSurface,
                    ),
                  ),
                  Text(
                    description,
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
    );
  }
}
