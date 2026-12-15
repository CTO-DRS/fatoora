/// ورقة مبدّل المتاجر — إدارة ملفات تعريف المتاجر المتعددة.
///
/// تعرض قائمة المتاجر مع تمييز النشط، وتتيح: إنشاء متجر جديد، تعديل
/// هوية متجر (اسم/هاتف/عملة/نشاط/ألوان)، تبديل المتجر النشط (مع إعادة
/// تحميل البيانات)، وحذف متجر (عدا الافتراضي والنشط).
///
/// عند التبديل:
/// 1. تُحفظ قيم الإعدادات الحالية في ملف المتجر النشط (حتى لا تضيع تعديلاته).
/// 2. تُكتب قيم المتجر الهدف في الإعدادات (SettingsProvider.updateOrg).
/// 3. تُبدّل قاعدة البيانات (DbHelper.switchStore) عبر StoreProfileService.
/// 4. تُعاد تحميل كل المزودين.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../commerce/store_profile.dart';
import '../commerce/store_time_zone.dart';
import '../services/inventory_provider.dart';
import '../services/invoices_provider.dart';
import '../services/intelligence_provider.dart';
import '../services/settings_provider.dart';
import '../services/store_profile_service.dart';

/// يفتح ورقة مبدّل المتاجر.
Future<void> showStoreSwitcherSheet(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (sheetCtx) => const _StoreSwitcherSheet(),
  );
}

class _StoreSwitcherSheet extends StatefulWidget {
  const _StoreSwitcherSheet();

  @override
  State<_StoreSwitcherSheet> createState() => _StoreSwitcherSheetState();
}

