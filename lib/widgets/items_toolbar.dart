import 'package:flutter/material.dart';

import '../services/editor_provider.dart';
import '../utils/app_theme.dart';
import '../utils/formatters.dart';

/// شريط أدوات جدول الأصناف: بحث فوري + قائمة الترتيب + عرض القيم المثبتة.
class ItemsToolbar extends StatefulWidget {
  const ItemsToolbar({super.key, required this.editor});

  final EditorProvider editor;

  @override
  State<ItemsToolbar> createState() => _ItemsToolbarState();
}

class _ItemsToolbarState extends State<ItemsToolbar> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String _dirSuffix(SortField f) {
    if (widget.editor.sortField != f) return '';
    return widget.editor.sortDirection == SortDirection.asc
        ? ' (تصاعدي)'
        : ' (تنازلي)';
  }

  String _short(String s) => s.length > 18 ? '${s.substring(0, 18)}...' : s;

  @override
  Widget build(BuildContext context) {
    final editor = widget.editor;
    final scheme = Theme.of(context).colorScheme;
    final totalRows = editor.doc.items.length;
    final shown = editor.visibleItems.length;
    return Card(
      elevation: 0,
      color: scheme.surface,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _search,
                    onChanged: (v) {
                      editor.setSearchQuery(v);
                      setState(() {});
                    },
                    decoration:
                        AppTheme.fieldOf(
                          context,
                          'بحث في الأصناف',
                          icon: Icons.search,
                        ).copyWith(
                          suffixIcon: _search.text.isEmpty
                              ? null
                              : IconButton(
                                  icon: const Icon(Icons.close, size: 18),
                                  onPressed: () {
                                    _search.clear();
                                    editor.setSearchQuery('');
                                    setState(() {});
                                  },
                                ),
                        ),
                  ),
                ),
                const SizedBox(width: 8),
                PopupMenuButton<SortField>(
                  tooltip: 'ترتيب الصفوف',
                  icon: const Icon(Icons.sort),
                  onSelected: editor.sortBy,
                  itemBuilder: (_) => [
                    CheckedPopupMenuItem(
                      value: SortField.none,
                      checked: editor.sortField == SortField.none,
                      child: const Text('الترتيب الأصلي (حسب الإدخال)'),
                    ),
                    CheckedPopupMenuItem(
                      value: SortField.code,
                      checked: editor.sortField == SortField.code,
                      child: Text('حسب كود الصنف${_dirSuffix(SortField.code)}'),
                    ),
                    CheckedPopupMenuItem(
                      value: SortField.reference,
                      checked: editor.sortField == SortField.reference,
                      child: Text(
                        'حسب الرقم المرجعي${_dirSuffix(SortField.reference)}',
                      ),
                    ),
                    CheckedPopupMenuItem(
                      value: SortField.quantity,
                      checked: editor.sortField == SortField.quantity,
                      child: Text('حسب العدد${_dirSuffix(SortField.quantity)}'),
                    ),
                  ],
                ),
              ],
            ),
            if (editor.hasAnyPin) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (editor.hasPinnedType)
                    InputChip(
                      avatar: Icon(
                        Icons.push_pin,
                        size: 15,
                        color: scheme.primary,
                      ),
                      label: Text(
                        'النوع: ${_short(editor.pinnedType!)}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      onDeleted: () => editor.togglePinType(editor.pinnedType!),
                    ),
                  if (editor.hasPinnedPrice)
                    InputChip(
                      avatar: Icon(
                        Icons.push_pin,
                        size: 15,
                        color: scheme.primary,
                      ),
                      label: Text(
                        'السعر: ${fmtMoney(editor.pinnedPrice!)}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      onDeleted: () =>
                          editor.togglePinPrice(editor.pinnedPrice!),
                    ),
                ],
              ),
            ],
            if (_search.text.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'عرض $shown من $totalRows صف',
                style: TextStyle(
                  fontSize: 11.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
