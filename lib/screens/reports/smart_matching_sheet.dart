part of '../reports_screen.dart';

// ورقة المطابقة الذكية للدفعة الواردة (v0.3.8): فئة الورقة
// وحالتها الخاصة.

/// ورقة المطابقة الذكية للدفعة الواردة (v0.3.8): إدخال المبلغ
/// والعملة والتاريخ والملاحظة، ثم عرض الاقتراحات المرتبة بأسبابها
/// العربية وتحذيرات المحرك — الاختيار يفتح المحرر عبر النقطة
/// المركزية، لا حفظ صامت أبداً.
class _SmartMatchingSheet extends StatefulWidget {
  const _SmartMatchingSheet();

  @override
  State<_SmartMatchingSheet> createState() => _SmartMatchingSheetState();
}

class _SmartMatchingSheetState extends State<_SmartMatchingSheet> {
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  late String _currency;
  MatchSide _side = MatchSide.sales;
  DateTime _date = DateTime.now();
  PaymentMatchingReport? _report;
  PaymentAllocationPlan? _allocation;
  String? _inputError;

  @override
  void initState() {
    super.initState();
    _currency = context.read<SettingsProvider>().defaultCurrency;
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  /// العملات المتاحة من المستندات المفتوحة بجهة المطابقة الحالية
  /// + العملة الافتراضية دائماً.
  List<String> _currencyOptions() {
    final set = <String>{_currency};
    if (_side == MatchSide.purchases) {
      for (final p in context.read<InventoryProvider>().purchases) {
        final c = p.currency.trim();
        if (c.isNotEmpty) set.add(c);
      }
    } else {
      for (final d in context.read<InvoicesProvider>().allInvoices) {
        final c = d.currency.trim();
        if (c.isNotEmpty) set.add(c);
      }
    }
    return set.toList();
  }

  /// المرشحون حسب جهة المطابقة:
  /// - مبيعات: الفواتير وإشعارات المدين غير المسددة — الجرد وعروض
  ///   الأسعار لا تحمل دفعات.
  /// - مشتريات: مستندات المشتريات غير المسددة (المتبقي = الإجمالي
  ///   − المدفوع، محسوباً في النموذج الأم نفسه) — اسم المورد هو
  ///   الطرف، ورقم المستند PUR-XXXX.
  List<OpenDocCandidate> _candidates() {
    if (_side == MatchSide.purchases) {
      final purchases = context.read<InventoryProvider>().purchases;
      return [
        for (final p in purchases)
          if (p.remaining > 0)
            OpenDocCandidate(
              id: p.id,
              docNumber: p.docNumber.isEmpty ? 'مشتريات #${p.id}' : p.docNumber,
              docTypeLabel: 'فاتورة مشتريات',
              clientName: p.supplierName,
              currency: p.currency,
              remaining: p.remaining,
              dateIso: p.dateIso,
              refNumber: p.refNumber,
            ),
      ];
    }
    final docs = context.read<InvoicesProvider>().allInvoices;
    return [
      for (final d in docs)
        if (d.docType == DocType.invoice || d.docType == DocType.debitNote)
          if (d.remaining > 0)
            OpenDocCandidate(
              id: d.id,
              docNumber: d.docNumber,
              docTypeLabel: d.docType.label,
              clientName: d.clientName,
              currency: d.currency,
              remaining: d.remaining,
              dateIso: d.dateIso,
              refNumber: d.refNumber,
            ),
    ];
  }

  void _run() {
    final amount = double.tryParse(_amountCtrl.text.trim().replaceAll(',', ''));
    setState(() {
      _inputError = null;
      _report = null;
      _allocation = null;
    });
    if (amount == null || amount <= 0) {
      setState(() => _inputError = 'أدخل مبلغ الدفعة بأرقام صحيحة موجبة.');
      return;
    }
    final probe = IncomingPaymentProbe(
      amount: amount,
      currency: _currency.trim(),
      dateIso: _date.toIso8601String(),
      note: _noteCtrl.text.trim(),
    );
    final candidates = _candidates();
    setState(() {
      _report = PaymentMatchingEngine.match(probe, candidates, side: _side);
      // خطة التوزيع للمبلغ الذي يتجاوز أكبر متبقي — نفس المرشحين
      // ونفس مدخل الدفعة، لا مسار إدخال ثانٍ.
      _allocation = PaymentAllocationEngine.allocate(probe, candidates);
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _date = picked);
  }

  String _fmtDate(String iso) {
    final s = iso.trim();
    return s.length >= 10 ? s.substring(0, 10) : s;
  }

  String _curSuffix(String currency) {
    final c = currency.trim();
    return c.isEmpty ? '' : ' $c';
  }

  /// فتح المستند المختار في محرره الأم: فاتورة بإعادة غلاف خفيف
  /// بالمعرف فقط وopenEditor يجلبها من قاعدة البيانات نفسها،
  /// ومشتريات بمستند المشتريات الكامل من المزود نفسه — المسار الأم
  /// الوحيد في الحالتين، بلا مسار حفظ ثانٍ.
  void _openSuggestion(PaymentMatchSuggestion s) {
    if (_side == MatchSide.purchases) {
      final purchases = context.read<InventoryProvider>().purchases;
      PurchaseDoc? target;
      for (final p in purchases) {
        if (p.id == s.doc.id) {
          target = p;
          break;
        }
      }
      if (target == null) return; // غياب مفاجئ — لا فتح بلا مستند أم.
      Navigator.of(context).pop(SmartMatchTarget.purchase(target));
      return;
    }
    final shell = InvoiceDoc(
      id: s.doc.id,
      docNumber: s.doc.docNumber,
      docType: DocType.invoice,
      dateIso: s.doc.dateIso,
      clientName: s.doc.clientName,
      currency: s.doc.currency,
    );
    Navigator.of(context).pop(SmartMatchTarget.invoice(shell));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final report = _report;
    final allocation = _allocation;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 12,
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _side == MatchSide.purchases
                    ? 'مطابقة ذكية لدفعة دُفعت لمورد'
                    : 'مطابقة ذكية لدفعة واردة من عميل',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'الاقتراح عرض فقط — التسجيل الفعلي من محرر المستند نفسه.',
                style: TextStyle(
                  fontSize: 10.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
              SegmentedButton<MatchSide>(
                segments: const [
                  ButtonSegment(
                    value: MatchSide.sales,
                    icon: Icon(Icons.receipt_long_rounded, size: 16),
                    label: Text('مبيعات'),
                  ),
                  ButtonSegment(
                    value: MatchSide.purchases,
                    icon: Icon(Icons.local_shipping_rounded, size: 16),
                    label: Text('مشتريات'),
                  ),
                ],
                selected: {_side},
                onSelectionChanged: (sel) {
                  if (sel.isNotEmpty && sel.first != _side) {
                    setState(() {
                      _side = sel.first;
                      _report = null;
                      _allocation = null;
                      _inputError = null;
                    });
                  }
                },
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _amountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'مبلغ الدفعة',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<String>(
                      initialValue: _currency,
                      isDense: true,
                      decoration: const InputDecoration(
                        labelText: 'العملة',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final c in _currencyOptions())
                          DropdownMenuItem(value: c, child: Text(c)),
                      ],
                      onChanged: (v) {
                        if (v != null && v.trim().isNotEmpty) {
                          setState(() => _currency = v);
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(Icons.event_rounded, size: 16, color: scheme.primary),
                  const SizedBox(width: 6),
                  Text(
                    'تاريخ الدفعة: ${_fmtDate(_date.toIso8601String())}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  const Spacer(),
                  TextButton(onPressed: _pickDate, child: const Text('تغيير')),
                ],
              ),
              TextField(
                controller: _noteCtrl,
                decoration: InputDecoration(
                  labelText: _side == MatchSide.purchases
                      ? 'الملاحظة (اختياري — اسم المورد أو رقم مستند المشتريات)'
                      : 'الملاحظة (اختياري — اسم العميل أو رقم الفاتورة)',
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              if (_inputError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _inputError!,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: scheme.error,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _run,
                  icon: const Icon(Icons.search_rounded, size: 18),
                  label: const Text('ابحث عن مستندات مطابقة'),
                ),
              ),
              if (report != null) ...[
                const Divider(height: 22),
                Text(
                  report.suggestions.isEmpty
                      ? 'لا اقتراحات — راجع التحذيرات:'
                      : 'المستندات المرشحة (بترتيب الثقة) — المستندات '
                            'المفحوصة: ${report.scannedCount}:',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                for (final s in report.suggestions)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: InkWell(
                      onTap: () => _openSuggestion(s),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: scheme.primary.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${s.doc.docNumber} — ${s.doc.docTypeLabel}',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                Text(
                                  'الثقة ${(s.confidence * 100).round()}%',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: scheme.primary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${_side.partyLabel}: ${s.doc.clientName} • المتبقي: '
                              '${fmtMoney(s.doc.remaining)}'
                              '${_curSuffix(s.doc.currency)} • '
                              'تاريخ: ${_fmtDate(s.doc.dateIso)}',
                              style: TextStyle(
                                fontSize: 11,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 4),
                            for (final reason in s.reasons)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(
                                      Icons.check_circle_outline_rounded,
                                      size: 12,
                                      color: scheme.primary,
                                    ),
                                    const SizedBox(width: 5),
                                    Expanded(
                                      child: Text(
                                        reason,
                                        style: const TextStyle(fontSize: 10.5),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            const SizedBox(height: 5),
                            Text(
                              'اضغط لفتح المستند في المحرر وتسجيل الدفعة بنفسك',
                              style: TextStyle(
                                fontSize: 10,
                                color: scheme.onSurfaceVariant,
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (allocation != null && allocation.entries.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: scheme.tertiary.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: scheme.tertiary.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.call_split_rounded,
                              size: 15,
                              color: scheme.tertiary,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                allocation.isMultiDoc
                                    ? 'خطة توزيع الدفعة على '
                                          '${allocation.entries.length} مستندات '
                                          '(الأقدم أولاً):'
                                    : 'الدفعة تتجاوز متبقي المستند المفتوح '
                                          'الوحيد:',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        for (final entry in allocation.entries)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              entry.summaryLine,
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                        const SizedBox(height: 5),
                        Text(
                          'الخطة عرض فقط — سجّل كل جزء يدوياً من محرر كل '
                          'مستند، بترتيب الأقدم أولاً وفق اصطلاح توزيع '
                          'الدفعات.',
                          style: TextStyle(
                            fontSize: 10,
                            color: scheme.onSurfaceVariant,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (report.warnings.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  for (final w in report.warnings)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            size: 14,
                            color: scheme.tertiary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              w,
                              style: TextStyle(
                                fontSize: 11,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
