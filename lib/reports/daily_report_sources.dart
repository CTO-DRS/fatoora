import '../models/expense.dart';
import '../models/invoice.dart';
import '../commerce/store_time_zone.dart';
import 'daily_report.dart' show normalizeCurrencyKey;

/// يختار السجلات الملائمة للتقرير من قاعدة المتجر التي استدعاها المستخدم.
/// اختيار السجل قراءة فقط؛ لا يكتب إلى الفواتير أو المصروفات.
class DailyReportSourceSelector {
  const DailyReportSourceSelector._();

  static List<InvoiceDoc> salesInvoices({
    required Iterable<InvoiceDoc> invoices,
    required DateTime date,
    required String currency,
    required String defaultCurrency,
    String timeZoneId = StoreTimeZone.systemId,
  }) {
    final result = invoices.where((invoice) {
      return invoice.id != null &&
          invoice.docType == DocType.invoice &&
          !invoice.isDraft &&
          invoice.docStatus != DocStatus.cancelled &&
          StoreTimeZone.isIsoSameDay(invoice.dateIso, date, timeZoneId) &&
          _matchesCurrency(
            invoice.currency,
            currency: currency,
            defaultCurrency: defaultCurrency,
          );
    }).toList();
    result.sort((a, b) => a.date.compareTo(b.date));
    return result;
  }

  static List<ExpenseRecord> expenses({
    required Iterable<ExpenseRecord> expenses,
    required DateTime date,
    required String currency,
    required String defaultCurrency,
    String timeZoneId = StoreTimeZone.systemId,
  }) => expenses.where((expense) {
    return expense.id != null &&
        !expense.isEmpty &&
        StoreTimeZone.isIsoSameDay(expense.dateIso, date, timeZoneId) &&
        _matchesCurrency(
          expense.currency,
          currency: currency,
          defaultCurrency: defaultCurrency,
        );
  }).toList();

  static bool _matchesCurrency(
    String sourceCurrency, {
    required String currency,
    required String defaultCurrency,
  }) {
    final source = sourceCurrency.trim().isEmpty
        ? defaultCurrency
        : sourceCurrency;
    return normalizeCurrencyKey(source) == normalizeCurrencyKey(currency);
  }
}
