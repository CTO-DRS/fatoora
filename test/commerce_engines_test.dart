import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/commerce/units_engine.dart';
import 'package:fatoora/commerce/conversion_engine.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';

void main() {
  group('محرك الوحدات التجارية', () {
    test('الوحدة الأساسية لا تحوّل', () {
      final r = UnitsEngine.compute(
        commercialQty: 10,
        unit: 'حبة',
        packContent: 0,
        pricePerUnit: 5,
      );
      expect(r.baseQuantity, 10);
      expect(r.unitPrice, 5);
    });

    test('كرتون فيه 12 حبة يفكك إلى الأساس', () {
      final r = UnitsEngine.compute(
        commercialQty: 10,
        unit: 'كرتون',
        packContent: 12,
        pricePerUnit: 120,
      );
      expect(r.baseQuantity, 120);
      expect(r.totalUnits, 120);
      // سعر الحبة = 120 / 12 = 10
      expect(r.unitPrice, closeTo(10, 0.0001));
      expect(r.packPrice, 120);
    });

    test('الوحدة غير المخصصة تُقبل كعبوة مخصصة', () {
      expect(UnitsEngine.isPackUnit('شلل'), true);
      expect(UnitsEngine.isPackUnit('كرتون'), true);
      expect(UnitsEngine.isPackUnit('باكت'), true);
      expect(UnitsEngine.isPackUnit('حبة'), false);
      expect(UnitsEngine.isPackUnit('كيلو'), false);
      expect(UnitsEngine.isPackUnit('درزن'), false);
    });

    test('المرادفات العربية تُطابَق', () {
      expect(UnitsEngine.findKnown('كراتين')!.name, 'كرتون');
      expect(UnitsEngine.findKnown('علبة')!.name, 'باكت');
      expect(UnitsEngine.findKnown('دزينة')!.name, 'درزن');
    });

    test('سلسلة كرتون=12 باكت، باكت=6 حبات => 72 حبة', () {
      final carton = UnitChain(
        unit: 'كرتون',
        perUnit: 12,
        next: UnitChain(unit: 'باكت', perUnit: 6),
      );
      expect(carton.totalFactor, 72);
    });

    test('اقتراح الوحدة من نص حر', () {
      expect(UnitsEngine.suggestUnit('10 كراتين سكر'), 'كرتون');
      expect(UnitsEngine.suggestUnit('5 علبة لبن'), 'باكت');
      expect(UnitsEngine.suggestUnit('2 كيلو طماطم'), 'كيلو');
    });

    test('تقريب الشراء إلى عبوات', () {
      expect(UnitsEngine.roundToPack(70, 12), 6);
      expect(UnitsEngine.roundToPack(72, 12), 6);
      expect(UnitsEngine.roundToPack(1, 12), 1);
      expect(UnitsEngine.roundToPack(0, 12), 0);
    });
  });

  group('التسعير الشرائحي', () {
    final tiers = PricingEngine.defaultTiers(
      retail: 100,
      wholesale: 90,
      bulk: 80,
    );

    test('شريحة 1-10 تجزئة', () {
      expect(PricingEngine.priceFor(tiers, 5), 100);
    });

    test('شريحة 11-50 جملة', () {
      expect(PricingEngine.priceFor(tiers, 11), 90);
      expect(PricingEngine.priceFor(tiers, 50), 90);
    });

    test('شريحة +50 جملة كبيرة', () {
      expect(PricingEngine.priceFor(tiers, 51), 80);
      expect(PricingEngine.priceFor(tiers, 999), 80);
    });

    test('قوائم غير مرتبة تتكيف', () {
      final shuffled = [tiers[2], tiers[0], tiers[1]];
      expect(PricingEngine.priceFor(shuffled, 20), 90);
    });

    test('سعر الجملة النهائي يلتقط الأفضل', () {
      expect(
        PricingEngine.finalWholesaleUnitPrice(
          qty: 100,
          retail: 100,
          wholesale: 0,
          packContent: 12,
          packPrice: 960,
        ),
        closeTo(80, 0.0001),
      );
      expect(
        PricingEngine.finalWholesaleUnitPrice(
          qty: 3,
          retail: 100,
          wholesale: 0,
        ),
        100,
      );
    });
  });

  group('حالات المستند', () {
    test('الحالة الفعالة تعرض المتأخر تلقائياً', () {
      final doc = InvoiceDoc(
        docNumber: 'FTR-0001',
        dateIso: DateTime.now()
            .subtract(const Duration(days: 60))
            .toIso8601String(),
        paidAmount: 0,
      );
      doc.grandTotal; // بدون أسطر = 0
      expect(doc.effectiveStatus(creditDays: 30), DocStatus.none);
    });

    test('المستند الملغي لا يصبح متأخراً', () {
      final doc = InvoiceDoc(
        docNumber: 'FTR-0002',
        dateIso: '2020-01-01',
        docStatus: DocStatus.cancelled,
      );
      expect(doc.effectiveStatus(), DocStatus.cancelled);
      expect(doc.isOverdue(), false);
    });

    test('انتقالات الحالة مقيدة', () {
      expect(
        DocStatusEngine.canTransition(DocStatus.none, DocStatus.approved),
        true,
      );
      expect(
        DocStatusEngine.canTransition(DocStatus.approved, DocStatus.sent),
        true,
      );
      expect(
        DocStatusEngine.canTransition(DocStatus.cancelled, DocStatus.sent),
        false,
      );
      expect(
        DocStatusEngine.canTransition(DocStatus.cancelled, DocStatus.none),
        true,
      );
    });

    test('تاريخ الاستحقاق يُشتق من أيام السماح', () {
      final d = computeDueDateIso('2026-01-01T00:00:00.000', 30);
      expect(DateTime.parse(d).month, 1);
      expect(DateTime.parse(d).day, 31);
    });
  });

  group('تحويل عروض الأسعار', () {
    InvoiceDoc makeQuotation() {
      final q = InvoiceDoc(
        docNumber: 'QTN-0001',
        docType: DocType.quotation,
        dateIso: '2026-01-01',
        clientName: 'عميل الاختبار',
        vatRate: 15,
      );
      q.items.add(
        InvoiceItem(
          id: 'a1',
          type: 'سكر',
          quantity: 100,
          unitPrice: 10,
          unit: 'كيلو',
        ),
      );
      q.items.add(
        InvoiceItem(
          id: 'a2',
          type: 'أرز',
          quantity: 50,
          unitPrice: 8,
          unit: 'كيلو',
        ),
      );
      return q;
    }

    test('التحويل الكامل يبني فاتورة مربوطة بالمصدر', () {
      final q = makeQuotation();
      final plan = ConversionEngine.plan(
        quotation: q,
        requested: {'a1': 100, 'a2': 50},
        newDocNumber: 'FTR-0009',
        targetDateIso: '2026-02-01',
        creditDays: 30,
      );
      expect(plan.allOk, true);
      expect(plan.target.docType, DocType.invoice);
      expect(plan.target.sourceDocId, q.id);
      expect(plan.target.refNumber, 'QTN-0001');
      expect(plan.target.items.length, 2);
      expect(plan.target.items[0].quantity, 100);
      expect(plan.target.dueDateIso, isNotNull);
    });

    test('التحويل الجزئي يحفظ المتبقي', () {
      final q = makeQuotation();
      final plan = ConversionEngine.plan(
        quotation: q,
        requested: {'a1': 30},
        newDocNumber: 'FTR-0010',
        targetDateIso: '2026-02-01',
      );
      expect(plan.target.items.length, 1);
      expect(plan.target.items[0].quantity, 30);
      // الأسطر المصدر تحفظ الكمية المحوّلة
      final updated = plan.lineResults.first;
      expect(updated.convertedQty, 30);
      expect(updated.ok, true);
    });

    test('منع تحويل الكمية نفسها مرتين', () {
      final q = makeQuotation();
      // محاكاة تحويل سابق: 60 من a1
      q.items[0].convertedQty = 60;
      final plan = ConversionEngine.plan(
        quotation: q,
        requested: {'a1': 100},
        newDocNumber: 'FTR-0011',
        targetDateIso: '2026-02-01',
      );
      expect(plan.lineResults.first.ok, false);
      expect(plan.lineResults.first.availableQty, 40);
      // حُوِّل المتبقي فقط
      expect(plan.target.items.first.quantity, 40);
    });

    test('السطر المحوّل سابقاً بالكامل يرفض', () {
      final q = makeQuotation();
      q.items[0].convertedQty = 100;
      final plan = ConversionEngine.plan(
        quotation: q,
        requested: {'a1': 10},
        newDocNumber: 'FTR-0012',
        targetDateIso: '2026-02-01',
      );
      expect(plan.lineResults.first.ok, false);
      expect(plan.target.items, isEmpty);
    });
  });

  group('نموذج سطر الفاتورة الموسع', () {
    test('بيانات الجملة تُحسب', () {
      final item = InvoiceItem(
        id: 'w1',
        type: 'مياه',
        wholesaleQty: 10,
        wholesalePrice: 120,
      );
      expect(item.hasWholesaleData, true);
      expect(item.wholesaleTotal, 1200);
    });

    test('الإجمالي الفعلي يفضل الجملة', () {
      final w = InvoiceItem(
        id: 'w2',
        type: 'مياه',
        quantity: 120,
        unitPrice: 12,
        wholesaleQty: 10,
        wholesalePrice: 120,
      );
      expect(w.effectiveTotal, 1200);
      final r = InvoiceItem(id: 'w3', type: 'مياه', quantity: 5, unitPrice: 15);
      expect(r.effectiveTotal, 75);
    });

    test('clone يبدأ بدون تحويل', () {
      final item = InvoiceItem(
        id: 'c1',
        type: 'سكر',
        quantity: 100,
        unitPrice: 10,
        convertedQty: 50,
      );
      final c = item.clone();
      expect(c.convertedQty, 0);
      expect(c.quantity, 100);
    });

    test('السطر الفارغ يشمل حقول الجملة', () {
      final empty = InvoiceItem(id: 'e1');
      expect(empty.isEmpty, true);
      final withWholesale = InvoiceItem(id: 'e2', wholesaleQty: 5);
      expect(withWholesale.isEmpty, false);
    });
  });
}
