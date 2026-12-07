import 'package:flutter/material.dart';

/// حوار تأكيد حذف موحّد. يعيد true فقط عند الضغط على «حذف».
Future<bool> confirmDelete(
  BuildContext context, {
  required String title,
  String body = 'سيُحذف نهائياً ولا يمكن التراجع. هل تريد المتابعة؟',
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (dCtx) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dCtx, false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          key: const Key('confirm_delete_yes'),
          onPressed: () => Navigator.pop(dCtx, true),
          child: const Text('حذف'),
        ),
      ],
    ),
  );
  return ok == true;
}
