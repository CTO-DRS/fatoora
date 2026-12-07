import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../inventory/inventory_models.dart';
import '../services/inventory_provider.dart';
import '../services/settings_provider.dart';
import '../utils/formatters.dart';
import '../security/access_control.dart';
import '../security/access_gate.dart';

/// إنشاء/تعديل مشتريات: عدة أصناف بكمية وتكلفة، وتدخل المخزون تلقائياً.
class PurchaseEditScreen extends StatefulWidget {
  const PurchaseEditScreen({super.key, this.existing});

  final PurchaseDoc? existing;

  @override
  State<PurchaseEditScreen> createState() => _PurchaseEditScreenState();
}

class _LineCtrl {
  _LineCtrl({String name = '', String qty = '', String cost = ''})
    : name = TextEditingController(text: name),
      qty = TextEditingController(text: qty),
      cost = TextEditingController(text: cost);

  final TextEditingController name;
  final TextEditingController qty;
  final TextEditingController cost;

  void dispose() {
    name.dispose();
    qty.dispose();
    cost.dispose();
  }
}

class _PurchaseEditScreenState extends State<PurchaseEditScreen> {
  late final TextEditingController _supplier;
  late final TextEditingController _ref;
  late final TextEditingController _vat;
  late final TextEditingController _paid;
  late String _dateIso;

  /// دفع بنكي (المرحلة 1 — R12): يقيد المدفوع على البنك لا الصندوق.
  bool _isBank = false;
  final List<_LineCtrl> _lines = [];
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _supplier = TextEditingController(text: e?.supplierName ?? '');
    _ref = TextEditingController(text: e?.refNumber ?? '');
    _vat = TextEditingController(
      text: e == null || e.vatRate == 0 ? '' : fmtQty(e.vatRate),
    );
    _paid = TextEditingController(
      text: e == null || e.paidAmount == 0 ? '' : fmtQty(e.paidAmount),
    );
    _dateIso = e?.dateIso ?? todayIso();
    _isBank = e?.isBank ?? false;
    if (e != null) {
      for (final l in e.lines) {
        _lines.add(
          _LineCtrl(
            name: l.itemName,
            qty: fmtQty(l.quantity),
            cost: fmtQty(l.unitCost),
          ),
        );
      }
    }
    if (_lines.isEmpty) _lines.add(_LineCtrl());
  }

  @override
  void dispose() {
    _supplier.dispose();
    _ref.dispose();
    _vat.dispose();
    _paid.dispose();
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  void _toast(String m) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_dateIso) ?? now,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 2),
    );
    if (d != null) setState(() => _dateIso = d.toIso8601String());
  }

  Future<void> _save() async {
    final doc = PurchaseDoc(
      id: widget.existing?.id,
      supplierName: _supplier.text.trim(),
      dateIso: _dateIso,
      refNumber: _ref.text.trim(),
      currency: context.read<SettingsProvider>().defaultCurrency,
      vatRate: (parseFlexible(_vat.text) ?? 0).clamp(0, 100).toDouble(),
      paidAmount: parseFlexible(_paid.text) ?? 0,
      isBank: _isBank,
      lines: [
        for (final l in _lines)
          PurchaseLine(
            itemName: l.name.text.trim(),
            quantity: parseFlexible(l.qty.text) ?? 0,
            unitCost: parseFlexible(l.cost.text) ?? 0,
          ),
      ],
    );
    if (doc.supplierName.isEmpty) {
      _toast('أدخل اسم المورد');
      return;
    }
    if (doc.validLines.isEmpty) {
      _toast('أضف صنفاً واحداً على الأقل بكمية أكبر من صفر');
      return;
    }
    if (doc.paidAmount > doc.total + 0.005) {
      _toast('المدفوع أكبر من إجمالي المشتريات');
      return;
    }
    setState(() => _saving = true);
    final ok = await context.read<InventoryProvider>().savePurchase(doc);
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      Navigator.of(context).pop();
    } else {
      _toast('تعذر حفظ المشتريات');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermission.manageCatalog,
      title: 'المشتريات',
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.existing?.id == null ? 'شراء جديد' : 'تعديل المشتريات',
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            TextField(
              controller: _supplier,
              decoration: const InputDecoration(labelText: 'المورد'),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickDate,
                    icon: const Icon(Icons.event_rounded),
                    label: Text(fmtDate(_dateIso)),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _ref,
                    decoration: const InputDecoration(
                      labelText: 'رقم فاتورة المورد',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
              'الأصناف',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            for (var i = 0; i < _lines.length; i++)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Expanded(
                      flex: 4,
                      child: TextField(
                        controller: _lines[i].name,
                        decoration: const InputDecoration(labelText: 'الصنف'),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _lines[i].qty,
                        decoration: const InputDecoration(labelText: 'الكمية'),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _lines[i].cost,
                        decoration: const InputDecoration(labelText: 'التكلفة'),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: _lines.length == 1
                          ? null
                          : () => setState(() => _lines.removeAt(i).dispose()),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
            TextButton.icon(
              onPressed: () => setState(() => _lines.add(_LineCtrl())),
              icon: const Icon(Icons.add_rounded),
              label: const Text('إضافة صنف'),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _vat,
                    decoration: const InputDecoration(labelText: 'الضريبة %'),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _paid,
                    decoration: const InputDecoration(
                      labelText: 'المدفوع للمورد',
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                ),
              ],
            ),
            SwitchListTile(
              value: _isBank,
              onChanged: (v) => setState(() => _isBank = v),
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('دفع بنكي (تحويل/شيك)'),
              subtitle: const Text(
                'يقيَّد المدفوع على حساب البنك بدلاً من الصندوق',
                style: TextStyle(fontSize: 12),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'جارٍ الحفظ…' : 'حفظ'),
            ),
          ],
        ),
      ),
    );
  }
}
