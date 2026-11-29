import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../intelligence/models.dart';
import '../models/invoice.dart';
import '../services/editor_provider.dart';
import '../services/intelligence_provider.dart';
import '../services/invoices_provider.dart';
import '../utils/app_theme.dart';
import '../utils/formatters.dart';
import 'common.dart';
import 'currency_picker.dart';
import 'payment_sheet.dart';

/// بطاقة رأس المستند: رقم المستند، التاريخ، اسم العميل/المورد، العملة،
/// ملاحظات عامة، وقسم السداد (المدفوع والمتبقي) للفواتير.
class HeaderForm extends StatefulWidget {
  const HeaderForm({super.key, required this.editor});

  final EditorProvider editor;

  @override
  State<HeaderForm> createState() => _HeaderFormState();
}

class _HeaderFormState extends State<HeaderForm> {
  late final TextEditingController _number = TextEditingController(
    text: widget.editor.doc.docNumber,
  );
  late final TextEditingController _client = TextEditingController(
    text: widget.editor.doc.clientName,
  );
  late final TextEditingController _notes = TextEditingController(
    text: widget.editor.doc.notes,
  );
  late final TextEditingController _paid = TextEditingController(
    text: widget.editor.doc.paidAmount > 0
        ? plainNum(widget.editor.doc.paidAmount)
        : '',
  );
  late final TextEditingController _vat = TextEditingController(
    text: widget.editor.doc.vatRate > 0
        ? plainNum(widget.editor.doc.vatRate)
        : '',
  );
  late final TextEditingController _discount = TextEditingController(
    text: widget.editor.doc.discount > 0
        ? plainNum(widget.editor.doc.discount)
        : '',
  );

  /// اقتراحات ذكية للعميل أثناء الكتابة (مطابقة ضبابية بالتطبيع العربي).
  List<ClientSuggestion> _clientSuggestions = const [];

  @override
  void dispose() {
    _number.dispose();
    _client.dispose();
    _notes.dispose();
    _paid.dispose();
    _vat.dispose();
    _discount.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final doc = widget.editor.doc;
    final picked = await showDatePicker(
      context: context,
      initialDate: doc.date,
      firstDate: DateTime(2015),
      lastDate: DateTime(2100),
    );
    if (picked != null) widget.editor.setDate(picked);
  }

