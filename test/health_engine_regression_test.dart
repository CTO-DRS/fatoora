/// اختبارات انحدار دفعة تحصين محرك صحة البيانات (2.3.1).
///
/// تغطي الحالات الجديدة التي فشل الفحص القديم في كشفها:
/// - المدفوع المتجاوز للإجمالي دون سجلات دفعات (الثغرة الرئيسية).
/// - تجاوز مجموع الدفعات للإجمالي قبل تحديث حقل المدفوع.
/// - أسطر القيد التي تجمع مديناً ودائناً في السطر نفسه.
/// - المبالغ السالبة وغير المنتهية (NaN/∞) في المستندات والأسطر
///   والدفعات والمصروفات والقيود.
/// - توحيد العملات في فحص توازن الدفتر وميزان المراجعة.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/accounting/trial_balance.dart';
import 'package:fatoora/intelligence/health_engine.dart';
import 'package:fatoora/models/expense.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/models/journal.dart';
import 'package:fatoora/models/payment.dart';

InvoiceDoc _doc({
  double paidAmount = 0,
  List<InvoiceItem>? items,
  List<PaymentRecord>? payments,
  DocType docType = DocType.invoice,
  bool isDraft = false,
}) {
  final doc = InvoiceDoc(
    id: 1,
    docNumber: 'FTR-0100',
    docType: docType,
    dateIso: '2026-06-01',
    clientName: 'عميل الاختبار',
    paidAmount: paidAmount,
    isDraft: isDraft,
  );
  doc.items.addAll(items ?? []);
  doc.payments.addAll(payments ?? []);
  return doc;
}

InvoiceItem _item(double qty, double price, {double? cost}) => InvoiceItem(
  id: InvoiceItem.newId(),
  type: 'صنف',
  quantity: qty,
  unitPrice: price,
  cost: cost,
);

