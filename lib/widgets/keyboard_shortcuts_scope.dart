/// ودجت wrapper لتطبيق اختصارات لوحة المفاتيح العامة (البند 14).
///
/// يلف أي شاشة بـ `KeyboardListener` (عبر `HardwareKeyboard`) ويحوّل
/// أحداث المفاتيح إلى [GeneralShortcutIntent] عبر [GeneralShortcutsEngine].
///
/// الاستخدام:
/// ```dart
/// KeyboardShortcutsScope(
///   screen: ShortcutScreen.editor,
///   onIntent: (intent) {
///     switch (intent) {
///       case GeneralShortcutIntent.save: _save();
///       // ...
///     }
///   },
///   child: EditorScreen(...),
/// )
/// ```
///
/// نقي Flutter — قابل لإعادة الاستخدام على أي شاشة.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../intelligence/general_shortcuts.dart';

/// ودجت wrapper تطبّق اختصارات لوحة المفاتيح العامة على الابن.
class KeyboardShortcutsScope extends StatefulWidget {
  const KeyboardShortcutsScope({
    super.key,
    required this.child,
    required this.onIntent,
    this.screen,
  });

  final Widget child;

  /// يُستدعى عند الضغط على اختصار معروف. القصد null يعني لا اختصار.
  final void Function(GeneralShortcutIntent intent) onIntent;

  /// الشاشة المرتبطة (للتصفية الاختيارية). null = كل الاختصارات.
  final ShortcutScreen? screen;

  @override
  State<KeyboardShortcutsScope> createState() => _KeyboardShortcutsScopeState();
}

class _KeyboardShortcutsScopeState extends State<KeyboardShortcutsScope> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKey);
    super.dispose();
  }

  bool _handleKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    // كشف Ctrl (أو Cmd على macOS).
    final ctrl = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    final intent = GeneralShortcutsEngine.resolve(
      event.logicalKey,
      ctrl,
      shift,
    );
    if (intent == null) return false;
    // إن وُجدت شاشة مرتبطة، تحقق أن القصد متاح لها.
    if (widget.screen != null) {
      final available = GeneralShortcutsEngine.bindingsFor(widget.screen!);
      final isAvailable = available.any((b) => b.intent == intent) ||
          intent == GeneralShortcutIntent.back;
      if (!isAvailable) return false;
    }
    // تنفيذ على الـ main thread بأمان.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.onIntent(intent);
    });
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}

/// حوار مساعدة لعرض اختصارات شاشة معينة.
class ShortcutsHelpDialog extends StatelessWidget {
  const ShortcutsHelpDialog({super.key, required this.screen});

  final ShortcutScreen screen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bindings = GeneralShortcutsEngine.bindingsFor(screen);
    // أضف back (Esc) لكل الشاشات.
    final allItems = <_ShortcutItem>[
      for (final b in bindings)
        _ShortcutItem(label: b.label, description: b.intent.description),
      const _ShortcutItem(label: 'Esc', description: 'رجوع/إغلاق'),
    ];

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.keyboard_rounded, size: 22),
          const SizedBox(width: 8),
          Text('اختصارات ${screen.label}'),
        ],
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: allItems.length,
          itemBuilder: (ctx, i) {
            final item = allItems[i];
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF12B886).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: const Color(0xFF0F766E).withValues(alpha: 0.3),
                      ),
                    ),
                    child: Text(
                      item.label,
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
                    child: Text(
                      item.description,
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('حسناً'),
        ),
      ],
    );
  }
}

class _ShortcutItem {
  const _ShortcutItem({required this.label, required this.description});
  final String label;
  final String description;
}

/// يبني زر مساعدة اختصارات قابل لإعادة الاستخدام.
Widget buildShortcutsHelpButton(BuildContext context, ShortcutScreen screen) {
  return IconButton(
    tooltip: 'اختصارات ${screen.label}',
    icon: const Icon(Icons.keyboard_rounded),
    onPressed: () => showDialog<void>(
      context: context,
      builder: (_) => ShortcutsHelpDialog(screen: screen),
    ),
  );
}
