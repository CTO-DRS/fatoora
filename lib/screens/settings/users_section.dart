part of '../settings_screen.dart';

/// إدارة المستخدمين والصلاحيات: بطاقة مدير المستخدمين وتبديل
/// الحساب الفعّال، وحوار الإضافة/التعديل ونتيجته [_UserDraft].

/// بطاقة إدارة المستخدمين والصلاحيات — تعرض هوية المستخدم الفعّال،
/// وتتيح للمالك إدارة الأدوار والأرقام السرية والتبديل بين الحسابات.
class _UsersManagerCard extends StatefulWidget {
  const _UsersManagerCard();

  @override
  State<_UsersManagerCard> createState() => _UsersManagerCardState();
}

class _UsersManagerCardState extends State<_UsersManagerCard> {
  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// حوار تبديل المستخدم الفعّال.
  Future<void> _switchUser() async {
    final session = context.read<AccessSession>();
    final others = session.users
        .where((u) => u.id != session.current?.id && u.isActive)
        .toList();
    if (others.isEmpty) {
      _toast('لا يوجد مستخدمون آخرون بعد — أضف مستخدماً أولاً');
      return;
    }
    final picked = await showDialog<UserProfile>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('التبديل إلى مستخدم'),
        children: [
          for (final u in others)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, u),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  child: Text(u.name.isEmpty ? '?' : u.name[0]),
                ),
                title: Text(u.name),
                subtitle: Text(u.role.label),
                trailing: u.hasPin ? const Icon(Icons.pin_outlined) : null,
              ),
            ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    var error = await session.switchTo(picked.id!);
    if (error == 'PIN_REQUIRED') {
      if (!mounted) return;
      final pin = await _askPin('أدخل رمز ${picked.name}');
      if (pin == null || !mounted) return;
      error = await session.switchTo(picked.id!, pin: pin);
    }
    if (error.isEmpty) {
      _toast('تم التبديل إلى: ${picked.name} (${picked.role.label})');
    } else {
      _toast(error);
    }
  }

  /// حوار إدخال رمز مستخدم.
  Future<String?> _askPin(String title) => showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      final ctrl = TextEditingController();
      String? error;
      return StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(title),
          content: TextField(
            controller: ctrl,
            obscureText: true,
            keyboardType: TextInputType.number,
            autofocus: true,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              errorText: error,
            ),
            onSubmitted: (_) => Navigator.pop(ctx, ctrl.text.trim()),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('متابعة'),
            ),
          ],
        ),
      );
    },
  );

  /// حوار إضافة أو تعديل مستخدم.
  Future<void> _editUser([UserProfile? existing]) async {
    final session = context.read<AccessSession>();
    final result = await showDialog<_UserDraft>(
      context: context,
      builder: (_) => _UserEditDialog(existing: existing),
    );
    if (result == null || !mounted) return;
    final target =
        (existing ?? const UserProfile(name: '', role: UserRole.sales))
            .copyWith(name: result.name, role: result.role);
    final error = await session.saveUser(
      target,
      actor: session.current,
      newPin: result.newPin,
    );
    if (error.isEmpty) {
      _toast(
        existing == null
            ? 'أُضيف المستخدم: ${result.name}'
            : 'حُدّث المستخدم: ${result.name}',
      );
    } else {
      _toast(error);
    }
  }

  Future<void> _deleteUser(UserProfile u) async {
    final session = context.read<AccessSession>();
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('حذف ${u.name}؟'),
        content: Text(
          'سيُحذف ملف المستخدم ودوره. بيانات الفواتير والعملاء لا تتأثر.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    final error = await session.deleteUser(u.id!, actor: session.current);
    _toast(error.isEmpty ? 'حُذف المستخدم' : error);
  }

  Future<void> _toggleActive(UserProfile u) async {
    final session = context.read<AccessSession>();
    final error = await session.setActive(
      u.id!,
      !u.isActive,
      actor: session.current,
    );
    _toast(
      error.isEmpty
          ? (u.isActive ? 'عُطّل المستخدم' : 'فُعّل المستخدم')
          : error,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final session = context.watch<AccessSession>();
    final current = session.current;
    if (current == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Text('جارٍ تحميل المستخدمين…'),
      );
    }
    final canManage = session.can(AppPermission.manageUsers);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: scheme.primaryContainer.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: scheme.primary,
                foregroundColor: scheme.onPrimary,
                child: Text(
                  current.name.isEmpty
                      ? '?'
                      : String.fromCharCode(current.name.runes.first),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      current.name,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      'الحساب الفعّال — ${current.role.label}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: session.multiUser ? _switchUser : null,
                icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                label: const Text('تبديل'),
              ),
            ],
          ),
        ),
        if (canManage) ...[
          const SizedBox(height: 12),
          for (final u in session.users)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(switch (u.role) {
                UserRole.owner => Icons.verified_user_rounded,
                UserRole.accountant => Icons.calculate_rounded,
                UserRole.sales => Icons.storefront_rounded,
                UserRole.viewer => Icons.visibility_rounded,
              }, color: u.isActive ? scheme.primary : scheme.outlineVariant),
              title: Text(
                '${u.name} — ${u.role.label}',
                style: TextStyle(
                  fontSize: 13,
                  decoration: u.isActive
                      ? TextDecoration.none
                      : TextDecoration.lineThrough,
                ),
              ),
              subtitle: Text(
                u.hasPin ? 'محمي برمز PIN' : 'بلا رمز',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
              trailing: PopupMenuButton<String>(
                onSelected: (a) {
                  if (a == 'edit') _editUser(u);
                  if (a == 'toggle') _toggleActive(u);
                  if (a == 'delete') _deleteUser(u);
                },
                itemBuilder: (ctx) => [
                  const PopupMenuItem(
                    value: 'edit',
                    child: Text('تعديل الاسم أو الدور'),
                  ),
                  if (u.role != UserRole.owner)
                    PopupMenuItem(
                      value: 'toggle',
                      child: Text(u.isActive ? 'تعطيل' : 'تفعيل'),
                    ),
                  if (u.role != UserRole.owner && u.id != session.current?.id)
                    const PopupMenuItem(value: 'delete', child: Text('حذف')),
                ],
              ),
            ),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            onPressed: () => _editUser(),
            icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
            label: const Text('إضافة مستخدم'),
          ),
        ],
      ],
    );
  }
}