class _StoreSwitcherSheetState extends State<_StoreSwitcherSheet> {
  List<StoreProfile> _profiles = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final profiles = await StoreProfileService.loadProfiles();
    if (mounted) {
      setState(() {
        _profiles = profiles;
        _loading = false;
      });
    }
  }

  Future<void> _editTimeZone(StoreProfile profile) async {
    final searchController = TextEditingController();
    final choices = StoreTimeZone.supportedIds;
    final selected = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final query = searchController.text.trim().toLowerCase();
          final filtered = choices
              .where((id) {
                final label = StoreTimeZone.label(id).toLowerCase();
                return id.toLowerCase().contains(query) ||
                    label.contains(query);
              })
              .take(100)
              .toList();
          return AlertDialog(
            title: Text('توقيت ${profile.name}'),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      'يُستخدم لتحديد يوم التقرير للمبيعات والمصروفات.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: searchController,
                    onChanged: (_) => setDialogState(() {}),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      labelText: 'ابحث عن مدينة أو منطقة IANA',
                      hintText: 'مثال: Riyadh أو America/New_York',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 320,
                    child: ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final id = filtered[index];
                        final isSelected = id == profile.timeZoneId;
                        final title = id == StoreTimeZone.systemId
                            ? 'توقيت الجهاز (افتراضي)'
                            : id;
                        return ListTile(
                          dense: true,
                          leading: Icon(
                            isSelected
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off,
                            color: isSelected
                                ? Theme.of(context).colorScheme.primary
                                : null,
                          ),
                          title: Text(title),
                          onTap: () => Navigator.pop(dialogContext, id),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
            ],
          );
        },
      ),
    );
    searchController.dispose();
    if (selected == null || selected == profile.timeZoneId) return;
    await StoreProfileService.updateProfile(
      profile.copyWith(timeZoneId: selected),
    );
    await _reload();
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('تم تحديث توقيت ${profile.name}')));
    }
  }

  Future<void> _switchTo(StoreProfile target) async {
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final settings = context.read<SettingsProvider>();
    final invoices = context.read<InvoicesProvider>();
    final inventory = context.read<InventoryProvider>();
    final intel = context.read<IntelligenceProvider>();

    // 1) حفظ قيم الإعدادات الحالية في ملف المتجر النشط الحالي.
    final currentActive = StoreProfileService.activeProfile(_profiles);
    if (currentActive != null) {
      final org = settings.org;
      final updated = currentActive.copyWith(
        name: org.name.trim().isNotEmpty ? org.name : currentActive.name,
        phone: org.phone,
        address: org.address,
        vatNumber: org.vatNumber,
        email: org.email,
        website: org.website,
        logoPath: org.logoPath,
        currency: settings.defaultCurrency,
      );
      await StoreProfileService.updateProfile(updated);
    }

    // 2) كتابة قيم المتجر الهدف في الإعدادات.
    await settings.updateOrg(
      name: target.name,
      phone: target.phone,
      address: target.address,
      vatNumber: target.vatNumber,
      email: target.email,
      website: target.website,
      logoPath: target.logoPath,
    );

    // 3) تبديل قاعدة البيانات — يُمنع أثناء عملية كتابة جارية.
    bool changed;
    try {
      changed = await StoreProfileService.switchTo(target.id);
    } on StoreSwitchBusyException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'تعذر التبديل الآن — هناك عملية حفظ جارية. انتظر لحظة ثم أعد المحاولة.',
            ),
            duration: Duration(seconds: 3),
          ),
        );
      }
      return;
    }

    // 4) إعادة تحميل كل المزودين إن تغير المتجر.
    if (changed) {
      await invoices.load();
      await inventory.load();
      await settings.load();
      intel.sync(invoices.allInvoices);
    }

    if (mounted) {
      nav.pop();
      messenger.showSnackBar(
        SnackBar(content: Text('تم التبديل إلى متجر: ${target.name}')),
      );
    }
  }

  Future<void> _createStore() async {
    final nameCtl = TextEditingController();
    final currencyCtl = TextEditingController(text: 'SAR');
    String activityId = 'general';
    int accent = 0xFF12B886;
    int dark = 0xFF0F766E;

    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheet) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(sheetCtx).viewInsets.bottom,
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.storefront_rounded,
                        color: Color(0xFF0F766E),
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'متجر جديد',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(sheetCtx, false),
                      ),
                    ],
                  ),
                  const Divider(),
                  const SizedBox(height: 8),
                  TextField(
                    controller: nameCtl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'اسم المتجر',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.store_rounded),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: currencyCtl,
                          decoration: const InputDecoration(
                            labelText: 'العملة',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: activityId,
                          decoration: const InputDecoration(
                            labelText: 'النشاط',
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            for (final a in StoreActivity.all)
                              DropdownMenuItem(
                                value: a.id,
                                child: Text(a.label),
                              ),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              activityId = v;
                              setSheet(() {});
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      'لون الهوية',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(height: 6),
                  _ColorSwatchPicker(
                    selected: accent,
                    onChanged: (c) {
                      accent = c;
                      setSheet(() {});
                    },
                  ),
                  const SizedBox(height: 6),
                  const Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      'اللون الداكن',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(height: 6),
                  _ColorSwatchPicker(
                    selected: dark,
                    onChanged: (c) {
                      dark = c;
                      setSheet(() {});
                    },
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: () async {
                      final name = nameCtl.text.trim();
                      if (name.isEmpty) {
                        ScaffoldMessenger.of(sheetCtx).showSnackBar(
                          const SnackBar(content: Text('أدخل اسم المتجر')),
                        );
                        return;
                      }
                      await StoreProfileService.createProfile(
                        name: name,
                        currency: currencyCtl.text.trim().isEmpty
                            ? 'SAR'
                            : currencyCtl.text.trim(),
                        activityId: activityId,
                        accentColorValue: accent,
                        darkColorValue: dark,
                      );
                      if (sheetCtx.mounted) Navigator.pop(sheetCtx, true);
                    },
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('إنشاء المتجر'),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF12B886),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    nameCtl.dispose();
    currencyCtl.dispose();
    if (created == true) await _reload();
  }

  Future<void> _deleteStore(StoreProfile p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('حذف المتجر'),
        content: Text(
          'سيُحذف متجر "${p.name}" وكل بياناته (فواتير/عملاء/أصناف) '
          'نهائياً. لا يمكن التراجع. متابعة؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dCtx, true),
            child: const Text('حذف نهائي'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final done = await StoreProfileService.deleteProfile(p.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(done ? 'تم حذف المتجر' : 'تعذر الحذف (افتراضي أو نشط)'),
      ),
    );
    if (done) await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final activeId = StoreProfileService.activeStoreId;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.8,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    const Icon(
                      Icons.storefront_rounded,
                      color: Color(0xFF0F766E),
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'المتاجر',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              const Divider(),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: _profiles.length,
                    itemBuilder: (ctx, i) {
                      final p = _profiles[i];
                      final isActive = p.id == activeId;
                      return _StoreTile(
                        profile: p,
                        isActive: isActive,
                        onSwitch: () => _switchTo(p),
                        onEditTimeZone: () => _editTimeZone(p),
                        onDelete: p.isDefault || isActive
                            ? null
                            : () => _deleteStore(p),
                      );
                    },
                  ),
                ),
              const Divider(),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: FilledButton.icon(
                  onPressed: _createStore,
                  icon: const Icon(Icons.add_business_rounded),
                  label: const Text('إنشاء متجر جديد'),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF12B886),
                    minimumSize: const Size.fromHeight(46),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  'كل متجر له بياناته المنفصلة (فواتير/عملاء/أصناف/مخزون) '
                  'في ملف قاعدة بيانات مستقل. التبديل يعيد تحميل البيانات.',
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// بطاقة متجر واحد في القائمة.
class _StoreTile extends StatelessWidget {
  const _StoreTile({
    required this.profile,
    required this.isActive,
    required this.onSwitch,
    required this.onEditTimeZone,
    required this.onDelete,
  });

  final StoreProfile profile;
  final bool isActive;
  final VoidCallback onSwitch;
  final VoidCallback onEditTimeZone;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      color: isActive
          ? const Color(0xFF12B886).withValues(alpha: 0.08)
          : scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isActive
              ? const Color(0xFF12B886).withValues(alpha: 0.4)
              : scheme.outlineVariant,
        ),
      ),
      child: ListTile(
        contentPadding: const EdgeInsetsDirectional.only(start: 14, end: 8),
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: Color(profile.accentColorValue).withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: Color(profile.accentColorValue).withValues(alpha: 0.3),
            ),
          ),
          child: Icon(
            profile.isDefault ? Icons.store_mall_directory : Icons.storefront,
            color: Color(profile.darkColorValue),
          ),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                profile.name,
                style: const TextStyle(fontWeight: FontWeight.bold),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (isActive)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF12B886),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  'نشط',
                  style: TextStyle(color: Colors.white, fontSize: 10),
                ),
              ),
          ],
        ),
        subtitle: Text(
          [
            profile.activity.label,
            profile.currency,
            StoreTimeZone.label(profile.timeZoneId),
            if (profile.phone.isNotEmpty) profile.phone,
          ].join(' • '),
          style: const TextStyle(fontSize: 11),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.schedule_rounded, size: 20),
              tooltip: 'تعديل توقيت التقارير',
              color: const Color(0xFF0F766E),
              onPressed: onEditTimeZone,
            ),
            if (!isActive)
              IconButton(
                icon: const Icon(Icons.swap_horiz_rounded),
                tooltip: 'تبديل إليه',
                color: const Color(0xFF0F766E),
                onPressed: onSwitch,
              ),
            if (onDelete != null)
              IconButton(
                icon: const Icon(Icons.delete_outline_rounded, size: 20),
                tooltip: 'حذف',
                color: Colors.red.shade400,
                onPressed: onDelete,
              ),
          ],
        ),
        onTap: isActive ? null : onSwitch,
      ),
    );
  }
}

/// منتقي ألوان بسيط — لوحات مفترضة (لا ذهبي).
class _ColorSwatchPicker extends StatelessWidget {
  const _ColorSwatchPicker({required this.selected, required this.onChanged});

  final int selected;
  final ValueChanged<int> onChanged;

  static const List<int> _swatches = [
    0xFF12B886, // نعناعي
    0xFF0F766E, // تيل
    0xFF059669, // أخضر زمردي
    0xFF0EA5E9, // سماوي
    0xFF2563EB, // أزرق
    0xFF4F46E5, // نيلي
    0xFF7C3AED, // بنفسجي
    0xFFDB2777, // وردي
    0xFFDC2626, // أحمر
    0xFF475569, // رمادي داكن
  ];

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final c in _swatches)
          GestureDetector(
            onTap: () => onChanged(c),
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: Color(c),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: selected == c ? Colors.white : Colors.transparent,
                  width: 2,
                ),
                boxShadow: selected == c
                    ? [
                        BoxShadow(
                          color: Color(c).withValues(alpha: 0.5),
                          blurRadius: 8,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
              child: selected == c
                  ? const Icon(Icons.check, color: Colors.white, size: 18)
                  : null,
            ),
          ),
      ],
    );
  }
}
