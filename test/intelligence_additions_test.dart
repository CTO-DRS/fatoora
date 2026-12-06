import 'package:flutter_test/flutter_test.dart';
import 'package:fatoora/intelligence/expense_classifier.dart';
import 'package:fatoora/intelligence/health_engine.dart';
import 'package:fatoora/intelligence/search_engine.dart';
import 'package:fatoora/intelligence/error_guard.dart';
import 'package:fatoora/models/expense.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/models/payment.dart';
import 'package:fatoora/models/journal.dart';

void main() {
  group('مصنف المصروفات', () {
    test('قواعد عربية أساسية', () {
      final c = ExpenseClassifier.classify('فاتورة كهرباء شهر مايو');
      expect(c.category, 'كهرباء ومياه');
      expect(c.source, 'rule');
      expect(ExpenseClassifier.isConfident(c), true);
    });

    test('الرواتب والوقود', () {
      expect(
        ExpenseClassifier.classify('راتب عامل المخزن').category,
        'رواتب وأجور',
      );
      expect(
        ExpenseClassifier.classify('بنزين سيارة التوصيل').category,
        'وقود',
      );
    });

    test('التعلم من تصحيح المستخدم له الأولوية', () {
      final c = ExpenseClassifier.classify(
        'فاتورة كهرباء شهر مايو',
        learnedCategory: 'إيجارات',
      );
      expect(c.source, 'learned');
      expect(c.category, 'إيجارات');
    });

    test('عنوان غامض يعطي أخرى بثقة منخفضة', () {
      final c = ExpenseClassifier.classify('شيء غامض تماماً');
      expect(c.category, 'أخرى');
      expect(ExpenseClassifier.isConfident(c), false);
    });

    test('إحصاءات المصروفات مجمعة', () {
      final list = [
        ExpenseRecord(
          title: 'كهرباء',
          category: 'كهرباء ومياه',
          amount: 300,
          dateIso: '2026-06-01',
        ),
        ExpenseRecord(
          title: 'بنزين',
          category: 'وقود',
          amount: 150,
          dateIso: '2026-06-02',
        ),
        ExpenseRecord(
          title: 'كهرباء مكررة',
          category: 'كهرباء ومياه',
          amount: 100,
          dateIso: '2026-06-03',
        ),
      ];
      final s = buildExpenseStats(list);
      expect(s.total, 550);
      expect(s.byCategory['كهرباء ومياه'], 400);
      expect(s.topCategory, 'كهرباء ومياه');
    });
  });

  group('مركز صحة البيانات', () {
    test('كشف عدم تطابق المدفوع مع الدفعات', () {
      final doc = InvoiceDoc(
        id: 1,
        docNumber: 'FTR-0001',
        dateIso: '2026-06-01',
        clientName: 'عميل',
        paidAmount: 500,
      );
      doc.items.add(
        InvoiceItem(id: 'i1', type: 'صنف', quantity: 1, unitPrice: 1000),
      );
      doc.payments.add(PaymentRecord(amount: 400, dateIso: '2026-06-02'));
      final report = DataHealthEngine.check(docs: [doc]);
      expect(
        report.issues.any((e) => e.check == HealthCheck.paidMismatch),
        true,
      );
      expect(report.errors, greaterThan(0));
      expect(report.score, lessThan(100));
    });

    test('مستند سليم يعطي درجة عالية', () {
      final doc = InvoiceDoc(
        id: 2,
        docNumber: 'FTR-0002',
        dateIso: '2026-06-01',
        clientName: 'عميل',
        paidAmount: 0,
      );
      doc.items.add(
        InvoiceItem(
          id: 'i2',
          type: 'صنف',
          quantity: 2,
          unitPrice: 50,
          cost: 30,
        ),
      );
      final report = DataHealthEngine.check(docs: [doc]);
      expect(report.warnings, 0);
      expect(report.errors, 0);
    });

    test('توازن دفتر الأستاذ', () {
      final balanced = [
        JournalEntry(
          dateIso: '2026-06-01',
          account: 'cash',
          debit: 100,
          credit: 0,
          currency: 'ر.س',
        ),
        JournalEntry(
          dateIso: '2026-06-01',
          account: 'sales',
          debit: 0,
          credit: 100,
          currency: 'ر.س',
        ),
      ];
      expect(DataHealthEngine.checkLedger(balanced), isEmpty);
      final unbalanced = [
        JournalEntry(
          dateIso: '2026-06-01',
          account: 'cash',
          debit: 100,
          credit: 0,
          currency: 'ر.س',
        ),
        JournalEntry(
          dateIso: '2026-06-01',
          account: 'sales',
          debit: 0,
          credit: 80,
          currency: 'ر.س',
        ),
      ];
      expect(DataHealthEngine.checkLedger(unbalanced), hasLength(1));
    });
  });

  group('البحث الشامل', () {
    test('بحث برقم المستند والعميل والأصناف', () {
      final doc = InvoiceDoc(
        id: 1,
        docNumber: 'FTR-0042',
        dateIso: '2026-06-01',
        clientName: 'مؤسسة النور',
      );
      doc.items.add(
        InvoiceItem(id: 'i1', type: 'سكر أبيض', quantity: 5, unitPrice: 10),
      );
      final results = GlobalSearchEngine.search('النور', docs: [doc]);
      expect(results, isNotEmpty);
      expect(results.first.kind, SearchKind.client);

      final byDoc = GlobalSearchEngine.search('FTR-0042', docs: [doc]);
      expect(byDoc.first.kind, SearchKind.doc);

      final byItem = GlobalSearchEngine.search('سكر', docs: [doc]);
      expect(byItem.any((r) => r.kind == SearchKind.item), true);
    });

    test('الأرقام العربية والهندية تُطابَق', () {
      final doc = InvoiceDoc(
        id: 1,
        docNumber: 'FTR-0042',
        dateIso: '2026-06-01',
        clientName: 'عميل',
      );
      doc.items.add(
        InvoiceItem(id: 'i1', type: 'سكر', quantity: 42, unitPrice: 1),
      );
      final r = GlobalSearchEngine.search('٤٢', docs: [doc]);
      expect(r, isNotEmpty);
    });

    test('بحث فارغ يعيد لا شيء', () {
      expect(GlobalSearchEngine.search('   ', docs: const []), isEmpty);
    });
  });

  group('حارس الأخطاء', () {
    InvoiceDoc makeDoc() {
      final doc = InvoiceDoc(
        docNumber: 'FTR-0500',
        dateIso: '2026-06-10',
        clientName: 'عميل تجريبي',
        vatRate: 15,
      );
      doc.items.add(
        InvoiceItem(id: 'g1', type: 'سكر', quantity: 10, unitPrice: 100),
      );
      return doc;
    }

    test('بيع بأقل من التكلفة يُكشف', () {
      final doc = makeDoc();
      doc.items[0].cost = 150;
      final msgs = ErrorGuard.inspect(doc, const GuardContext());
      expect(msgs.any((m) => m.code == 'below_cost'), true);
    });

    test('انحراف السعر عن سعر العميل السابق', () {
      final doc = makeDoc();
      final ctx = GuardContext(clientLastPrice: {'عميل تجريبي|t:سكر': 60});
      final msgs = ErrorGuard.inspect(doc, ctx);
      expect(msgs.any((m) => m.code == 'price_deviation'), true);
    });

    test('فاتورة مكررة تُحذر للمستندات الجديدة فقط', () {
      final doc = makeDoc();
      final key = ErrorGuard.docKey(doc);
      final ctx = GuardContext(existingDocKeys: [key]);
      final msgs = ErrorGuard.inspect(doc, ctx);
      expect(msgs.any((m) => m.code == 'duplicate'), true);
      // المستند المحفوظ مسبقاً لا يفحص للتكرار.
      doc.id = 99;
      final msgs2 = ErrorGuard.inspect(doc, ctx);
      expect(msgs2.any((m) => m.code == 'duplicate'), false);
    });

    test('نقص البيانات الأساسية', () {
      final doc = InvoiceDoc(docNumber: 'FTR-0501', dateIso: '2026-06-10');
      doc.items.add(
        InvoiceItem(id: 'g2', type: 'سكر', quantity: 5, unitPrice: 10),
      );
      final msgs = ErrorGuard.inspect(doc, const GuardContext());
      expect(msgs.any((m) => m.code == 'missing_data'), true);
    });

    test('مستند سليم بلا رسائل خطأ', () {
      final doc = makeDoc();
      doc.items[0].cost = 80;
      final ctx = GuardContext(defaultCurrency: 'ر.س');
      doc.currency = 'ر.س';
      final msgs = ErrorGuard.inspect(doc, ctx);
      expect(msgs.any((m) => m.severity == GuardSeverity.error), false);
    });

    test('سياق من مستندات سابقة يبني أقصى الأسعار', () {
      final d1 = InvoiceDoc(
        docNumber: 'FTR-0001',
        dateIso: '2026-05-01',
        clientName: 'أحمد',
      );
      d1.items.add(
        InvoiceItem(id: 'h1', type: 'سكر', quantity: 1, unitPrice: 100),
      );
      final ctx = ErrorGuard.contextFrom([d1], 'ر.س');
      expect(ctx.maxKnownPrice['t:سكر'], 100);
      expect(ctx.clientLastPrice['أحمد|t:سكر'], 100);
    });
  });
}
