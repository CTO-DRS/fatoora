/// تقرير سندات القبض والصرف لفترة: إجماليات وصافي وتجميع بالطريقة والطرف والشهر.
/// نقي بلا Flutter. يحسب عملة واحدة فقط (لا يجمع عملات مختلفة).
library;

import '../models/payment.dart';
import '../models/payment_voucher.dart';
import '../models/receipt_voucher.dart';
import 'voucher_csv.dart';

class VoucherMonthRow {
  VoucherMonthRow(this.month);
  final String month; // YYYY-MM
  double receipts = 0;
  double payments = 0;
  double get net => receipts - payments;
}

class VoucherReport {
  VoucherReport._();

  DateTime? from;
  DateTime? to;
  String currency = '';
  int receiptCount = 0;
  int paymentCount = 0;
  double receiptsTotal = 0;
  double paymentsTotal = 0;

  /// سندات بعملة أخرى استُبعدت من الإجماليات.
  int otherCurrency = 0;
  final Map<PaymentMethod, double> receiptsByMethod = {};
  final Map<PaymentMethod, double> paymentsByMethod = {};
  final Map<String, double> byPayer = {};
  final Map<String, double> byPayee = {};
  final List<VoucherMonthRow> months = [];

  double get net => receiptsTotal - paymentsTotal;

  static bool _inRange(String iso, DateTime? from, DateTime? to) {
    final d = DateTime.tryParse(iso);
    if (d == null) return false;
    final day = DateTime(d.year, d.month, d.day);
    if (from != null &&
        day.isBefore(DateTime(from.year, from.month, from.day))) {
      return false;
    }
    if (to != null && day.isAfter(DateTime(to.year, to.month, to.day))) {
      return false;
    }
    return true;
  }

  static VoucherReport build({
    required List<ReceiptVoucher> receipts,
    required List<PaymentVoucher> payments,
    required String currency,
    DateTime? from,
    DateTime? to,
  }) {
    final r = VoucherReport._()
      ..from = from
      ..to = to
      ..currency = currency;
    final months = <String, VoucherMonthRow>{};
    VoucherMonthRow row(String iso) => months.putIfAbsent(
      iso.substring(0, 7),
      () => VoucherMonthRow(iso.substring(0, 7)),
    );
    for (final v in receipts) {
      if (!_inRange(v.dateIso, from, to)) continue;
      if (v.currency != currency) {
        r.otherCurrency++;
        continue;
      }
      r.receiptCount++;
      r.receiptsTotal += v.amount;
      r.receiptsByMethod[v.method] =
          (r.receiptsByMethod[v.method] ?? 0) + v.amount;
      final k = v.payerName.trim();
      r.byPayer[k] = (r.byPayer[k] ?? 0) + v.amount;
      row(v.dateIso).receipts += v.amount;
    }
    for (final v in payments) {
      if (!_inRange(v.dateIso, from, to)) continue;
      if (v.currency != currency) {
        r.otherCurrency++;
        continue;
      }
      r.paymentCount++;
      r.paymentsTotal += v.amount;
      r.paymentsByMethod[v.method] =
          (r.paymentsByMethod[v.method] ?? 0) + v.amount;
      final k = v.payeeName.trim();
      r.byPayee[k] = (r.byPayee[k] ?? 0) + v.amount;
      row(v.dateIso).payments += v.amount;
    }
    r.months.addAll(
      months.values.toList()..sort((a, b) => a.month.compareTo(b.month)),
    );
    return r;
  }

  /// أعلى [n] أطراف بالمبلغ (تنازلياً).
  static List<MapEntry<String, double>> top(
    Map<String, double> m, [
    int n = 5,
  ]) {
    final l = m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return l.take(n).toList();
  }

  /// CSV التقرير بأقسامه، بتوقيع العلامة في آخره.
  String toCsv() {
    String c(Object? v) => VoucherCsv.cell(v);
    final b = StringBuffer()
      ..write('تقرير السندات\r\n')
      ..write(
        '${c('من')},${c(from?.toIso8601String().substring(0, 10) ?? 'البداية')}\r\n',
      )
      ..write(
        '${c('إلى')},${c(to?.toIso8601String().substring(0, 10) ?? 'اليوم')}\r\n',
      )
      ..write('${c('العملة')},${c(currency)}\r\n\r\n')
      ..write('البند,العدد,المبلغ\r\n')
      ..write(
        '${c('سندات القبض')},$receiptCount,${receiptsTotal.toStringAsFixed(2)}\r\n',
      )
      ..write(
        '${c('سندات الصرف')},$paymentCount,${paymentsTotal.toStringAsFixed(2)}\r\n',
      )
      ..write('${c('الصافي')},,${net.toStringAsFixed(2)}\r\n\r\n')
      ..write('الشهر,قبض,صرف,صافي\r\n');
    for (final m in months) {
      b.write(
        '${m.month},${m.receipts.toStringAsFixed(2)},${m.payments.toStringAsFixed(2)},${m.net.toStringAsFixed(2)}\r\n',
      );
    }
    b.write('\r\nالطريقة,قبض,صرف\r\n');
    for (final m in PaymentMethod.values) {
      final a = receiptsByMethod[m] ?? 0;
      final p = paymentsByMethod[m] ?? 0;
      if (a == 0 && p == 0) continue;
      b.write(
        '${c(m.label)},${a.toStringAsFixed(2)},${p.toStringAsFixed(2)}\r\n',
      );
    }
    b.write('\r\nالدافعون (قبض),المبلغ\r\n');
    for (final e in top(byPayer, 50)) {
      b.write('${c(e.key)},${e.value.toStringAsFixed(2)}\r\n');
    }
    b.write('\r\nالمستفيدون (صرف),المبلغ\r\n');
    for (final e in top(byPayee, 50)) {
      b.write('${c(e.key)},${e.value.toStringAsFixed(2)}\r\n');
    }
    b.write(VoucherCsv.signature());
    return b.toString();
  }
}
