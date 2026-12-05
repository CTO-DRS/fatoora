part of '../import_center_screen.dart';

/// قسم المراجعة والتعيين: موزع واجهة المراجعة [_buildReviewView]،
/// قالب الترحيل، بطاقة تعيين الأعمدة، خيارات الاستيراد وزر
/// التنفيذ — امتداد على حالة الشاشة، منقول حرفياً.

extension _ImportCenterMappingSection on _ImportCenterScreenState {
  Widget _buildReviewView(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final analysis = _analysis!;
    final prep = _prep;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // بطاقة الملف.
          SoftCard(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                IconBadge(
                  icon: Icons.description_rounded,
                  color: scheme.primary,
                  size: 44,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _fileName ?? 'ملف',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13.5,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${sourceLabel(analysis.source)} • '
                        '${analysis.table.rows.length} صف',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  tooltip: 'إلغاء',
                  onPressed: _reset,
                ),
              ],
            ),
          ),
          if (analysis.warning != null) ...[
            const SizedBox(height: 10),
            InfoBanner(
              message: analysis.warning!,
              icon: Icons.warning_amber_rounded,
              color: const Color(0xFFD97706),
            ),
          ],
          for (final n in analysis.notes) ...[
            const SizedBox(height: 10),
            InfoBanner(message: n),
          ],
          const SizedBox(height: 14),
          SectionHeader(title: 'وجهة الاستيراد', icon: Icons.flag_rounded),
          const SizedBox(height: 6),
          FilterPills<ImportTarget>(
            items: [
              (ImportTarget.auto, 'تلقائي', Icons.auto_fix_high_rounded),
              (ImportTarget.items, 'الأصناف', Icons.inventory_2_rounded),
              (ImportTarget.customers, 'العملاء', Icons.people_alt_rounded),
              (
                ImportTarget.invoice,
                'فاتورة كاملة',
                Icons.receipt_long_rounded,
              ),
            ],
            selected: _target,
            onSelect: (v) {
              _setState(() {
                _target = v;
                _refreshPreparation();
              });
            },
          ),
          if (_target != ImportTarget.invoice) ...[
            const SizedBox(height: 14),
            _buildPresetSelector(context),
          ],
          const SizedBox(height: 14),
          if (_target == ImportTarget.invoice) ...[
            _buildInvoiceReviewCard(context),
            const SizedBox(height: 14),
            _buildInvoiceConfirmButton(context),
          ] else if (prep != null) ...[
            _buildMappingCard(context, prep),
            const SizedBox(height: 12),
            _buildOptionsCard(context),
            const SizedBox(height: 12),
            _buildRowsPreview(context, prep),
            const SizedBox(height: 14),
            _buildImportButton(context, prep),
          ] else ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'لم تُستخرج صفوف — تأكد أن الملف يحتوي جدول بيانات.',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// بطاقة اختيار قالب الترحيل من الأنظمة المعروفة (دفترة...).
  ///
  /// اختياري: إن اختار المستخدم قالباً يُطبَّق كطبقة override على
  /// تعيين الأعمدة — للأنظمة المعروفة الأسماء ثابتة فيُعتمد عليها.
  Widget _buildPresetSelector(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final available = kMigrationPresets
        .where((p) => p.supports(_target))
        .toList(growable: false);
    if (available.isEmpty) return const SizedBox.shrink();
    final selected = _selectedPresetId == null
        ? null
        : findPresetById(_selectedPresetId!);
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.swap_horiz_rounded, color: _kMint, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'قالب الترحيل (اختياري)',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'إن كنت ترحّل من نظام محاسبي معروف، اختر قالباً ليُعين '
              'الأعمدة تلقائياً بدل التخمين.',
              style: TextStyle(
                fontSize: 11.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _presetChip(
                  context,
                  label: 'تلقائي',
                  selected: selected == null,
                  onTap: () {
                    _setState(() {
                      _selectedPresetId = null;
                      _refreshPreparation();
                    });
                  },
                ),
                for (final p in available)
                  _presetChip(
                    context,
                    label: p.name,
                    selected: selected?.id == p.id,
                    onTap: () {
                      _setState(() {
                        _selectedPresetId = p.id;
                        _refreshPreparation();
                      });
                    },
                  ),
              ],
            ),
            if (selected != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      selected.description,
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final c in selected.sampleColumns)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: _kTeal.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              c,
                              style: TextStyle(
                                fontSize: 10.5,
                                color: _kTeal,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _presetChip(
    BuildContext context, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: selected ? _kTeal : Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? _kTeal : _kMint.withValues(alpha: 0.4),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : _kTeal,
            ),
          ),
        ),
      ),
    );
  }

  /// بطاقة تعيين الأعمدة المكتشفة.
  Widget _buildMappingCard(BuildContext context, ImportPreparation prep) {
    final theme = Theme.of(context);
    final mapping = prep.mapping;
    final chips = <Widget>[];
    for (var i = 0; i < mapping.fields.length; i++) {
      final f = mapping.fields[i];
      final header = i < _analysis!.table.headers.length
          ? _analysis!.table.headers[i]
          : 'عمود ${i + 1}';
      if (f == ImportField.none) continue;
      chips.add(
        Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            '$header ← ${fieldLabel(f)}',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.onSurface,
            ),
          ),
        ),
      );
    }
    final unmapped = mapping.fields.where((f) => f == ImportField.none).length;
    return SoftCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.rule_rounded,
                size: 18,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Text(
                'تعيين الأعمدة (تلقائي)',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              Text(
                'ثقة ${(mapping.confidence * 100).round()}%',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          chips.isEmpty
              ? Text(
                  'لم يُتعرف على ترويسة معروفة — سيُستخدم العمود النصي '
                  'كاسم والعمود العشري كسعر.',
                  style: theme.textTheme.bodySmall,
                )
              : Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [for (final c in chips) c],
                ),
          if (unmapped > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '$unmapped عمود غير مستخدم',
                style: TextStyle(
                  fontSize: 10,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildOptionsCard(BuildContext context) {
    return SoftCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      child: Column(
        children: [
          SwitchListTile(
            value: _skipDuplicates,
            onChanged: (v) {
              _setState(() {
                _skipDuplicates = v;
                _refreshPreparation();
              });
            },
            title: const Text(
              'تخطي المكررات',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'السجلات الموجودة مسبقاً لن تُستورد مجدداً',
              style: TextStyle(fontSize: 10.5),
            ),
            dense: true,
          ),
          SwitchListTile(
            value: _updateExisting,
            onChanged: (v) {
              _setState(() {
                _updateExisting = v;
                _refreshPreparation();
              });
            },
            title: const Text(
              'تحديث الموجود بالبيانات الجديدة',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'دمج الأسعار والأكواد الجديدة مع السجلات الحالية',
              style: TextStyle(fontSize: 10.5),
            ),
            dense: true,
          ),
        ],
      ),
    );
  }

  Widget _buildImportButton(BuildContext context, ImportPreparation prep) {
    final count = _importCount;
    return FilledButton.icon(
      onPressed: count == 0 ? null : _importNow,
      icon: const Icon(Icons.download_for_offline_rounded),
      label: Text(
        count == 0
            ? 'لا صفوف صالحة للاستيراد'
            : 'استيراد $count سجل إلى ${fieldLabelOfTarget(prep.target)}',
      ),
    );
  }

  String fieldLabelOfTarget(ImportTarget t) {
    switch (t) {
      case ImportTarget.items:
        return 'الأصناف';
      case ImportTarget.customers:
        return 'العملاء';
      case ImportTarget.invoice:
        return 'الفاتورة الكاملة';
      case ImportTarget.auto:
        return 'الوجهة الذاتية';
    }
  }
}
