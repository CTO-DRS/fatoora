/// ورقة حساب الدرزن — تسعير سطر فاتورة بسعرين: للحبة وللدرزن.
///
/// تعرض سعر الحبة وسعر الدرزن، وتتيح إدخال عدد الدرازن + الحبات الإضافية
/// (أو إجمالي الحبات فيُقسّم تلقائياً)، ثم تعرض الإجمالي ونسبة التوفير.
/// عند التطبيق تضبط السطر: سعر الفردي = سعر الدرزن، الوحدة = "درزن"،
/// الكمية = عدد الدرازن (أو خيار "تطبيق كحبات" لإدخال إجمالي الحبات).
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../commerce/dozen_pricing_engine.dart';
import '../services/editor_provider.dart';
import '../utils/formatters.dart';

/// يفتح ورقة حساب الدرزن لسطر فاتورة محدد.
///
/// [itemId] معرّف سطر الفاتورة (InvoiceItem.id).
/// [piecePrice] سعر الحبة الحالي للسطر (unitPrice).
/// [dozenPrice] سعر الدرزن من الكتالوج (إن وُجد، وإلا يُقترح).
Future<void> showDozenPricingSheet(
  BuildContext context,
  String itemId, {
  double? piecePrice,
  double? dozenPrice,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (sheetCtx) => _DozenPricingSheet(
      itemId: itemId,
      initialPiecePrice: piecePrice,
      initialDozenPrice: dozenPrice,
    ),
  );
}

class _DozenPricingSheet extends StatefulWidget {
  const _DozenPricingSheet({
    required this.itemId,
    required this.initialPiecePrice,
    required this.initialDozenPrice,
  });

  final String itemId;
  final double? initialPiecePrice;
  final double? initialDozenPrice;

  @override
  State<_DozenPricingSheet> createState() => _DozenPricingSheetState();
}

class _DozenPricingSheetState extends State<_DozenPricingSheet> {
  late final TextEditingController _piecePriceCtrl;
  late final TextEditingController _dozenPriceCtrl;
  late final TextEditingController _dozensCtrl;
  late final TextEditingController _extraCtrl;
  late final TextEditingController _totalPiecesCtrl;

  @override
  void initState() {
    super.initState();
    _piecePriceCtrl = TextEditingController(
      text: widget.initialPiecePrice != null && widget.initialPiecePrice! > 0
          ? plainNum(widget.initialPiecePrice!)
          : '',
    );
    final suggestedDozen =
        (widget.initialDozenPrice != null && widget.initialDozenPrice! > 0)
        ? widget.initialDozenPrice!
        : (widget.initialPiecePrice != null && widget.initialPiecePrice! > 0
              ? DozenPricingEngine.suggestDozenPrice(widget.initialPiecePrice!)
              : null);
    _dozenPriceCtrl = TextEditingController(
      text: suggestedDozen != null ? plainNum(suggestedDozen) : '',
    );
    _dozensCtrl = TextEditingController(text: '1');
    _extraCtrl = TextEditingController(text: '0');
    _totalPiecesCtrl = TextEditingController(text: '12');
  }

  @override
  void dispose() {
    _piecePriceCtrl.dispose();
    _dozenPriceCtrl.dispose();
    _dozensCtrl.dispose();
    _extraCtrl.dispose();
    _totalPiecesCtrl.dispose();
    super.dispose();
  }

  DozenPricingResult? get _result {
    final piecePrice = parseFlexible(_piecePriceCtrl.text);
    final dozenPrice = parseFlexible(_dozenPriceCtrl.text);
    if (piecePrice == null || dozenPrice == null) return null;
    final dozens = int.tryParse(_dozensCtrl.text) ?? 0;
    final extra = int.tryParse(_extraCtrl.text) ?? 0;
    return DozenPricingEngine.compute(
      dozens: dozens,
      extraPieces: extra,
      piecePrice: piecePrice,
      dozenPrice: dozenPrice,
    );
  }

