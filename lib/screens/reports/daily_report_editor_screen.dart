import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../commerce/store_time_zone.dart';
import '../../database/db_helper.dart';
import '../../models/currency.dart';
import '../../models/expense.dart';
import '../../models/invoice.dart';
import '../../reports/daily_report.dart';
import '../../reports/daily_report_sources.dart';
import '../../services/settings_provider.dart';
import '../../services/store_profile_service.dart';
import '../../widgets/currency_picker.dart';
import '../reports_pdf_screen.dart';

/// إنشاء أو تعديل لقطة تقرير يومي. كل التعديلات محصورة في السند نفسه.
class DailyReportEditorScreen extends StatefulWidget {
  const DailyReportEditorScreen({super.key, this.existing});

  final DailyReport? existing;

  @override
  State<DailyReportEditorScreen> createState() =>
      _DailyReportEditorScreenState();
}

class _DailyReportEditorScreenState extends State<DailyReportEditorScreen> {
  late DateTime _reportDate;
  late String _currency;
  late int _currencyDecimals;
  String _storeName = '';
  String _timeZoneId = StoreTimeZone.systemId;
  String _defaultCurrencyForSources = CurrencyCatalog.defaultCurrency.symbol;
  String? _sourceLoadError;
  List<InvoiceDoc> _invoices = const [];
  List<ExpenseRecord> _sourceExpenses = const [];
  DailyReportSalesSnapshot _yesterdaySales = DailyReportSalesSnapshot.manual(0);
  DailyReportSalesSnapshot _todaySales = DailyReportSalesSnapshot.manual(0);
  List<DailyReportSource> _expenses = [];
  late final TextEditingController _yesterdayController;
  late final TextEditingController _todayController;
  bool _loading = true;
  bool _saving = false;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final report = widget.existing;
    _reportDate = report == null
        ? StoreTimeZone.today(StoreTimeZone.systemId)
        : DateTime.tryParse('${report.reportDateIso}T00:00:00') ??
              DateTime.now();
    _timeZoneId = report?.timeZoneId ?? StoreTimeZone.systemId;
    _currency = report?.currency ?? CurrencyCatalog.defaultCurrency.symbol;
    _currencyDecimals =
        report?.currencyDecimals ?? currencyDecimalsFor(_currency);
    _yesterdaySales =
        report?.yesterdaySales ?? DailyReportSalesSnapshot.manual(0);
    _todaySales = report?.todaySales ?? DailyReportSalesSnapshot.manual(0);
    _expenses = List<DailyReportSource>.from(report?.expenses ?? const []);
    _yesterdayController = TextEditingController(
      text: _inputAmount(_yesterdaySales.amountMinor, _currencyDecimals),
    );
    _todayController = TextEditingController(
      text: _inputAmount(_todaySales.amountMinor, _currencyDecimals),
    );
    _loadSources();
  }

  @override
  void dispose() {
    _yesterdayController.dispose();
    _todayController.dispose();
    super.dispose();
  }

  Future<void> _loadSources() async {
    try {
      final settings = context.read<SettingsProvider>();
      final invoices = await DbHelper.instance.getAllInvoices();
      final expenses = await DbHelper.instance.getExpenses();
      final profiles = await StoreProfileService.loadProfiles();
      final profile = StoreProfileService.activeProfile(profiles);
      final timeZoneId = _isEditing
          ? widget.existing!.timeZoneId
          : profile?.timeZoneId ?? StoreTimeZone.systemId;
      final defaultCurrency = settings.defaultCurrency.trim().isEmpty
          ? profile?.currency ?? CurrencyCatalog.defaultCurrency.symbol
          : settings.defaultCurrency;
      final fallbackStoreName = profile?.isDefault == true
          ? settings.org.name.trim()
          : '';
      if (!mounted) return;
      setState(() {
        _invoices = invoices;
        _sourceExpenses = expenses;
        _defaultCurrencyForSources = defaultCurrency;
        _timeZoneId = timeZoneId;
        if (!_isEditing) _reportDate = StoreTimeZone.today(timeZoneId);
        _storeName =
            widget.existing?.storeName ??
            (fallbackStoreName.isNotEmpty
                ? fallbackStoreName
                : profile?.name ?? settings.org.name);
        if (!_isEditing) {
          final profileCurrency = profile?.currency.trim() ?? '';
          final preferred = settings.defaultCurrency.trim().isEmpty
              ? profileCurrency
              : settings.defaultCurrency;
          _currency = _currencySymbol(preferred);
          _currencyDecimals = currencyDecimalsFor(_currency);
          _yesterdayController.text = _inputAmount(0, _currencyDecimals);
          _todayController.text = _inputAmount(0, _currencyDecimals);
        }
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _sourceLoadError =
            'تعذر قراءة السجلات المصدرية؛ يمكنك إدخال القيم يدوياً.';
        _loading = false;
      });
    }
  }

  String _currencySymbol(String value) =>
      CurrencyCatalog.find(value)?.symbol ?? value.trim();

  String _dateIso(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  String _dateText(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';

  String _inputAmount(int minor, int decimals) =>
      formatMinorAmount(minor, decimals).replaceAll(',', '');

  String _formatMoney(int minor) =>
      '${formatMinorAmount(minor, _currencyDecimals)} $_currency';

  String get _timezoneLabel =>
      StoreTimeZone.reportLabel(_timeZoneId, _reportDate);

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  double? _parseAmount(String text) {
    var normalized = text.trim();
    const arabicDigits = '٠١٢٣٤٥٦٧٨٩';
    for (var i = 0; i < arabicDigits.length; i++) {
      normalized = normalized.replaceAll(arabicDigits[i], '$i');
    }
    const persianDigits = '۰۱۲۳۴۵۶۷۸۹';
    for (var i = 0; i < persianDigits.length; i++) {
      normalized = normalized.replaceAll(persianDigits[i], '$i');
    }
    normalized = normalized
        .replaceAll('٫', '.')
        .replaceAll('٬', '')
        .replaceAll(',', '')
        .replaceAll(' ', '');
    final amount = double.tryParse(normalized);
    if (amount == null || !amount.isFinite || amount < 0) return null;
    return amount;
  }

  int? _readMinor(TextEditingController controller) {
    final amount = _parseAmount(controller.text);
    if (amount == null) return null;
    try {
      return amountToMinor(amount, _currencyDecimals);
    } on ArgumentError {
      return null;
    }
  }

  int get _yesterdayMinor => _yesterdaySales.isManual
      ? (_readMinor(_yesterdayController) ?? 0)
      : _yesterdaySales.amountMinor;

  int get _todayMinor => _todaySales.isManual
      ? (_readMinor(_todayController) ?? 0)
      : _todaySales.amountMinor;

  int get _salesTotal => _yesterdayMinor + _todayMinor;
  int get _expensesTotal =>
      _expenses.fold(0, (sum, item) => sum + item.amountMinor);
  int get _remaining => _salesTotal - _expensesTotal;

  Future<void> _changeDate() async {
    if (_isEditing) return;
    final selected = await showDatePicker(
      context: context,
      initialDate: _reportDate,
      firstDate: DateTime(2000),
      lastDate: StoreTimeZone.today(_timeZoneId).add(const Duration(days: 366)),
      helpText: 'اختر تاريخ التقرير',
    );
    if (selected == null || !mounted || _sameDay(selected, _reportDate)) return;
    await _changeScope(date: selected);
  }

  Future<void> _changeCurrency(String value) async {
    if (_isEditing || value == _currency) return;
    await _changeScope(currency: value);
  }

  Future<void> _changeScope({DateTime? date, String? currency}) async {
    final hasEnteredData =
        _yesterdayMinor != 0 ||
        _todayMinor != 0 ||
        _expenses.isNotEmpty ||
        _yesterdaySales.sources.isNotEmpty ||
        _todaySales.sources.isNotEmpty;
    if (hasEnteredData) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('بدء نطاق تقرير جديد؟'),
          content: const Text(
            'تغيير التاريخ أو العملة سيعيد حقول هذا السند إلى الصفر ويحذف بنوده المستوردة من المسودة فقط. لن تتغير سجلات المتجر.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('متابعة'),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
    }
    setState(() {
      if (date != null) _reportDate = DateTime(date.year, date.month, date.day);
      if (currency != null) {
        _currency = currency;
        _currencyDecimals = currencyDecimalsFor(currency);
      }
      _yesterdaySales = DailyReportSalesSnapshot.manual(0);
      _todaySales = DailyReportSalesSnapshot.manual(0);
      _expenses.clear();
      _yesterdayController.text = _inputAmount(0, _currencyDecimals);
      _todayController.text = _inputAmount(0, _currencyDecimals);
    });
  }

  List<InvoiceDoc> _salesCandidates(DateTime date) =>
      DailyReportSourceSelector.salesInvoices(
        invoices: _invoices,
        date: date,
        currency: _currency,
        defaultCurrency: _defaultCurrencyForSources,
        timeZoneId: _timeZoneId,
      );

  int _invoiceMinor(InvoiceDoc invoice) =>
      amountToMinor(invoice.grandTotal, _currencyDecimals);

  Future<void> _selectSalesRecords({required bool yesterday}) async {
    final targetDate = yesterday
        ? DateTime(_reportDate.year, _reportDate.month, _reportDate.day - 1)
        : _reportDate;
    final candidates = _salesCandidates(targetDate);
    if (candidates.isEmpty) {
      _showMessage('لا توجد فواتير نهائية بهذه العملة في هذا التاريخ.');
      return;
    }
    final current = yesterday ? _yesterdaySales : _todaySales;
    final selectedIds = <int>{
      if (!current.isManual)
        for (final source in current.sources)
          if (source.sourceId != null) source.sourceId!,
    };
    final chosen = await showDialog<Set<int>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('فواتير ${yesterday ? 'الأمس' : 'اليوم'}'),
          content: SizedBox(
            width: 560,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 440),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final invoice in candidates)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: selectedIds.contains(invoice.id),
                      onChanged: (checked) {
                        setDialogState(() {
                          if (checked == true) {
                            selectedIds.add(invoice.id!);
                          } else {
                            selectedIds.remove(invoice.id);
                          }
                        });
                      },
                      title: Text(invoice.docNumber),
                      subtitle: Text(
                        '${invoice.clientName.trim().isEmpty ? 'بدون اسم عميل' : invoice.clientName} • ${_dateText(StoreTimeZone.dateForIso(invoice.dateIso, _timeZoneId))}',
                      ),
                      secondary: Text(_formatMoney(_invoiceMinor(invoice))),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, {...selectedIds}),
              child: Text('إضافة المحدد (${selectedIds.length})'),
            ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    final sources = <DailyReportSource>[
      for (final invoice in candidates)
        if (chosen.contains(invoice.id))
          DailyReportSource(
            localKey: 'invoice:${invoice.id}',
            kind: 'invoice',
            sourceId: invoice.id,
            reference: invoice.docNumber,
            dateIso: invoice.dateIso,
            description: invoice.docNumber,
            sourceDescription: invoice.docNumber,
            amountMinor: _invoiceMinor(invoice),
            sourceAmountMinor: _invoiceMinor(invoice),
          ),
    ];
    final snapshot = DailyReportSalesSnapshot.fromRecords(sources);
    setState(() {
      if (yesterday) {
        _yesterdaySales = snapshot;
        _yesterdayController.text = _inputAmount(
          snapshot.amountMinor,
          _currencyDecimals,
        );
      } else {
        _todaySales = snapshot;
        _todayController.text = _inputAmount(
          snapshot.amountMinor,
          _currencyDecimals,
        );
      }
    });
  }

  void _setSalesMode({required bool yesterday, required DailySalesMode mode}) {
    final current = yesterday ? _yesterdaySales : _todaySales;
    if (current.mode == mode) return;
    final updated = mode == DailySalesMode.manual
        ? DailyReportSalesSnapshot.manual(current.amountMinor)
        : DailyReportSalesSnapshot.fromRecords(const []);
    setState(() {
      if (yesterday) {
        _yesterdaySales = updated;
        _yesterdayController.text = _inputAmount(
          updated.amountMinor,
          _currencyDecimals,
        );
      } else {
        _todaySales = updated;
        _todayController.text = _inputAmount(
          updated.amountMinor,
          _currencyDecimals,
        );
      }
    });
  }

  Future<void> _importExpenses() async {
    final candidates = DailyReportSourceSelector.expenses(
      expenses: _sourceExpenses,
      date: _reportDate,
      currency: _currency,
      defaultCurrency: _defaultCurrencyForSources,
      timeZoneId: _timeZoneId,
    );
    final currentIds = {
      for (final item in _expenses)
        if (item.kind == 'expense' && item.sourceId != null) item.sourceId!,
    };
    final additions = <DailyReportSource>[];
    for (final expense in candidates) {
      if (currentIds.contains(expense.id)) continue;
      final minor = amountToMinor(expense.amount, _currencyDecimals);
      additions.add(
        DailyReportSource(
          localKey: 'expense:${expense.id}',
          kind: 'expense',
          sourceId: expense.id,
          reference: 'مصروف ${expense.id}',
          dateIso: expense.dateIso,
          description: expense.title,
          sourceDescription: expense.title,
          amountMinor: minor,
          sourceAmountMinor: minor,
        ),
      );
    }
    if (additions.isEmpty) {
      _showMessage(
        candidates.isEmpty
            ? 'لا توجد مصروفات بهذه العملة في تاريخ التقرير.'
            : 'سبق استيراد كل المصروفات المطابقة إلى هذا السند.',
      );
      return;
    }
    setState(() => _expenses.addAll(additions));
    _showMessage('أُضيف ${additions.length} مصروفاً إلى السند فقط.');
  }

  Future<DailyReportSource?> _expenseDialog({
    DailyReportSource? existing,
  }) async {
    final descriptionController = TextEditingController(
      text: existing?.description ?? '',
    );
    final amountController = TextEditingController(
      text: existing == null
          ? ''
          : _inputAmount(existing.amountMinor, _currencyDecimals),
    );
    String? error;
    final result = await showDialog<DailyReportSource>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(
            existing == null ? 'إضافة مصروف للسند' : 'تعديل بند السند',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: descriptionController,
                autofocus: true,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'وصف المصروف',
                  prefixIcon: Icon(Icons.description_outlined),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: amountController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩۰-۹.,٫٬]')),
                ],
                decoration: InputDecoration(
                  labelText: 'المبلغ',
                  suffixText: _currency,
                  prefixIcon: const Icon(Icons.payments_outlined),
                ),
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                final description = descriptionController.text.trim();
                final amount = _parseAmount(amountController.text);
                if (description.isEmpty || amount == null || amount <= 0) {
                  setDialogState(
                    () => error = 'أدخل وصفاً ومبلغاً موجباً صالحاً.',
                  );
                  return;
                }
                final minor = amountToMinor(amount, _currencyDecimals);
                final item = existing == null
                    ? DailyReportSource(
                        localKey:
                            'manual:${DateTime.now().microsecondsSinceEpoch}',
                        kind: 'manual',
                        description: description,
                        sourceDescription: '',
                        amountMinor: minor,
                        sourceAmountMinor: minor,
                      )
                    : existing.copyWith(
                        description: description,
                        amountMinor: minor,
                      );
                Navigator.pop(dialogContext, item);
              },
              child: const Text('حفظ البند'),
            ),
          ],
        ),
      ),
    );
    descriptionController.dispose();
    amountController.dispose();
    return result;
  }

  Future<void> _addExpense() async {
    final item = await _expenseDialog();
    if (item == null || !mounted) return;
    setState(() => _expenses.add(item));
  }

  Future<void> _editExpense(int index) async {
    final item = await _expenseDialog(existing: _expenses[index]);
    if (item == null || !mounted) return;
    setState(() => _expenses[index] = item);
  }

  Future<void> _preview() async {
    try {
      final report = _buildReport();
      report.validate();
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ReportsPdfScreen.daily(report: report),
        ),
      );
    } on ArgumentError catch (error) {
      _showMessage(error.message.toString());
    }
  }

  DailyReport _buildReport() {
    final yesterday = _yesterdaySales.isManual
        ? DailyReportSalesSnapshot.manual(_readMinor(_yesterdayController) ?? 0)
        : _yesterdaySales;
    final today = _todaySales.isManual
        ? DailyReportSalesSnapshot.manual(_readMinor(_todayController) ?? 0)
        : _todaySales;
    final offset =
        widget.existing?.timezoneOffsetMinutes ??
        StoreTimeZone.offsetMinutes(_timeZoneId, _reportDate);
    return DailyReport(
      id: widget.existing?.id,
      storeId: DbHelper.activeStoreId,
      storeName: _storeName,
      reportDateIso: _dateIso(_reportDate),
      currency: _currency,
      currencyDecimals: _currencyDecimals,
      timezoneOffsetMinutes: offset,
      timezoneLabel: widget.existing?.timezoneLabel ?? _timezoneLabel,
      timeZoneId: _timeZoneId,
      yesterdaySales: yesterday,
      todaySales: today,
      expenses: List<DailyReportSource>.unmodifiable(_expenses),
      createdAtIso: widget.existing?.createdAtIso ?? '',
      updatedAtIso: widget.existing?.updatedAtIso ?? '',
    );
  }

  Future<void> _save() async {
    final invalidSales =
        (_yesterdaySales.isManual &&
            _readMinor(_yesterdayController) == null) ||
        (_todaySales.isManual && _readMinor(_todayController) == null);
    if (invalidSales) {
      _showMessage('تحقق من إدخال مبالغ المبيعات بصيغة صحيحة وغير سالبة.');
      return;
    }
    setState(() => _saving = true);
    try {
      final report = _buildReport();
      report.validate();
      final id = await DbHelper.instance.saveDailyReport(report);
      if (!mounted) return;
      final saved = await DbHelper.instance.getDailyReport(id);
      if (!mounted) return;
      if (saved == null) throw StateError('تعذر إعادة قراءة السند المحفوظ');
      Navigator.of(context).pop(true);
    } on StateError catch (error) {
      _showMessage(error.message.toString());
    } on ArgumentError catch (error) {
      _showMessage(error.message.toString());
    } catch (_) {
      _showMessage('تعذر حفظ السند؛ تحقق من البيانات وحاول مجدداً.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Widget _salesSection({required bool yesterday}) {
    final snapshot = yesterday ? _yesterdaySales : _todaySales;
    final controller = yesterday ? _yesterdayController : _todayController;
    final targetDate = yesterday
        ? DateTime(_reportDate.year, _reportDate.month, _reportDate.day - 1)
        : _reportDate;
    final label = yesterday ? 'مبيعات الأمس' : 'مبيعات اليوم';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '$label • ${_dateText(targetDate)}',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  _formatMoney(
                    snapshot.isManual
                        ? (yesterday ? _yesterdayMinor : _todayMinor)
                        : snapshot.amountMinor,
                  ),
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SegmentedButton<DailySalesMode>(
              segments: const [
                ButtonSegment(
                  value: DailySalesMode.records,
                  label: Text('من السجلات'),
                  icon: Icon(Icons.receipt_long_outlined),
                ),
                ButtonSegment(
                  value: DailySalesMode.manual,
                  label: Text('إدخال يدوي'),
                  icon: Icon(Icons.edit_note_rounded),
                ),
              ],
              selected: {snapshot.mode},
              showSelectedIcon: false,
              onSelectionChanged: (selection) =>
                  _setSalesMode(yesterday: yesterday, mode: selection.first),
            ),
            const SizedBox(height: 10),
            if (snapshot.isManual)
              TextField(
                controller: controller,
                onChanged: (_) => setState(() {}),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩۰-۹.,٫٬]')),
                ],
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  labelText: 'مبلغ $label',
                  suffixText: _currency,
                  prefixIcon: const Icon(Icons.payments_outlined),
                  helperText: 'قيمة للسند فقط؛ لن تُنشئ فاتورة أو قيداً.',
                ),
              )
            else ...[
              Text(
                snapshot.sourceSummary,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _loading
                      ? null
                      : () => _selectSalesRecords(yesterday: yesterday),
                  icon: const Icon(Icons.checklist_rounded),
                  label: const Text('اختيار فواتير هذا التاريخ'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildExpenseRow(int index) {
    final item = _expenses[index];
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: const EdgeInsetsDirectional.only(start: 12, end: 4),
      title: Text(item.description),
      subtitle: Text(item.sourceLabel),
      leading: CircleAvatar(
        backgroundColor: scheme.secondaryContainer,
        foregroundColor: scheme.onSecondaryContainer,
        child: const Icon(Icons.payments_outlined, size: 19),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _formatMoney(item.amountMinor),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          IconButton(
            tooltip: 'تعديل البند في السند',
            onPressed: () => _editExpense(index),
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            tooltip: 'إزالة البند من السند',
            onPressed: () => setState(() => _expenses.removeAt(index)),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }

  Widget _summaryCard() {
    final scheme = Theme.of(context).colorScheme;
    final isDeficit = _remaining < 0;
    return Card(
      color: const Color(0xFFE4FFF3),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            _TotalRow(
              label: 'إجمالي المبيعات',
              value: _formatMoney(_salesTotal),
            ),
            const SizedBox(height: 8),
            _TotalRow(
              label: 'إجمالي المصروفات',
              value: _formatMoney(_expensesTotal),
            ),
            const Divider(height: 20),
            _TotalRow(
              label: isDeficit ? 'العجز' : 'المتبقي',
              value: _formatMoney(_remaining),
              emphasized: true,
              valueColor: isDeficit ? scheme.error : scheme.primary,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'تعديل سند التقرير اليومي' : 'سند تقرير يومي'),
      ),
      body: _loading && _invoices.isEmpty && _sourceLoadError == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              children: [
                if (_sourceLoadError != null) ...[
                  Card(
                    color: scheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        _sourceLoadError!,
                        style: TextStyle(color: scheme.onErrorContainer),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _storeName.isEmpty ? 'المتجر النشط' : _storeName,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                onTap: _isEditing ? null : _changeDate,
                                borderRadius: BorderRadius.circular(12),
                                child: InputDecorator(
                                  decoration: const InputDecoration(
                                    labelText: 'تاريخ التقرير',
                                    prefixIcon: Icon(
                                      Icons.calendar_today_rounded,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(_dateText(_reportDate)),
                                      ),
                                      if (!_isEditing)
                                        const Icon(Icons.expand_more_rounded),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _isEditing
                                  ? InputDecorator(
                                      decoration: const InputDecoration(
                                        labelText: 'العملة',
                                        prefixIcon: Icon(
                                          Icons.currency_exchange_rounded,
                                        ),
                                      ),
                                      child: Text(_currency),
                                    )
                                  : CurrencyField(
                                      value: _currency,
                                      onChanged: _changeCurrency,
                                    ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'تُحسب حدود اليوم بالتوقيت المحلي للجهاز. $_timezoneLabel',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                _salesSection(yesterday: true),
                const SizedBox(height: 10),
                _salesSection(yesterday: false),
                const SizedBox(height: 14),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'مصروفات يوم التقرير',
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                            IconButton.filledTonal(
                              tooltip: 'استيراد مصروفات السجل',
                              onPressed: _loading ? null : _importExpenses,
                              icon: const Icon(Icons.download_rounded),
                            ),
                            const SizedBox(width: 6),
                            IconButton.filled(
                              tooltip: 'إضافة بند يدوي للسند',
                              onPressed: _addExpense,
                              icon: const Icon(Icons.add_rounded),
                            ),
                          ],
                        ),
                        Text(
                          'الاستيراد أو التعديل هنا لا يغيّر سجل المصروفات الأصلي.',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 8),
                        if (_expenses.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 14),
                            child: Center(
                              child: Text('لا توجد بنود مصروفات في السند.'),
                            ),
                          )
                        else
                          for (var i = 0; i < _expenses.length; i++) ...[
                            if (i > 0) const Divider(height: 1),
                            _buildExpenseRow(i),
                          ],
                        const Divider(height: 20),
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: Text(
                            'الإجمالي: ${_formatMoney(_expensesTotal)}',
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                _summaryCard(),
              ],
            ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _saving ? null : _preview,
                icon: const Icon(Icons.visibility_outlined),
                label: const Text('معاينة PDF'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_rounded),
                label: Text(_saving ? 'جارٍ الحفظ' : 'حفظ السند'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TotalRow extends StatelessWidget {
  const _TotalRow({
    required this.label,
    required this.value,
    this.emphasized = false,
    this.valueColor,
  });

  final String label;
  final String value;
  final bool emphasized;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final style = emphasized
        ? Theme.of(context).textTheme.titleMedium
        : Theme.of(context).textTheme.bodyMedium;
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: style?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        Text(
          value,
          textDirection: TextDirection.ltr,
          style: style?.copyWith(
            color: valueColor,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}
