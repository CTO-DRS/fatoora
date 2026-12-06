part of '../reports_screen.dart';

/// بطاقة تقرير الفترة المخصصة (بند 14): بناء البطاقة واختيار
/// التاريخين مع ضمان ترتيبهما.
extension _ReportsCustomPeriod on _ReportsScreenState {
  // ---------- تقرير فترة مخصص (بند 14) ----------

  Widget _buildCustomPeriodCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
                Icon(
                  Icons.event_note_rounded,
                  color: const Color(0xFF0F766E),
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'حدّد فترة زمنية مخصصة وصدّر تقرير PDF بهوية متجرك',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _dateTile(
                    context,
                    label: 'من تاريخ',
                    date: _customFrom,
                    onTap: () => _pickDate(isFrom: true),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Text('—'),
                ),
                Expanded(
                  child: _dateTile(
                    context,
                    label: 'إلى تاريخ',
                    date: _customTo,
                    onTap: () => _pickDate(isFrom: false),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF0F766E),
                ),
                onPressed: _exportingCustom ? null : _exportCustomPeriod,
                icon: _exportingCustom
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.picture_as_pdf_rounded, size: 18),
                label: const Text('تصدير PDF'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dateTile(
    BuildContext context, {
    required String label,
    required DateTime date,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFF12B886).withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: const Color(0xFF12B886).withValues(alpha: 0.3),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(
                  Icons.calendar_today_rounded,
                  size: 14,
                  color: const Color(0xFF0F766E),
                ),
                const SizedBox(width: 6),
                Text(
                  '${date.year}/${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: Color(0xFF0F2A24),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final initial = isFrom ? _customFrom : _customTo;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    _setState(() {
      if (isFrom) {
        _customFrom = picked;
        // ضمان أن «من» قبل «إلى».
        if (!_customFrom.isBefore(_customTo)) {
          _customTo = DateTime(
            _customFrom.year,
            _customFrom.month,
            _customFrom.day + 1,
          );
        }
      } else {
        _customTo = picked;
        if (!_customTo.isAfter(_customFrom)) {
          _customFrom = DateTime(
            _customTo.year,
            _customTo.month,
            _customTo.day - 1,
          );
        }
      }
    });
  }
}