  void _applyAsDozen() {
    final dozenPrice = parseFlexible(_dozenPriceCtrl.text);
    final dozens = int.tryParse(_dozensCtrl.text) ?? 0;
    if (dozenPrice == null || dozenPrice <= 0 || dozens <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل سعر درزن وعدد درازن صالح')),
      );
      return;
    }
    // تطبيق: الكمية = عدد الدرازن، السعر = سعر الدرزن، الوحدة = درزن.
    context.read<EditorProvider>().updateItem(
      widget.itemId,
      quantity: dozens.toDouble(),
      unitPrice: dozenPrice,
    );
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'طُبّق سعر الدرزن: $dozens درزن × ${fmtMoney(dozenPrice)}',
        ),
      ),
    );
  }

  void _applyAsPieces() {
    final piecePrice = parseFlexible(_piecePriceCtrl.text);
    final totalPieces = int.tryParse(_totalPiecesCtrl.text) ?? 0;
    if (piecePrice == null || piecePrice <= 0 || totalPieces <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل سعر حبة وإجمالي حبات صالح')),
      );
      return;
    }
    context.read<EditorProvider>().updateItem(
      widget.itemId,
      quantity: totalPieces.toDouble(),
      unitPrice: piecePrice,
    );
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('طُبّق: $totalPieces حبة × ${fmtMoney(piecePrice)}'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.85,
          ),
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.inventory_rounded,
                        color: Color(0xFF0F766E),
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'تسعير الدرزن',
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
                  const Divider(),
                  const SizedBox(height: 8),
                  // سعر الحبة وسعر الدرزن.
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _piecePriceCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'سعر الحبة',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.looks_one_rounded),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _dozenPriceCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'سعر الدرزن (12)',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.looks_6_rounded),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_piecePriceCtrl.text.isNotEmpty &&
                      _dozenPriceCtrl.text.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        _savingsHint(),
                        style: TextStyle(fontSize: 11, color: _savingsColor()),
                      ),
                    ),
                  const SizedBox(height: 14),
                  // إدخال الدرازن + الحبات الإضافية.
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _dozensCtrl,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => setState(() {
                            _syncTotalFromDozens();
                          }),
                          decoration: const InputDecoration(
                            labelText: 'عدد الدرازن',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Text('+'),
                      ),
                      Expanded(
                        child: TextField(
                          controller: _extraCtrl,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => setState(() {
                            _syncTotalFromDozens();
                          }),
                          decoration: const InputDecoration(
                            labelText: 'حبات إضافية',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  // إجمالي الحبات (مزامنة تلقائية).
                  TextField(
                    controller: _totalPiecesCtrl,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {
                      _syncDozensFromTotal();
                    }),
                    decoration: const InputDecoration(
                      labelText: 'إجمالي الحبات',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.confirmation_number_rounded),
                    ),
                  ),
                  const SizedBox(height: 14),
                  // النتيجة.
                  if (result != null)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0x140F766E),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0x3312B886)),
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '${result.dozens} درزن × ${fmtMoney(result.dozenPrice)}',
                                style: const TextStyle(fontSize: 12),
                              ),
                              Text(
                                fmtMoney(result.dozenSubtotal),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                          if (result.extraPieces > 0) ...[
                            const SizedBox(height: 4),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  '${result.extraPieces} حبة × ${fmtMoney(parseFlexible(_piecePriceCtrl.text) ?? 0)}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                                Text(
                                  fmtMoney(result.pieceSubtotal),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ],
                          const Divider(),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'الإجمالي',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                              Text(
                                fmtMoney(result.lineTotal),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 17,
                                  color: Color(0xFF0F766E),
                                ),
                              ),
                            ],
                          ),
                          if (result.savingsPercent.abs() > 0.5)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                result.savingsPercent > 0
                                    ? 'توفير ${result.savingsPercent.toStringAsFixed(1)}% مقارنة بشراء كل الحبات فرادى'
                                    : 'أغلى ${(-result.savingsPercent).toStringAsFixed(1)}% من الشراء فرادى',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: result.savingsPercent > 0
                                      ? Colors.green.shade700
                                      : Colors.red.shade700,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 14),
                  // أزرار التطبيق.
                  FilledButton.icon(
                    onPressed: _applyAsDozen,
                    icon: const Icon(Icons.inventory_rounded),
                    label: const Text('تطبيق كدرزن (الكمية = عدد الدرازن)'),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF12B886),
                      minimumSize: const Size.fromHeight(46),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _applyAsPieces,
                    icon: const Icon(Icons.looks_one_rounded, size: 18),
                    label: const Text('تطبيق كحبات (الكمية = إجمالي الحبات)'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF0F766E),
                      side: const BorderSide(color: Color(0xFF0F766E)),
                      minimumSize: const Size.fromHeight(44),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _syncTotalFromDozens() {
    final dozens = int.tryParse(_dozensCtrl.text) ?? 0;
    final extra = int.tryParse(_extraCtrl.text) ?? 0;
    final total = dozens * DozenPricingEngine.dozenSize + extra;
    _totalPiecesCtrl.text = '$total';
  }

  void _syncDozensFromTotal() {
    final total = int.tryParse(_totalPiecesCtrl.text) ?? 0;
    final dozens = total ~/ DozenPricingEngine.dozenSize;
    final extra = total - dozens * DozenPricingEngine.dozenSize;
    _dozensCtrl.text = '$dozens';
    _extraCtrl.text = '$extra';
  }

  String _savingsHint() {
    final piecePrice = parseFlexible(_piecePriceCtrl.text);
    final dozenPrice = parseFlexible(_dozenPriceCtrl.text);
    if (piecePrice == null || dozenPrice == null) return '';
    final s = DozenPricingEngine.savingsPercent(piecePrice, dozenPrice);
    final eff = DozenPricingEngine.effectivePiecePrice(dozenPrice);
    if (s.abs() < 0.5) {
      return 'سعر الحبة الفعلي بالدرزن: ${plainNum(eff)} (نفس سعر الفردي)';
    }
    return 'سعر الحبة الفعلي بالدرزن: ${plainNum(eff)} '
        '(${s > 0 ? "توفير" : "زيادة"} ${s.abs().toStringAsFixed(1)}%)';
  }

  Color _savingsColor() {
    final piecePrice = parseFlexible(_piecePriceCtrl.text);
    final dozenPrice = parseFlexible(_dozenPriceCtrl.text);
    if (piecePrice == null || dozenPrice == null) {
      return Colors.grey;
    }
    final s = DozenPricingEngine.savingsPercent(piecePrice, dozenPrice);
    if (s > 0.5) return Colors.green.shade700;
    if (s < -0.5) return Colors.red.shade700;
    return Colors.grey;
  }
}
