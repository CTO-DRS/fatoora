import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../accounting/chart_of_accounts.dart';
import '../accounting/cost_center.dart';
import '../database/db_helper.dart';
import '../screens/journal_entry_screen.dart';
import '../services/settings_provider.dart';
import '../utils/app_theme.dart';
import '../widgets/ui_kit.dart';
import '../security/access_control.dart';
import '../security/access_gate.dart';

/// إدارة دليل الحسابات ومراكز التكلفة — إضافة حسابات مخصصة، تعطيل
/// الحسابات غير المستخدمة، وبناء مراكز التكلفة للتوزيع.
///
/// الحسابات النظامية لا تُحذف أبداً (التاريخ المحاسبي محفوظ)؛ التعطيل
/// يخفيها من الاختيار فقط، وإعادة التفعيل متاحة في أي وقت.
class AccountsScreen extends StatefulWidget {
  const AccountsScreen({super.key});

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  List<AccountNode> _accounts = [];
  List<CostCenter> _centers = [];
  bool _showInactive = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
    _reload();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    try {
      final accounts = await DbHelper.instance.getAccounts(
        includeInactive: _showInactive,
      );
      final centers = await DbHelper.instance.getCostCenters(
        includeInactive: _showInactive,
      );
      if (!mounted) return;
      setState(() {
        _accounts = accounts;
        _centers = centers;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// فتح شاشة القيد اليدوي — العملة الافتراضية من إعدادات المنشأة،
  /// وإعادة تحميل الدليل بعد قيد محفوظ فعلاً.
  Future<void> _openManualEntry() async {
    final currency = context.read<SettingsProvider>().defaultCurrency;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => JournalEntryScreen(initialCurrency: currency),
      ),
    );
    if (saved == true) _reload();
  }

  Future<void> _addAccountDialog() async {
    final codeCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    var type = AccountType.expense;
    String? parentKey;
    final parents = ChartOfAccountsCatalog.defaults
        .where((a) => a.isActive && a.parentKey != null || a.code.length == 1)
        .toList();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('إضافة حساب مخصص'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: codeCtrl,
                  decoration: AppTheme.fieldOf(
                    ctx,
                    'رقم الحساب (مثل 5.3.8)',
                    icon: Icons.tag_rounded,
                  ),
                  keyboardType: TextInputType.text,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: nameCtrl,
                  decoration: AppTheme.fieldOf(
                    ctx,
                    'اسم الحساب',
                    icon: Icons.account_tree_rounded,
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<AccountType>(
                  value: type,
                  decoration: AppTheme.fieldOf(ctx, 'نوع الحساب'),
                  items: [
                    for (final t in AccountType.values)
                      DropdownMenuItem(value: t, child: Text(t.labelAr)),
                  ],
                  onChanged: (v) => setD(() => type = v ?? type),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: parentKey,
                  decoration: AppTheme.fieldOf(ctx, 'الحساب الأب (اختياري)'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('بلا أب')),
                    for (final p in parents)
                      DropdownMenuItem(
                        value: p.key,
                        child: Text('${p.code} ${p.nameAr}'),
                      ),
                  ],
                  onChanged: (v) => setD(() => parentKey = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('إضافة'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await DbHelper.instance.addCustomAccount(
        code: codeCtrl.text,
        name: nameCtrl.text,
        type: type,
        parentKey: parentKey,
      );
      await _reload();
      if (mounted) _toast('أُضيف الحساب بنجاح');
    } catch (e) {
      if (mounted) _toast(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _addCenterDialog() async {
    final codeCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إضافة مركز تكلفة'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: codeCtrl,
              decoration: AppTheme.fieldOf(
                ctx,
                'رقم المركز (مثل 1 أو 1.2)',
                icon: Icons.tag_rounded,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: nameCtrl,
              decoration: AppTheme.fieldOf(
                ctx,
                'اسم المركز (فرع، قسم…)',
                icon: Icons.store_rounded,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('إضافة'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await DbHelper.instance.addCostCenter(
        code: codeCtrl.text,
        name: nameCtrl.text,
      );
      await _reload();
      if (mounted) _toast('أُضيف مركز التكلفة بنجاح');
    } catch (e) {
      if (mounted) _toast(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _toggleAccount(AccountNode a) async {
    try {
      await DbHelper.instance.setAccountActive(a.key, active: !a.isActive);
      await _reload();
    } catch (e) {
      if (mounted) _toast(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _toggleCenter(CostCenter c) async {
    try {
      await DbHelper.instance.setCostCenterActive(c.id!, active: !c.isActive);
      await _reload();
    } catch (e) {
      if (mounted) _toast(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PermissionGate(
      permission: AppPermission.manageAccounts,
      title: 'دليل الحسابات',
      child: Scaffold(
        appBar: AppBar(
          title: const Text('دليل الحسابات ومراكز التكلفة'),
          backgroundColor: scheme.surface,
          foregroundColor: scheme.onSurface,
          bottom: TabBar(
            controller: _tabs,
            tabs: const [
              Tab(
                text: 'دليل الحسابات',
                icon: Icon(Icons.account_tree_rounded),
              ),
              Tab(text: 'مراكز التكلفة', icon: Icon(Icons.hub_rounded)),
            ],
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                controller: _tabs,
                children: [_accountsTab(context), _centersTab(context)],
              ),
      ),
    );
  }

  Widget _accountsTab(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // مجموعة كل نوع في قسم — أصول ثم التزامات فحقوق ملكية فإيرادات فمصروفات.
    final grouped = <AccountType, List<AccountNode>>{};
    for (final a in _accounts) {
      (grouped[a.type] ??= []).add(a);
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        SoftCard(
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'الحسابات النظامية محفوظة دائماً — يمكن تعطيل الحساب '
                  'غير المستخدم دون حذف تاريخه المحاسبي',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              Switch(
                value: _showInactive,
                onChanged: (v) {
                  _showInactive = v;
                  _reload();
                },
              ),
              Text(
                'المعطلة',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _addAccountDialog,
                icon: const Icon(Icons.add_rounded),
                label: const Text('إضافة حساب'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.tonal.icon(
                onPressed: _openManualEntry,
                icon: const Icon(Icons.edit_note_rounded),
                label: const Text('قيد يدوي'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        for (final t in AccountType.values) ...[
          SectionHeader(
            title: t.labelAr,
            icon: t == AccountType.asset
                ? Icons.inventory_2_rounded
                : t == AccountType.liability
                ? Icons.credit_score_rounded
                : t == AccountType.equity
                ? Icons.account_balance_rounded
                : t == AccountType.revenue
                ? Icons.trending_up_rounded
                : Icons.trending_down_rounded,
          ),
          const SizedBox(height: 8),
          SoftCard(
            child: (grouped[t] ?? const []).isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Center(
                      child: Text(
                        'لا حسابات من هذا النوع',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                : Column(
                    children: [
                      for (final a in grouped[t]!) _accountRow(context, a),
                    ],
                  ),
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _accountRow(BuildContext context, AccountNode a) {
    final scheme = Theme.of(context).colorScheme;
    final indent = a.code.split('.').length - 1;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(width: indent * 16),
          Text(
            a.code,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: scheme.primary,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              a.nameAr,
              style: TextStyle(
                fontSize: 12.5,
                color: a.isActive ? scheme.onSurface : scheme.onSurfaceVariant,
                fontStyle: a.isActive ? FontStyle.normal : FontStyle.italic,
              ),
            ),
          ),
          Text(
            a.normalSide.labelAr,
            style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
          ),
          if (!a.isSystem) ...[
            const SizedBox(width: 6),
            GoldChip(label: 'مخصص', icon: Icons.person_rounded),
          ],
          IconButton(
            tooltip: a.isActive ? 'تعطيل' : 'تفعيل',
            icon: Icon(
              a.isActive
                  ? Icons.visibility_rounded
                  : Icons.visibility_off_rounded,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
            onPressed: () => _toggleAccount(a),
          ),
        ],
      ),
    );
  }

  Widget _centersTab(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        SoftCard(
          child: Text(
            'مراكز التكلفة توزَّع عليها المصروفات والإيرادات بدقة السنت — '
            'مجموع الأجزاء يساوي المبلغ الأصلي دائماً (خوارزمية الباقي الأكبر)',
            style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _addCenterDialog,
          icon: const Icon(Icons.add_rounded),
          label: const Text('إضافة مركز تكلفة'),
        ),
        const SizedBox(height: 14),
        if (_centers.isEmpty)
          SoftCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Text(
                  'لا مراكز تكلفة بعد — أضف أولاً مركزاً (فرع، قسم، مشروع…)',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          )
        else
          SoftCard(
            child: Column(
              children: [for (final c in _centers) _centerRow(context, c)],
            ),
          ),
      ],
    );
  }

  Widget _centerRow(BuildContext context, CostCenter c) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Text(
            c.code,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: scheme.primary,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              c.nameAr,
              style: TextStyle(
                fontSize: 13,
                color: c.isActive ? scheme.onSurface : scheme.onSurfaceVariant,
                fontStyle: c.isActive ? FontStyle.normal : FontStyle.italic,
              ),
            ),
          ),
          IconButton(
            tooltip: c.isActive ? 'تعطيل' : 'تفعيل',
            icon: Icon(
              c.isActive
                  ? Icons.visibility_rounded
                  : Icons.visibility_off_rounded,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
            onPressed: () => _toggleCenter(c),
          ),
        ],
      ),
    );
  }
}
