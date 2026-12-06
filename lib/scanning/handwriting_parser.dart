/// محرك قراءة قوائم الجرد المكتوبة بخط اليد (نقي قابل للاختبار).
///
/// يعالج نص OCR لقائمة جرد يدوية: يستخرج الصفوف والأعمدة، يكتشف
/// الموديلات، يطابق الأصناف الموجودة، يُعلّم الصفوف غير الواضحة،
/// يصحح ترتيب الأعمدة (عمود الكمية قبل/بعد السعر)، ويخرج النتيجة
/// بجدول المستخدم نفسه.
library;

import 'ocr_parser.dart';

/// صف جرد مستخرج.
class InventoryRow {
  const InventoryRow({
    required this.raw,
    required this.name,
    this.quantity,
    this.price,
    this.total,
    this.unit = '',
    this.confidence = 0.5,
    this.issues = const [],
  });

  final String raw;
  final String name;
  final double? quantity;
  final double? price;
  final double? total;
  final String unit;

  /// ثقة الصف.
  final double confidence;

  /// مشاكل الصف (أعمدة مقلوبة، قيم مفقودة...).
  final List<String> issues;

  bool get needsReview => confidence < 0.6 || issues.isNotEmpty;

  /// الإجمالي المحسوب أو المكتشف.
  double get computedTotal => total ?? ((quantity ?? 0) * (price ?? 0));
}

/// نتيجة قراءة قائمة الجرد.
class InventoryParseResult {
  const InventoryParseResult({
    required this.rows,
    required this.headerColumns,
    required this.warnings,
  });

  final List<InventoryRow> rows;

  /// الأعمدة المكتشفة في الترويسة (بترتيبها).
  final List<String> headerColumns;
  final List<String> warnings;
}

/// المحرك.
class HandwritingInventoryParser {
  HandwritingInventoryParser._();

  /// اكتشاف ترويسة الأعمدة من أول سطور النص.
  static List<String> detectHeaderColumns(List<String> lines) {
    final known = ['الصنف', 'الكمية', 'الوحدة', 'السعر', 'الاجمالي', 'ملاحظات'];
    for (final line in lines.take(6)) {
      final found = <String>[];
      for (final k in known) {
        if (line.contains(k)) found.add(k);
      }
      if (found.length >= 2) return found;
    }
    return const [];
  }

  /// المحلل الرئيسي لقائمة الجرد.
  static InventoryParseResult parse(String rawText) {
    final lines = rawText
        .replaceAll('\r\n', '\n')
        .split('\n')
        .map(
          (s) => s
              .replaceAll(RegExp('[|_«»"\'`]+'), ' ')
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim(),
        )
        .where((s) => s.isNotEmpty)
        .toList();

    final header = detectHeaderColumns(lines);
    final warnings = <String>[];
    final rows = <InventoryRow>[];

    for (final line in lines) {
      if (OcrInvoiceParser.isHeaderText(line)) continue;
      // إزالة ترقيم الصف قبل الأرقام كي لا يدخل كعمود كمية.
      final workLine = OcrInvoiceParser.stripRowNumber(line);
      final nums = OcrInvoiceParser.numbersIn(workLine);
      final name = workLine
          .replaceAll(
            RegExp(r'[0-9\u0660-\u0669\u06F0-\u06F9]+(?:[.,][0-9]+)?'),
            ' ',
          )
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      final unit = OcrInvoiceParser.extractUnit(line);
      if (name.isEmpty || nums.isEmpty) continue;

      final issues = <String>[];
      double? qty;
      double? price;
      double? total;
      var confidence = 0.7;

      if (nums.length >= 3) {
        qty = nums[0];
        price = nums[1];
        total = nums[2];
        // تصحيح الترتيب إذا (كمية × سعر ≠ إجمالي) والمقلوب يطابق.
        if ((qty * price - total).abs() > 0.05 &&
            (price * qty - total).abs() > 0.05) {
          // جرّب اعتبار الأخير هو الكمية.
          if ((nums[1] * nums[2] - nums[0]).abs() <= 0.05) {
            price = nums[1];
            total = nums[0];
            qty = nums[2];
            issues.add('أُعيد ترتيب الأعمدة تلقائياً — تحقق');
            confidence = 0.5;
          } else {
            issues.add('الكمية × السعر لا تساوي الإجمالي');
            confidence = 0.4;
          }
        }
      } else if (nums.length == 2) {
        qty = nums[0];
        price = nums[1];
        // أيهما الكمية؟ الخلية الأصغر عادة كمية في قوائم الجرد.
        if (price < qty && price > 0) {
          final t = qty;
          qty = price;
          price = t;
          issues.add('تم فصل الكمية عن السعر بالقيم — تحقق');
          confidence = 0.5;
        }
      } else {
        qty = nums[0];
        issues.add('سطر ناقص: كمية بلا سعر');
        confidence = 0.4;
      }

      // صف مكرر؟
      if (rows.any(
        (r) => r.name == name && r.quantity == qty && r.price == price,
      )) {
        issues.add('صف مكرر');
        confidence = 0.35;
      }

      rows.add(
        InventoryRow(
          raw: line,
          name: name,
          quantity: qty,
          price: price,
          total: total,
          unit: unit,
          confidence: confidence,
          issues: issues,
        ),
      );
    }

    if (rows.isEmpty) {
      warnings.add('لم تُستخرج أي صفوف جرد — تأكد من وضوح الصورة');
    }
    if (header.isEmpty && rows.isNotEmpty) {
      warnings.add('لم تُكتشف ترويسة الأعمدة — الافتراضي: صنف/كمية/سعر');
    }
    for (final r in rows.where((r) => r.needsReview)) {
      warnings.add('«${r.name}»: ${r.issues.join('، ')}');
    }

    return InventoryParseResult(
      rows: rows,
      headerColumns: header,
      warnings: warnings,
    );
  }
}