/// نتيجة حوار تعديل المستخدم.
class _UserDraft {
  const _UserDraft(this.name, this.role, this.newPin);
  final String name;
  final UserRole role;
  final String? newPin;
}

/// حوار إضافة/تعديل مستخدم: الاسم والدور ورمز اختياري.
class _UserEditDialog extends StatefulWidget {
  const _UserEditDialog({this.existing});

  final UserProfile? existing;

  @override
  State<_UserEditDialog> createState() => _UserEditDialogState();
}

class _UserEditDialogState extends State<_UserEditDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.existing?.name ?? '',
  );
  late UserRole _role = widget.existing?.role ?? UserRole.sales;
  final _pinCtrl = TextEditingController();
  bool _setPin = false;

  @override
  void dispose() {
    _name.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.pop(
      context,
      _UserDraft(
        _name.text.trim(),
        _role,
        _setPin ? _pinCtrl.text.trim() : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isOwner = widget.existing?.role == UserRole.owner;
    return AlertDialog(
      title: Text(
        widget.existing == null
            ? 'إضافة مستخدم'
            : 'تعديل ${widget.existing!.name}',
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'اسم المستخدم',
                border: OutlineInputBorder(),
              ),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<UserRole>(
              initialValue: _role,
              decoration: const InputDecoration(
                labelText: 'الدور والصلاحيات',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final r in UserRole.values)
                  DropdownMenuItem(
                    value: r,
                    child: Text('${r.label} — ${r.description}'),
                  ),
              ],
              onChanged: isOwner
                  ? null
                  : (v) => setState(() => _role = v ?? _role),
            ),
            if (!isOwner) ...[
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('حماية برمز PIN'),
                value: _setPin,
                onChanged: (v) => setState(() => _setPin = v),
              ),
              if (_setPin)
                TextField(
                  controller: _pinCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: 8,
                  decoration: const InputDecoration(
                    labelText: 'الرمز (4 أرقام على الأقل)',
                    border: OutlineInputBorder(),
                    counterText: '',
                  ),
                ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('إلغاء'),
        ),
        FilledButton(onPressed: _submit, child: const Text('حفظ')),
      ],
    );
  }
}
