part of '../import_center_screen.dart';

/// قسم الرفع في مركز الاستيراد: واجهة اختيار الملف وبطاقات
/// الصيغ المدعومة [_formatTile] — امتداد على حالة الشاشة،
/// منقول حرفياً من الملف الأصلي.

extension _ImportCenterPickerSection on _ImportCenterScreenState {
  Widget _buildPickView(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SoftCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                IconBadge(
                  icon: Icons.upload_file_rounded,
                  color: const Color(0xFFD97706),
                  size: 56,
                ),
                const SizedBox(height: 12),
                Text(
                  'ارفع ملفك بأي صيغة — سيقرأه التطبيق محلياً',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 6),
                Text(
                  'يستخرج الأصناف والعملاء تلقائياً بتعيين أعمدة ذكي '
                  'عربي/إنجليزي، مع كشف التكرارات قبل الاستيراد.',
                  style: theme.textTheme.bodySmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _pickTableFile,
                  icon: const Icon(Icons.folder_open_rounded),
                  label: const Text('اختيار ملف (Excel / CSV / JSON / PDF)'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickImage(fromCamera: true),
                        icon: const Icon(Icons.camera_alt_outlined),
                        label: const Text('تصوير'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickImage(fromCamera: false),
                        icon: const Icon(Icons.photo_outlined),
                        label: const Text('صورة من المعرض'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionHeader(title: 'الصيغ المدعومة', icon: Icons.grid_view_rounded),
          const SizedBox(height: 8),
          _formatTile(
            context,
            icon: Icons.table_chart_rounded,
            color: const Color(0xFF16A34A),
            title: 'Excel (xlsx)',
            subtitle: 'قوائم الأصناف والعملاء — ترويسة عربية أو إنجليزية',
          ),
          _formatTile(
            context,
            icon: Icons.description_rounded,
            color: const Color(0xFF2563EB),
            title: 'CSV / TSV / TXT',
            subtitle: 'بكل الترميزات: UTF-8 و Windows-1256 (Excel العربي)',
          ),
          _formatTile(
            context,
            icon: Icons.code_rounded,
            color: const Color(0xFF7C3AED),
            title: 'JSON',
            subtitle: '[{"name":"..."}] أو {"items": [...]} أو نسخة احتياطية',
          ),
          _formatTile(
            context,
            icon: Icons.article_rounded,
            color: const Color(0xFF059669),
            title: 'Word (docx)',
            subtitle: 'جدول الأصناف/العملاء داخل المستند أو الفقرات النصية',
          ),
          _formatTile(
            context,
            icon: Icons.picture_as_pdf_rounded,
            color: const Color(0xFFDC2626),
            title: 'PDF نصي',
            subtitle: 'استخراج تقريبي للنص وأسطر الفاتورة محلياً',
          ),
          _formatTile(
            context,
            icon: Icons.document_scanner_rounded,
            color: const Color(0xFFD97706),
            title: 'صورة فاتورة أو جرد',
            subtitle: 'قراءة ضوئية عربية على الجهاز (OCR)',
          ),
          const SizedBox(height: 12),
          InfoBanner(
            message:
                'خصوصية كاملة: الملفات لا تُرفع لأي جهة — '
                'كل التحليل يتم داخل هاتفك.',
            icon: Icons.lock_outline_rounded,
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Card(
              color: theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Icon(Icons.error_outline, color: theme.colorScheme.error),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_error!)),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _formatTile(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SoftCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 19, color: color),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 10.5,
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