  /// اختيار عميل سابق من قائمة العملاء المستخدمين سابقاً.
  void _pickPreviousClient() {
    final suggestions = context.read<InvoicesProvider>().clientSuggestions;
    if (suggestions.isEmpty) return;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'اختيار عميل سابق',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
            ),
            for (final name in suggestions)
              ListTile(
                leading: Icon(
                  Icons.person_outline,
                  color: Theme.of(sheetCtx).colorScheme.primary,
                ),
                title: Text(name),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  _client.text = name;
                  widget.editor.setClientName(name);
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// تحديث اسم العميل مع جلب الاقتراحات الذكية الضبابية.
  void _onClientChanged(String v) {
    widget.editor.setClientName(v);
    final query = v.trim();
    if (query.length < 2) {
      if (_clientSuggestions.isNotEmpty) {
        setState(() => _clientSuggestions = const []);
      }
      return;
    }
    final suggestions = context.read<IntelligenceProvider>().suggestClients(
      query,
      limit: 3,
    )..removeWhere((s) => s.name.trim() == query);
    setState(() => _clientSuggestions = suggestions);
  }

  /// تطبيق اقتراح عميل على الحقل.
  void _applyClientSuggestion(ClientSuggestion s) {
    _client.text = s.name;
    widget.editor.setClientName(s.name);
    setState(() => _clientSuggestions = const []);
  }

  @override
  Widget build(BuildContext context) {
    final editor = widget.editor;
    final scheme = Theme.of(context).colorScheme;
    final doc = editor.doc;
    final showPayment = doc.docType == DocType.invoice;
    final hasSuggestions = context
        .watch<InvoicesProvider>()
        .clientSuggestions
        .isNotEmpty;
    return Card(
      elevation: 0,
      color: scheme.surface,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionTitle(title: 'بيانات المستند'),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: TextField(
                    controller: _number,
                    onChanged: editor.setDocNumber,
                    decoration: AppTheme.fieldOf(context, 'رقم المستند'),
                    textInputAction: TextInputAction.next,
                  ),
                ),
                const SizedBox(width: 10),
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _pickDate,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 13,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.calendar_today,
                          size: 18,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          fmtDate(doc.dateIso),
                          style: const TextStyle(fontSize: 13.5),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _client,
                    onChanged: _onClientChanged,
                    decoration: AppTheme.fieldOf(context, 'اسم العميل / المورد')
                        .copyWith(
                          suffixIcon: hasSuggestions
                              ? IconButton(
                                  icon: const Icon(Icons.history, size: 19),
                                  tooltip: 'اختيار عميل سابق',
                                  onPressed: _pickPreviousClient,
                                )
                              : null,
                        ),
                    textInputAction: TextInputAction.next,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 1,
                  child: CurrencyField(
                    value: doc.currency,
                    onChanged: editor.setCurrency,
                  ),
                ),
              ],
            ),
            // الاقتراحات الذكية للعميل (ضبابية وتدعم الأخطاء الإملائية).
            if (_clientSuggestions.isNotEmpty) ...[
              const SizedBox(height: 6),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final s in _clientSuggestions)
                      ActionChip(
                        avatar: const Icon(
                          Icons.person_search_rounded,
                          size: 13,
                        ),
                        label: Text(
                          '${s.name} (${s.docsCount})',
                          style: const TextStyle(fontSize: 11),
                        ),
                        tooltip: s.hint,
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _applyClientSuggestion(s),
                      ),
                    ActionChip(
                      avatar: const Icon(Icons.close, size: 13),
                      label: const Text(
                        'إخفاء',
                        style: TextStyle(fontSize: 11),
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: () =>
                          setState(() => _clientSuggestions = const []),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: _notes,
              onChanged: editor.setNotes,
              maxLines: 3,
              minLines: 1,
              decoration: AppTheme.fieldOf(
                context,
                'ملاحظات عامة',
                hint: 'اختياري',
              ),
            ),
            // الخصم لكل الأنواع، والضريبة للفواتير فقط.
            if (doc.docType != DocType.inventory || doc.discount > 0) ...[
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _discount,
                      onChanged: (v) => editor.setDiscount(parseFlexible(v)),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(_numChars),
                      ],
                      decoration: AppTheme.fieldOf(
                        context,
                        'الخصم (مبلغ)',
                        hint: '0',
                      ),
                      textInputAction: doc.docType == DocType.invoice
                          ? TextInputAction.next
                          : TextInputAction.done,
                    ),
                  ),
                  if (doc.docType == DocType.invoice) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _vat,
                        onChanged: (v) => editor.setVatRate(parseFlexible(v)),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(_numChars),
                        ],
                        decoration: AppTheme.fieldOf(
                          context,
                          'الضريبة %',
                          hint: 'مثال: 15',
                        ),
                        textInputAction: TextInputAction.next,
                      ),
                    ),
                    ActionChip(
                      label: const Text('15%'),
                      tooltip: 'ضريبة القيمة المضافة 15%',
                      onPressed: () {
                        _vat.text = '15';
                        editor.setVatRate(15);
                      },
                    ),
                  ],
                ],
              ),
            ],
            if (showPayment) ...[
              const SizedBox(height: 12),
              const SectionTitle(title: 'السداد'),
              const SizedBox(height: 8),
              // مع دفعات مسجلة: ملخص + زر إدارة الدفعات.
              if (doc.payments.isNotEmpty) ...[
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'مدفوع عبر ${doc.payments.length} دفعة: '
                            '${fmtMoney(doc.paidAmount)}${doc.currencySuffix}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: statusColor(PaymentStatus.paid),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'المتبقي: ${fmtMoney(doc.remaining)}${doc.currencySuffix}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: doc.remaining > 0
                                  ? statusColor(PaymentStatus.unpaid)
                                  : statusColor(PaymentStatus.paid),
                            ),
                          ),
                        ],
                      ),
                    ),
                    StatusBadge(status: doc.paymentStatus, compact: true),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => PaymentsSheet.show(context, widget.editor),
                    icon: const Icon(Icons.payments_rounded, size: 18),
                    label: const Text('إدارة الدفعات'),
                  ),
                ),
              ] else ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _paid,
                        onChanged: (v) =>
                            editor.setPaidAmount(parseFlexible(v)),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(_numChars),
                        ],
                        decoration: AppTheme.fieldOf(
                          context,
                          'المبلغ المدفوع',
                          hint: 'اتركه فارغاً إذا لم يُسدد',
                        ),
                        textInputAction: TextInputAction.done,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        TotalPill(
                          label: 'المتبقي',
                          value:
                              '${fmtMoney(doc.remaining)}${doc.currencySuffix}',
                        ),
                        const SizedBox(height: 6),
                        StatusBadge(status: doc.paymentStatus, compact: true),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ActionChip(
                      avatar: Icon(
                        Icons.done_all,
                        size: 16,
                        color: scheme.primary,
                      ),
                      label: const Text('سداد كامل'),
                      tooltip: 'تعبئة المدفوع بكامل الإجمالي النهائي',
                      onPressed: () {
                        _paid.text = plainNum(doc.grandTotal);
                        editor.setPaidAmount(doc.grandTotal);
                      },
                    ),
                    ActionChip(
                      avatar: Icon(
                        Icons.payments_rounded,
                        size: 16,
                        color: scheme.primary,
                      ),
                      label: const Text('دفعات متعددة'),
                      tooltip: 'تسجيل دفعات بتاريخ وطريقة سداد',
                      onPressed: () =>
                          PaymentsSheet.show(context, widget.editor),
                    ),
                  ],
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// الأحرف المسموح بها في حقول الأرقام (لاتينية وعربية وعلامات عشرية).
final RegExp _numChars = RegExp(r'[0-9\u0660-\u0669\u06F0-\u06F9.,]');
