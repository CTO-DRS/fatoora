/// اختبارات: تصدير كشف الحساب CSV ورسالة المشاركة النصية (البند 7).
library;

import 'package:fatoora/intelligence/aging_engine.dart';
import 'package:fatoora/models/invoice.dart';
import 'package:fatoora/models/invoice_item.dart';
import 'package:fatoora/models/payment.dart';
import 'package:fatoora/services/statement_export_service.dart';
import 'package:fatoora/utils/share_message.dart';
import 'package:flutter_test/flutter_test.dart';

InvoiceDoc _invoice({
  required String number,
  required String date,
  required String client,
  required double grand,
  double paid = 0,
  double vat = 0,
  String currency = 'SAR',
}) {
  return InvoiceDoc(
    docNumber: number,
    docType: DocType.invoice,
    dateIso: date,
    clientName: client,
    currency: currency,
    vatRate: vat,
    paidAmount: paid,
    items: [InvoiceItem(id: 'i', type: 'صنف', quantity: 1, unitPrice: grand)],
  );
}

void main() {
  group('StatementExportService.buildStatementCsv', () {
    test(
      'كشف بفاتورة ودفعة يخرج ترويسة وحركة مدين وحركة دائن وسطور الملخص',
      () {
        final inv = _invoice(
          number: 'FTR-100',
          date: '2026-11-01T09:00:00.000',
          client: 'عميل الآجل',
          grand: 200,
          paid: 50,
          vat: 0,
        );
        // نضيف دفعة صريحة.
        inv.payments.add(
          PaymentRecord(id: 1, dateIso: '2026-11-05T10:00:00.000', amount: 50),
        );
        final st = StatementBuilder.build(
          customerName: 'عميل الآجل',
          docs: [inv],
          currency: 'SAR',
        );
        final csv = StatementExportService.buildStatementCsv(st);

        // تعريف العميل والعملة.
        expect(csv, contains('العميل,عميل الآجل'));
        expect(csv, contains('العملة,SAR'));
        // ترويسة الجدول.
        expect(csv, contains('التاريخ,البيان,مدين,دائن,الرصيد'));
        // حركة المدين (الفاتورة).
        expect(csv, contains('فاتورة FTR-100'));
        // حركة الدائن (الدفعة) — التاريخ بصيغة fmtDate بالشرطة المائلة.
        expect(csv, contains('دفعة 2026/11/05'));
        // سطور الملخص.
        expect(csv, contains('إجمالي الفواتير,200'));
        expect(csv, contains('إجمالي الدفعات,50'));
        expect(csv, contains('الرصيد الختامي,150'));
      },
    );

    test('كشف بلا حركات يبقى صالحاً بسطور الملخص صفر', () {
      final st = StatementBuilder.build(
        customerName: 'عميل بلا تعامل',
        docs: const [],
        currency: 'SAR',
      );
      final csv = StatementExportService.buildStatementCsv(st);
      expect(csv, contains('التاريخ,البيان,مدين,دائن,الرصيد'));
      expect(csv, contains('إجمالي الفواتير,0'));
      expect(csv, contains('إجمالي الدفعات,0'));
      expect(csv, contains('الرصيد الختامي,0'));
    });

    test('اسم عميل خطرن (بادئة =) يُطوّب ضد حقن صيغ CSV', () {
      final inv = _invoice(
        number: 'FTR-301',
        date: '2026-11-01T09:00:00.000',
        client: '=cmd|calc',
        grand: 100,
      );
      final st = StatementBuilder.build(
        customerName: '=cmd|calc',
        docs: [inv],
        currency: 'SAR',
      );
      final csv = StatementExportService.buildStatementCsv(st);
      // اسم العميل الخطرن يظهر مسبوقاً بـ ' داخل التطويب.
      expect(csv, contains("العميل,'=cmd|calc"));
    });
  });

  group('statementShareMessage', () {
    test('رسالة كاملة فيها العميل والملخص والرصيد الختامي', () {
      final inv = _invoice(
        number: 'FTR-200',
        date: '2026-11-10T09:00:00.000',
        client: 'محمد أحمد',
        grand: 500,
        paid: 100,
      );
      inv.payments.add(
        PaymentRecord(id: 1, dateIso: '2026-11-12T10:00:00.000', amount: 100),
      );
      final st = StatementBuilder.build(
        customerName: 'محمد أحمد',
        docs: [inv],
        currency: 'SAR',
      );
      final msg = statementShareMessage(st, orgName: 'متجر النور');
      expect(msg, contains('السلام عليكم محمد أحمد'));
      expect(msg, contains('كشف حسابكم'));
      expect(msg, contains('العملة: SAR'));
      expect(msg, contains('إجمالي الفواتير: 500'));
      expect(msg, contains('إجمالي المدفوع: 100'));
      expect(msg, contains('الرصيد الختامي: 400'));
      expect(msg, contains('يرجى تسوية الرصيد'));
      expect(msg, contains('متجر النور'));
    });

    test('رصيد صفري لا يضيف جملة التسوية', () {
      final inv = _invoice(
        number: 'FTR-201',
        date: '2026-11-10T09:00:00.000',
        client: 'عميل مسدد',
        grand: 300,
        paid: 300,
      );
      inv.payments.add(
        PaymentRecord(id: 1, dateIso: '2026-11-11T10:00:00.000', amount: 300),
      );
      final st = StatementBuilder.build(
        customerName: 'عميل مسدد',
        docs: [inv],
        currency: 'SAR',
      );
      final msg = statementShareMessage(st);
      expect(msg, contains('الرصيد الختامي: 0'));
      expect(msg, isNot(contains('يرجى تسوية الرصيد')));
    });

    test('اسم عميل فارغ يستخدم تحية عامة', () {
      final st = StatementBuilder.build(
        customerName: '',
        docs: const [],
        currency: '',
      );
      final msg = statementShareMessage(st);
      expect(msg, contains('السلام عليكم،'));
      expect(msg, isNot(contains('العملة:')));
    });
  });
}
