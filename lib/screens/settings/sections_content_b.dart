part of '../settings_screen.dart';

/// أقسام الإعدادات — المحتوى (ب): مجموعات المستندات والصوت
/// والأوامر والذكاء السحابي وإدارة النشاط.

extension _SettingsContentB on _SettingsScreenState {
  List<Widget> _buildDocumentsGroup(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return [
      if (widget.initialSection == SettingsSection.documents) ...[
        const _Section(
          title: 'التوقيع والختم',
          subtitle:
              'أضف توقيعك وختم منشأتك (رسم أو رفع صورة)، واختر قالباً يُطبع تلقائياً على كل المستندات.',
          child: OwnerMarksSection(),
        ),
        const SizedBox(height: 12),
        _Section(
          title: 'قالب ملفات PDF',
          subtitle:
              'اختر القالب المفضل — يُطبق على كل الفواتير والتقارير المصدرة.',
          child: Consumer<SettingsProvider>(
            builder: (context, settings, _) {
              return Column(
                children: [
                  for (final t in PdfTemplate.values)
                    RadioListTile<PdfTemplate>(
                      contentPadding: EdgeInsets.zero,
                      value: t,
                      groupValue: settings.pdfTemplate,
                      title: Text(
                        t.label,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13.5,
                        ),
                      ),
                      subtitle: Text(
                        t.hint,
                        style: const TextStyle(fontSize: 11),
                      ),
                      onChanged: (v) {
                        if (v != null) {
                          settings.updatePdfOptions(template: v);
                        }
                      },
                    ),
                  const Divider(height: 18),
                  const Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      'مقاس ورق الفاتورة',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  for (final size in PdfPaperSize.values)
                    RadioListTile<PdfPaperSize>(
                      contentPadding: EdgeInsets.zero,
                      value: size,
                      groupValue: settings.pdfPaperSize,
                      title: Text(
                        size.label,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13.5,
                        ),
                      ),
                      subtitle: Text(
                        size.hint,
                        style: const TextStyle(fontSize: 11),
                      ),
                      onChanged: (value) {
                        if (value != null) {
                          settings.updatePdfOptions(paperSize: value);
                        }
                      },
                    ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'عمود الوحدة منفصل عن الكمية',
                      style: TextStyle(fontSize: 12.5),
                    ),
                    value: settings.showUnitColumn,
                    onChanged: (v) =>
                        settings.updatePdfOptions(showUnitColumn: v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'إظهار أعمدة الجملة عند توفر بياناتها',
                      style: TextStyle(fontSize: 12.5),
                    ),
                    value: settings.showWholesaleColumns,
                    onChanged: (v) =>
                        settings.updatePdfOptions(showWholesaleColumns: v),
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 16),

        _Section(
          title: 'هوية PDF والقراءة',
          subtitle: 'خصص ألوان الفواتير والتقارير وهوامش الورق وحجم النص.',
          child: Consumer<SettingsProvider>(
            builder: (context, settings, _) {
              final a4Margin = (_a4MarginDraft ?? settings.a4MarginMm).clamp(
                3.0,
                24.0,
              );
              final thermalMargin =
                  (_thermalMarginDraft ?? settings.thermalMarginMm).clamp(
                    1.0,
                    8.0,
                  );
              final fontScale = (_fontScaleDraft ?? settings.fontScale).clamp(
                0.8,
                1.4,
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: Color(settings.headerColor),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: scheme.outlineVariant),
                      ),
                    ),
                    title: const Text('اللون الأساسي'),
                    subtitle: Text(
                      '#${_hexColor(settings.headerColor)} · تعديل يدوي',
                    ),
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: () => _editPdfColor(
                      'اللون الأساسي للفواتير والتقارير',
                      settings.headerColor,
                      primary: true,
                    ),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: Color(settings.secondaryColor),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: scheme.outlineVariant),
                      ),
                    ),
                    title: const Text('اللون الثانوي'),
                    subtitle: Text(
                      '#${_hexColor(settings.secondaryColor)} · تعديل يدوي',
                    ),
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: () => _editPdfColor(
                      'اللون الثانوي للفواتير والتقارير',
                      settings.secondaryColor,
                      primary: false,
                    ),
                  ),
                  const Divider(height: 18),
                  Text('هامش صفحات A4: ${a4Margin.toStringAsFixed(1)} مم'),
                  Slider(
                    value: a4Margin.toDouble(),
                    min: 3,
                    max: 24,
                    divisions: 42,
                    label: '${a4Margin.toStringAsFixed(1)} مم',
                    onChanged: (value) =>
                        _setState(() => _a4MarginDraft = value),
                    onChangeEnd: (value) async {
                      await context.read<SettingsProvider>().updatePdfOptions(
                        a4MarginMm: value,
                      );
                      if (mounted) _setState(() => _a4MarginDraft = null);
                    },
                  ),
                  Text(
                    'هامش الإيصال الحراري: ${thermalMargin.toStringAsFixed(1)} مم',
                  ),
                  Slider(
                    value: thermalMargin.toDouble(),
                    min: 1,
                    max: 8,
                    divisions: 14,
                    label: '${thermalMargin.toStringAsFixed(1)} مم',
                    onChanged: (value) =>
                        _setState(() => _thermalMarginDraft = value),
                    onChangeEnd: (value) async {
                      await context.read<SettingsProvider>().updatePdfOptions(
                        thermalMarginMm: value,
                      );
                      if (mounted) _setState(() => _thermalMarginDraft = null);
                    },
                  ),
                  Text('مقياس حجم الخط: ${(fontScale * 100).round()}%'),
                  Slider(
                    value: fontScale.toDouble(),
                    min: 0.8,
                    max: 1.4,
                    divisions: 6,
                    label: '${(fontScale * 100).round()}%',
                    onChanged: (value) =>
                        _setState(() => _fontScaleDraft = value),
                    onChangeEnd: (value) async {
                      await context.read<SettingsProvider>().updatePdfOptions(
                        fontScale: value,
                      );
                      if (mounted) _setState(() => _fontScaleDraft = null);
                    },
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 16),

        _Section(
          title: 'عرض الأرقام',
          subtitle: 'للعرض فقط — لا يؤثر على القيم المخزنة أو الحسابات.',
          child: Consumer<SettingsProvider>(
            builder: (context, settings, _) {
              return Row(
                children: [
                  Expanded(
                    child: SegmentedButton<DigitStyle>(
                      segments: const [
                        ButtonSegment(
                          value: DigitStyle.western,
                          label: Text('123456789'),
                        ),
                        ButtonSegment(
                          value: DigitStyle.arabicIndic,
                          label: Text('١٢٣٤٥٦٧٨٩'),
                        ),
                      ],
                      selected: {settings.digitStyle},
                      onSelectionChanged: (s) =>
                          settings.updateDigitStyle(s.first),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 16),
      ],
    ];
  }

  List<Widget> _buildVoiceGroup(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return [
      if (widget.initialSection == SettingsSection.voice) ...[
        _Section(
          title: 'الصوت والأوامر',
          subtitle: 'تحكم في إتاحة الميكروفون وطريقة الاستماع في مركز الأوامر.',
          child: Consumer<SettingsProvider>(
            builder: (context, settings, _) => Column(
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: Icon(
                    Icons.mic_none_rounded,
                    color: scheme.primary,
                  ),
                  title: const Text(
                    'تفعيل الأوامر الصوتية',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: const Text(
                    'إظهار إمكانية تحويل الكلام إلى أمر أو بحث',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  value: settings.voiceCommandsEnabled,
                  onChanged: (value) =>
                      settings.updateVoiceOptions(enabled: value),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: Icon(Icons.hearing_rounded, color: scheme.primary),
                  title: const Text(
                    'تذكّر وضع الاستماع المستمر',
                    style: TextStyle(fontSize: 12.5),
                  ),
                  subtitle: const Text(
                    'يظل الميكروفون مفتوحاً بين الأوامر عند اختيار هذا الوضع',
                    style: TextStyle(fontSize: 11),
                  ),
                  value: settings.voiceContinuous,
                  onChanged: settings.voiceCommandsEnabled
                      ? (value) =>
                            settings.updateVoiceOptions(continuous: value)
                      : null,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: Icon(
                    Icons.record_voice_over_rounded,
                    color: scheme.primary,
                  ),
                  // v0.3.16: العبارة المعروضة هي المخصصة الحالية لا الثابتة.
                  title: Text(
                    'بوابة كلمة السحرية «${settings.voiceWakePhrase}»',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  subtitle: const Text(
                    'لا يمرّ أمر صوتي إلا إذا تضمن العبارة — يمنع ملء مركز '
                    'الأوامر بكلام المحيط في الاستماع المستمر',
                    style: TextStyle(fontSize: 11),
                  ),
                  value: settings.voiceWakeWord,
                  onChanged: settings.voiceCommandsEnabled
                      ? (value) => settings.updateVoiceOptions(wakeWord: value)
                      : null,
                ),
                // لوحة تخصيص العبارة (v0.3.16): زر تغيير + إرجاع
                // الافتراضية عندما تكون العبارة مخصصة فعلاً.
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      Icon(Icons.tune_rounded, size: 18, color: scheme.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'العبارة الحالية: «${settings.voiceWakePhrase}»',
                          style: const TextStyle(fontSize: 11.5),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      TextButton(
                        onPressed: settings.voiceCommandsEnabled
                            ? () => _editWakePhrase(settings)
                            : null,
                        child: const Text('تغيير'),
                      ),
                      if (settings.voiceWakePhrase !=
                          WakeWordEngine.defaultWakePhrase)
                        TextButton(
                          onPressed: settings.voiceCommandsEnabled
                              ? () => settings.updateVoiceOptions(
                                  wakePhrase: WakeWordEngine.defaultWakePhrase,
                                )
                              : null,
                          child: const Text('الافتراضية'),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'تعتمد دقة التعرّف وتوفّر العمل دون إنترنت على خدمة الكلام وإعدادات جهازك.',
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        _Section(
          title: 'مركز الأوامر',
          subtitle: 'ابحث في البيانات أو ابدأ أمراً عربياً كتابةً أو بالصوت.',
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.terminal_rounded, color: scheme.primary),
            title: const Text('فتح مركز الأوامر والبحث'),
            trailing: const Icon(Icons.chevron_left_rounded),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const CommandCenterScreen()),
            ),
          ),
        ),
        const SizedBox(height: 16),
      ],
    ];
  }

  List<Widget> _buildAiGroup(BuildContext context) {
    return [
      if (widget.initialSection == SettingsSection.ai) ...[
        _Section(
          title: 'شرح سحابي تكميلي',
          subtitle:
              'اختياري بالكامل؛ المبالغ والحسابات تبقى محلية. '
              'سيظهر نص الإرسال كاملاً للمراجعة قبل كل طلب.',
          child: const AiProviderSettingsSection(),
        ),
        const SizedBox(height: 16),
      ],
    ];
  }

  List<Widget> _buildOperationsGroup(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return [
      if (widget.initialSection == SettingsSection.operations) ...[
        _Section(
          title: 'المخزون والمشتريات',
          subtitle: 'الموردون ومشترياتهم وأرصدة الأصناف وإعادة التموين.',
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.inventory_2_outlined),
            title: const Text('فتح المخزون والمشتريات'),
            trailing: const Icon(Icons.chevron_left_rounded),
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const InventoryScreen())),
          ),
        ),
        const SizedBox(height: 16),

        _Section(
          title: 'دليل الحسابات ومراكز التكلفة',
          subtitle:
              'الشجرة المحاسبية الكاملة (أصول، التزامات، حقوق ملكية، '
              'إيرادات، مصروفات) — أضف حسابات مخصصة وفعّل مراكز التكلفة '
              'للتقارير المالية المتوازنة.',
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.account_tree_outlined, color: scheme.primary),
            title: const Text('فتح دليل الحسابات ومراكز التكلفة'),
            subtitle: const Text(
              'القيود المزدوجة المتوازنة تُبنى تلقائياً لكل مستند — '
              'القوائم المالية تظهر في مركز التقارير',
              style: TextStyle(fontSize: 11.5),
            ),
            trailing: const Icon(Icons.chevron_left_rounded),
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const AccountsScreen())),
          ),
        ),
        const SizedBox(height: 16),

        _Section(
          title: 'وضع التدريب',
          subtitle:
              'جرّب كل الميزات ببيانات تجريبية في متجر معزول — '
              'بياناتك الحقيقية لا تُلمس إطلاقاً.',
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.school_rounded, color: scheme.primary),
            title: const Text('دخول وضع التدريب'),
            subtitle: const Text(
              '8 أصناف و5 عملاء و6 مستندات جاهزة في متجر تدريبي '
              'مستقل بقاعدة بيانات خاصة',
              style: TextStyle(fontSize: 11.5),
            ),
            trailing: const Icon(Icons.chevron_left_rounded),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const TrainingModeScreen()),
            ),
          ),
        ),
        const SizedBox(height: 16),

        _Section(
          title: 'المسح الضوئي والذكاء في الإدخال',
          subtitle:
              'مسح الفواتير بالكاميرا وقراءة قوائم الجرد اليدوية — '
              'القراءة على الجهاز مباشرة ولا يُرفع شيء للإنترنت.',
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              Icons.document_scanner_outlined,
              color: scheme.primary,
            ),
            title: const Text('مسح فاتورة بالكاميرا'),
            subtitle: const Text(
              'التقط صورة الفاتورة وسيستخرج التطبيق الأصناف والكميات '
              'والأسعار للمراجعة قبل الاستيراد',
              style: TextStyle(fontSize: 11.5),
            ),
            trailing: const Icon(Icons.chevron_left_rounded),
            onTap: _openScan,
          ),
        ),
        const SizedBox(height: 16),
      ],
    ];
  }
}