void main() {
  group('انحدار: المدفوع يتجاوز إجمالي الفاتورة', () {
    test('تجاوز بدون أي سجلات دفعات — الحالة التي كانت تفلت سابقاً', () {
      // القديم: الفحص كان داخل «if (payments.isNotEmpty)» فلا يُبلّغ
      // عن مستند مدفوعه مُدخل مباشرة بلا دفعات مرصودة.
      final doc = _doc(paidAmount: 1500, items: [_item(1, 1000)]);
      final report = DataHealthEngine.check(docs: [doc]);
      final overpaid = report.issues
          .where((e) => e.check == HealthCheck.overpaidDocs)
          .toList();
      expect(overpaid, hasLength(1));
      expect(overpaid.first.level, HealthLevel.error);
      expect(overpaid.first.message, contains('1500'));
      expect(overpaid.first.message, contains('1000'));
    });

    test('مجموع الدفعات يتجاوز الإجمالي قبل تحديث حقل المدفوع', () {
      // paidAmount متأخر عن الدفعات: 0 بينما الدفعات 600 على فاتورة 500.
      final doc = _doc(
        paidAmount: 0,
        items: [_item(1, 500)],
        payments: [
          PaymentRecord(amount: 300, dateIso: '2026-06-02'),
          PaymentRecord(amount: 300, dateIso: '2026-06-03'),
        ],
      );
      final report = DataHealthEngine.check(docs: [doc]);
      expect(
        report.issues.any((e) => e.check == HealthCheck.overpaidDocs),
        true,
      );
    });

    test('سداد مطابق تماماً لا يُبلّغ عن تجاوز', () {
      // 500 صافي + 15% ضريبة = 575 إجمالي، والمدفوع مطابق تماماً.
      final doc = _doc(paidAmount: 575, items: [_item(1, 500, cost: 300)]);
      doc.vatRate = 15;
      doc.payments.add(PaymentRecord(amount: 575, dateIso: '2026-06-02'));
      final report = DataHealthEngine.check(docs: [doc]);
      expect(
        report.issues.where((e) => e.check == HealthCheck.overpaidDocs),
        isEmpty,
      );
    });

    test('عرض السعر بلا مدفوع لا يدخل فحص التجاوز', () {
      final doc = _doc(docType: DocType.quotation, items: [_item(2, 100)]);
      final report = DataHealthEngine.check(docs: [doc]);
      expect(
        report.issues.where((e) => e.check == HealthCheck.overpaidDocs),
        isEmpty,
      );
    });

    test('مستند إجماليه صفر وبها مدفوع يُبلّغ عن تجاوز', () {
      final doc = _doc(paidAmount: 100, items: []);
      final report = DataHealthEngine.check(docs: [doc]);
      expect(
        report.issues.any((e) => e.check == HealthCheck.overpaidDocs),
        true,
      );
    });
  });

  group('انحدار: أسطر القيد ثنائية الطرف', () {
    test('سطر يجمع مديناً ودائناً في السطر نفسه يُكتشف كخطأ', () {
      final entries = [
        JournalEntry(
          dateIso: '2026-06-01',
          account: 'cash',
          debit: 50,
          credit: 30,
          currency: 'SAR',
        ),
      ];
      final issues = DataHealthEngine.checkLedger(entries);
      final twoSided = issues
          .where((e) => e.check == HealthCheck.journalTwoSided)
          .toList();
      expect(twoSided, hasLength(1));
      expect(twoSided.first.level, HealthLevel.error);
      expect(twoSided.first.message, contains('50.00'));
      expect(twoSided.first.message, contains('30.00'));
    });

    test('الأسطر السليمة (طرف واحد) لا تُبلّغ', () {
      final entries = [
        JournalEntry(
          dateIso: '2026-06-01',
          account: 'cash',
          debit: 100,
          currency: 'SAR',
        ),
        JournalEntry(
          dateIso: '2026-06-01',
          account: 'sales',
          credit: 100,
          currency: 'SAR',
        ),
      ];
      final issues = DataHealthEngine.checkLedger(entries);
      expect(
        issues.where((e) => e.check == HealthCheck.journalTwoSided),
        isEmpty,
      );
    });

    test('السطر ثنائي الطرف يدخل الجمع بكلا طرفيه دون تغيير حكم التوازن', () {
      // 100 مدين + سطر 50/50 + 50 دائن = مدين 150 مقابل دائن 100؟ لا:
      // السطر ثنائي الطرف يضيف 50 للمدين و50 للدائن معاً فالفرق يبقى
      // هو نفسه، والخطأ يُبلّغ منفصلاً عن التوازن.
      final entries = [
        JournalEntry(
          dateIso: '2026-06-01',
          account: 'cash',
          debit: 100,
          currency: 'SAR',
        ),
        JournalEntry(
          dateIso: '2026-06-01',
          account: 'sales',
          credit: 50,
          currency: 'SAR',
        ),
        JournalEntry(
          dateIso: '2026-06-01',
          account: 'bank',
          debit: 50,
          credit: 50,
          currency: 'SAR',
        ),
      ];
      final issues = DataHealthEngine.checkLedger(entries);
      expect(
        issues.where((e) => e.check == HealthCheck.journalTwoSided),
        hasLength(1),
      );
      // مدين 150 مقابل دائن 100 → غير متوازن.
      expect(
        issues.where((e) => e.check == HealthCheck.unbalancedStock),
        hasLength(1),
      );
    });
  });

  group('انحدار: المبالغ السالبة وغير الصالحة', () {
    test('سعر سالب وكمية سالبة في الأسطر', () {
      final doc = _doc(
        items: [
          _item(-2, 10),
          InvoiceItem(
            id: InvoiceItem.newId(),
            type: 'صنف',
            quantity: 1,
            unitPrice: -3,
          ),
        ],
      );
      final report = DataHealthEngine.check(docs: [doc]);
      final invalid = report.issues
          .where((e) => e.check == HealthCheck.invalidAmounts)
          .toList();
      expect(invalid, hasLength(2));
      expect(invalid.any((e) => e.message.contains('الكمية')), true);
      expect(invalid.any((e) => e.message.contains('السعر')), true);
      expect(report.errors, greaterThanOrEqualTo(2));
    });

    test('قيم غير منتهية (NaN/∞) في الأسطر تُكتشف', () {
      final item = _item(1, 10);
      item.quantity = double.nan;
      final doc = _doc(items: [item]);
      final report = DataHealthEngine.check(docs: [doc]);
      expect(
        report.issues.any(
          (e) =>
              e.check == HealthCheck.invalidAmounts &&
              e.message.contains('الكمية'),
        ),
        true,
      );
    });

    test('مدفوع سالب وغير منتهٍ على المستند', () {
      final neg = _doc(items: [_item(1, 100)]);
      neg.paidAmount = -50;
      final bad = _doc(items: [_item(1, 100)]);
      bad.paidAmount = double.infinity;

      final r1 = DataHealthEngine.check(docs: [neg]);
      expect(r1.issues.any((e) => e.message.contains('المدفوع سالب')), true);

      final r2 = DataHealthEngine.check(docs: [bad]);
      expect(r2.issues.any((e) => e.message.contains('غير منتهي')), true);
    });

    test('نسبة ضريبة خارج النطاق تحذير، وغير منتهية خطأ', () {
      final high = _doc(items: [_item(1, 100)])..vatRate = 150;
      final nan = _doc(items: [_item(1, 100)])..vatRate = double.nan;
      final r1 = DataHealthEngine.check(docs: [high]);
      expect(
        r1.issues.any(
          (e) =>
              e.level == HealthLevel.warning &&
              e.message.contains('نسبة الضريبة'),
        ),
        true,
      );
      final r2 = DataHealthEngine.check(docs: [nan]);
      expect(
        r2.issues.any(
          (e) =>
              e.level == HealthLevel.error &&
              e.message.contains('نسبة الضريبة'),
        ),
        true,
      );
    });

    test('دفعة بمبلغ سالب (بعد التعديل على السجل) تُكتشف', () {
      // المُنشئ يرفض السالب، والبيانات المعطوبة تصل من التخزين أو
      // الاستيراد بعد الإنشاء — نفس المسار في وضع الإنتاج.
      final p = PaymentRecord(amount: 100, dateIso: '2026-06-02');
      p.amount = -100;
      final doc = _doc(paidAmount: 0, items: [_item(1, 500)], payments: [p]);
      final report = DataHealthEngine.check(docs: [doc]);
      expect(
        report.issues.any((e) => e.check == HealthCheck.invalidAmounts),
        true,
      );
    });

    test('مصروف بمبلغ سالب أو غير منتهٍ يُكتشف', () {
      final report = DataHealthEngine.check(
        docs: const [],
        expenses: [
          ExpenseRecord(title: 'وقود', amount: -40, dateIso: '2026-06-01'),
          ExpenseRecord(
            title: 'صيانة',
            amount: double.nan,
            dateIso: '2026-06-01',
          ),
        ],
      );
      final invalid = report.issues
          .where((e) => e.check == HealthCheck.invalidAmounts)
          .toList();
      expect(invalid, hasLength(2));
      expect(invalid.any((e) => e.message.contains('وقود')), true);
      expect(invalid.any((e) => e.message.contains('صيانة')), true);
    });

    test('مستند سليم بالكامل لا يُنتج أي مشاكل مبالغ', () {
      final doc = _doc(paidAmount: 115, items: [_item(2, 50, cost: 30)]);
      doc.vatRate = 15;
      doc.payments.add(PaymentRecord(amount: 115, dateIso: '2026-06-02'));
      final report = DataHealthEngine.check(docs: [doc]);
      expect(
        report.issues.where((e) => e.check == HealthCheck.invalidAmounts),
        isEmpty,
      );
      expect(
        report.issues.where((e) => e.check == HealthCheck.overpaidDocs),
        isEmpty,
      );
    });
  });

  group('انحدار: توحيد العملات عند فحص التوازن', () {
    test('حالة الأحرف والفراغات لا تنشئ عملتين — التوازن يُحسب موحداً', () {
      // مدين SAR 100 مقابل دائن 'sar ' 100: كانت ستظهر كعملتين
      // غير متوازنتين كل على حدة قبل التوحيد.
      final entries = [
        JournalEntry(
          dateIso: '2026-06-01',
          account: 'cash',
          debit: 100,
          currency: 'SAR',
        ),
        JournalEntry(
          dateIso: '2026-06-01',
          account: 'sales',
          credit: 100,
          currency: 'sar ',
        ),
      ];
      expect(DataHealthEngine.checkLedger(entries), isEmpty);
    });

    test(
      'عدم التوازن داخل العملة الموحدة يُبلّغ مرة واحدة بالمفتاح الموحد',
      () {
        final entries = [
          JournalEntry(
            dateIso: '2026-06-01',
            account: 'cash',
            debit: 100,
            currency: 'SAR',
          ),
          JournalEntry(
            dateIso: '2026-06-01',
            account: 'sales',
            credit: 80,
            currency: 'sar',
          ),
        ];
        final issues = DataHealthEngine.checkLedger(entries);
        final unbalanced = issues
            .where((e) => e.check == HealthCheck.unbalancedStock)
            .toList();
        expect(unbalanced, hasLength(1));
        expect(unbalanced.first.message, contains('(SAR)'));
      },
    );

    test('العملة الفارغة تبقى مجموعة مستقلة ولا تُخلط بعملة محددة', () {
      final entries = [
        JournalEntry(
          dateIso: '2026-06-01',
          account: 'cash',
          debit: 10,
          currency: '',
        ),
        JournalEntry(
          dateIso: '2026-06-01',
          account: 'sales',
          credit: 10,
          currency: '',
        ),
        JournalEntry(
          dateIso: '2026-06-01',
          account: 'cash',
          debit: 5,
          currency: 'SAR',
        ),
        JournalEntry(
          dateIso: '2026-06-01',
          account: 'sales',
          credit: 5,
          currency: 'SAR',
        ),
      ];
      expect(DataHealthEngine.checkLedger(entries), isEmpty);
    });

    test('الأسطر ذات القيم المعطوبة تُستبعد من الجمع وتُبلّغ كأخطاء', () {
      // NaN في المدين كان سيُفسد مجموع العملة كله (NaN يعدّي الجمع).
      final bad = JournalEntry(
        dateIso: '2026-06-01',
        account: 'cash',
        debit: 100,
        currency: 'SAR',
      );
      bad.debit = double.nan;
      final entries = [
        JournalEntry(
          dateIso: '2026-06-01',
          account: 'cash',
          debit: 100,
          currency: 'SAR',
        ),
        JournalEntry(
          dateIso: '2026-06-01',
          account: 'sales',
          credit: 100,
          currency: 'SAR',
        ),
        bad,
      ];
      final issues = DataHealthEngine.checkLedger(entries);
      expect(
        issues.where((e) => e.check == HealthCheck.invalidAmounts),
        hasLength(1),
      );
      // التوازن محسوب على الأسطر السليمة فقط → متوازن.
      expect(
        issues.where((e) => e.check == HealthCheck.unbalancedStock),
        isEmpty,
      );
    });

    test('قيمة دائن سالبة تُكتشف ولا تُفسد التوازن', () {
      // المُنشئ يرفض السالب (assert)، والبيانات المعطوبة تصل من التخزين
      // بعد الإنشاء — نفس المسار في وضع الإنتاج حيث الـasserts معطلة.
      final bad = JournalEntry(
        dateIso: '2026-06-01',
        account: 'sales',
        credit: 80,
        currency: 'SAR',
      );
      bad.credit = -80;
      final entries = [
        JournalEntry(
          dateIso: '2026-06-01',
          account: 'cash',
          debit: 100,
          currency: 'SAR',
        ),
        JournalEntry(
          dateIso: '2026-06-01',
          account: 'sales',
          credit: 100,
          currency: 'SAR',
        ),
        bad,
      ];
      final issues = DataHealthEngine.checkLedger(entries);
      expect(
        issues.where((e) => e.check == HealthCheck.invalidAmounts),
        hasLength(1),
      );
      expect(
        issues.where((e) => e.check == HealthCheck.unbalancedStock),
        isEmpty,
      );
    });

    test('ميزان المراجعة يدمج صفوف العملة الواحدة المكتوبة بحالات مختلفة', () {
      final report = buildTrialBalance([
        JournalEntry(
          dateIso: '2026-06-01',
          account: 'receivable',
          debit: 50,
          currency: 'sar',
        ),
        JournalEntry(
          dateIso: '2026-06-01',
          account: 'receivable',
          debit: 50,
          currency: 'SAR',
        ),
        JournalEntry(
          dateIso: '2026-06-01',
          account: 'sales',
          credit: 100,
          currency: 'SAR',
        ),
      ]);
      final receivableRows = report.rows
          .where((r) => r.account == LedgerAccount.receivable)
          .toList();
      expect(receivableRows, hasLength(1));
      expect(receivableRows.first.currency, 'SAR');
      expect(receivableRows.first.debitTotal, 100);
      expect(report.totalsFor('SAR').isBalanced, true);
    });

    test('الرموز العربية تبقى كما هي بعد التوحيد', () {
      final report = buildTrialBalance([
        JournalEntry(
          dateIso: '2026-06-01',
          account: 'cash',
          debit: 10,
          currency: 'ر.س',
        ),
        JournalEntry(
          dateIso: '2026-06-01',
          account: 'sales',
          credit: 10,
          currency: 'ر.س',
        ),
      ]);
      expect(report.currencies, ['ر.س']);
      expect(report.isFullyBalanced, true);
    });
  });
}
