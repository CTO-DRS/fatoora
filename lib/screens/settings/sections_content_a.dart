part of '../settings_screen.dart';

/// أقسام الإعدادات — المحتوى (أ): مُوزّع محتوى القسم
/// [_buildSectionContent] مع مجموعة ZATCA والمجموعة التجارية.

extension _SettingsContentA on _SettingsScreenState {
  Widget _buildSectionContent(BuildContext context) {
    // الحجب العميق للقسم: الفتح المباشر من أي شاشة يُفحص هنا
    // قبل بناء أي محتوى، فلا يظهر شيء من قسم بلا صلاحية.
    final section = widget.initialSection;
    final requiredPermission = section?.requiredPermission;
    if (section != null &&
        requiredPermission != null &&
        !context.watch<AccessSession>().can(requiredPermission)) {
      return NoPermissionPanel(
        permission: requiredPermission,
        title: 'هذا القسم يحتاج صلاحية أعلى',
        compact: true,
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        ..._buildZatcaGroup(context),
        ..._buildBusinessGroup(context),
        ..._buildDocumentsGroup(context),
        ..._buildVoiceGroup(context),
        ..._buildAiGroup(context),
        ..._buildOperationsGroup(context),
        ..._buildSecurityGroup(context),
        ..._buildAppearanceGroup(context),
        ..._buildAccessibilityGroup(context),
        ..._buildBackupGroup(context),
        ..._buildSyncGroup(context),
        // بطاقة مساعدة الاختصارات (تظهر في كل الأقسام).
        _ShortcutsHelpCard(),
        const SizedBox(height: 16),
        ..._buildAboutGroup(context),
      ],
    );
  }

  List<Widget> _buildZatcaGroup(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return [
      if (widget.initialSection == SettingsSection.zatca) ...[
        _Section(
          title: 'الفاتورة الإلكترونية — المرحلة الثانية',
          subtitle:
              'الختم المحلي للفواتير المبسطة (XML وبصمة وتوقيع ورمز QR '
              'بوسوم 1-9)، والإبلاغ الاختياري لبوابة فاتورة بموافقة صريحة '
              'لكل فاتورة. الاسم والرقم الضريبي يُقرآن من الملف التجاري.',
          child: const ZatcaSettingsPanel(),
        ),
        const SizedBox(height: 16),
        _Section(
          title: 'تقرير ZATCA مرحلة 2',
          subtitle:
              'عرض وتصدير تقرير الفواتير المختومة بحالاتها (مُبلّغ/مُخلّص/ملغى) '
              'وصيغ XML و CSV للمحاسب.',
          child: Card(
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
                    Icons.assessment_rounded,
                    color: const Color(0xFF0F766E),
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'تقرير الفواتير المختومة',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          'ملخص ضريبي + تفاصيل كل فاتورة + تصدير XML/CSV.',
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
                      MaterialPageRoute(
                        builder: (_) => const ZatcaPhase2ReportScreen(),
                      ),
                    ),
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: const Text('فتح'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    ];
  }

  List<Widget> _buildBusinessGroup(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return [
      if (widget.initialSection == SettingsSection.business) ...[
        _Section(
          title: 'بيانات المؤسسة',
          subtitle: 'تظهر هذه البيانات في ترويسة كل ملف PDF بدل النص العام.',
          child: Column(
            children: [
              // مبدّل المتاجر المتعددة — كل متجر بهويته وبياناته المنفصلة.
              Card(
                elevation: 0,
                color: const Color(0x140F766E),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: Color(0x3312B886)),
                ),
                child: ListTile(
                  leading: const Icon(
                    Icons.storefront_rounded,
                    color: Color(0xFF0F766E),
                  ),
                  title: const Text(
                    'المتاجر المتعددة',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: const Text(
                    'كل متجر بهويته وبياناته المنفصلة — بدّل بين متاجرك',
                    style: TextStyle(fontSize: 11),
                  ),
                  trailing: const Icon(
                    Icons.chevron_right_rounded,
                    color: Color(0xFF0F766E),
                  ),
                  onTap: () => showStoreSwitcherSheet(context),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _name,
                onChanged: (v) =>
                    context.read<SettingsProvider>().updateOrg(name: v),
                decoration: AppTheme.fieldOf(context, 'اسم المؤسسة / المتجر'),
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _phone,
                onChanged: (v) =>
                    context.read<SettingsProvider>().updateOrg(phone: v),
                decoration: AppTheme.fieldOf(
                  context,
                  'رقم الهاتف',
                  hint: 'اختياري',
                ),
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _address,
                onChanged: (v) =>
                    context.read<SettingsProvider>().updateOrg(address: v),
                decoration: AppTheme.fieldOf(
                  context,
                  'العنوان',
                  hint: 'اختياري',
                ),
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _email,
                onChanged: (v) =>
                    context.read<SettingsProvider>().updateOrg(email: v),
                decoration: AppTheme.fieldOf(
                  context,
                  'البريد الإلكتروني',
                  hint: 'اختياري',
                ),
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _website,
                onChanged: (v) =>
                    context.read<SettingsProvider>().updateOrg(website: v),
                decoration: AppTheme.fieldOf(
                  context,
                  'الموقع الإلكتروني',
                  hint: 'اختياري — مثال: example.com',
                ),
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _vat,
                onChanged: (v) =>
                    context.read<SettingsProvider>().updateOrg(vatNumber: v),
                decoration: AppTheme.fieldOf(
                  context,
                  'الرقم الضريبي (15 رقماً)',
                  hint: 'اختياري — يفعّل رمز QR الضريبي في الفواتير',
                ),
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
              ),
              const SizedBox(height: 14),
              Consumer<SettingsProvider>(
                builder: (context, settings, _) {
                  final logoBytes = settings.logoBytes;
                  return Row(
                    children: [
                      Container(
                        width: 62,
                        height: 62,
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          color: logoBytes == null
                              ? scheme.surfaceContainerHighest
                              : Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: scheme.outlineVariant),
                        ),
                        child: logoBytes == null
                            ? Icon(
                                Icons.storefront_outlined,
                                color: scheme.onSurfaceVariant,
                              )
                            : Image.memory(
                                logoBytes,
                                fit: BoxFit.contain,
                                errorBuilder: (_, _, _) => Icon(
                                  Icons.broken_image_outlined,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'شعار المنشأة',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            Text(
                              'يُحفظ داخل التطبيق ويُضمّن في PDF',
                              style: TextStyle(
                                fontSize: 11,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            Wrap(
                              spacing: 4,
                              children: [
                                TextButton.icon(
                                  onPressed: _pickBrandLogo,
                                  icon: const Icon(Icons.upload_file_rounded),
                                  label: Text(
                                    logoBytes == null ? 'اختيار شعار' : 'تغيير',
                                  ),
                                ),
                                if (logoBytes != null)
                                  TextButton.icon(
                                    onPressed: _removeBrandLogo,
                                    icon: const Icon(
                                      Icons.delete_outline_rounded,
                                    ),
                                    label: const Text('إزالة'),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        _Section(
          title: 'العملة الافتراضية',
          subtitle:
              'تُعبأ تلقائياً في المستندات الجديدة — ويمكن تغييرها لكل مستند.',
          child: Column(
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => showCurrencyPicker(
                  context,
                  current: context.read<SettingsProvider>().defaultCurrency,
                  onSelected: (v) =>
                      context.read<SettingsProvider>().updateDefaultCurrency(v),
                ),
                child: Consumer<SettingsProvider>(
                  builder: (context, settings, _) {
                    final cur = settings.defaultCurrency;
                    final c = CurrencyCatalog.find(cur);
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 13,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: scheme.outlineVariant),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.currency_exchange_rounded,
                            size: 19,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  c?.nameAr ??
                                      (cur.isEmpty ? 'بدون عملة محددة' : cur),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13.5,
                                  ),
                                ),
                                Text(
                                  c == null
                                      ? 'عملة حرة'
                                      : '${c.code} • رمز العرض: ${c.symbol}',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.expand_more_rounded,
                            size: 19,
                            color: scheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
      ],
    ];
  }
}
