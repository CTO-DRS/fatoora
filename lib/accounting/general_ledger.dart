/// دفتر الأستاذ لحساب واحد: رصيد افتتاحي قبل الفترة، حركات برصيد جارٍ، وإجماليات
/// وإقفال. نقي بلا قاعدة بيانات ولا واجهات.
library;

import '../models/journal.dart';
import '../services/voucher_csv.dart';
import 'chart_of_accounts.dart';

class LedgerRow {
  const LedgerRow({
    required this.dateIso,
    required this.description,
    required this.debit,
    required this.credit,
    required this.balance,
    required this.sourceType,
    this.sourceId,
  });
  final String dateIso;
  final String description;
  final double debit;
  final double credit;

  /// الرصيد الجاري بعد الحركة، موجب = على الجهة الطبيعية للحساب.
  final double balance;
  final String sourceType;
  final int? sourceId;
}

class AccountLedger {
  const AccountLedger({
    required this.account,
    required this.normalSide,
    required this.currency,
    required this.opening,
    required this.rows,
    required this.totalDebit,
    required this.totalCredit,
  });

  final String account;
  final AccountNormalSide normalSide;
  final String currency;

  /// الرصيد قبل بداية الفترة (على الجهة الطبيعية).
  final double opening;
  final List<LedgerRow> rows;
  final double totalDebit;
  final double totalCredit;

  double get closing => rows.isEmpty ? opening : rows.last.balance;

  /// الإقفال بالمدين/الدائن: يتحقق أن opening + حركة الفترة = closing.
  double get periodMovement => normalSide == AccountNormalSide.debit
      ? totalDebit - totalCredit
      : totalCredit - totalDebit;

  /// اسم جهة الرصيد (مدين/دائن) لقيمة موقعة على الجهة الطبيعية.
  String sideOf(double signed) {
    if (signed.abs() < 0.005) return '';
    final natural = normalSide == AccountNormalSide.debit ? 'مدين' : 'دائن';
    final other = normalSide == AccountNormalSide.debit ? 'دائن' : 'مدين';
    return signed >= 0 ? natural : other;
  }

  static double _r(double v) => (v * 100).round() / 100;

  /// [entries] كل قيود الدفتر (أو ما يخص الحساب)؛ تُصفّى هنا بالحساب والعملة.
  /// [fromIso]/[toIso] شاملان بصيغة YYYY-MM-DD؛ ما قبل [fromIso] يدخل الافتتاحي.
  static AccountLedger build(
    List<JournalEntry> entries, {
    required String account,
    required AccountNormalSide normalSide,
    String currency = '',
    String? fromIso,
    String? toIso,
  }) {
    final key = normalizeCurrencyKey(currency);
    final mine =
        entries
            .where(
              (e) =>
                  e.account == account &&
                  normalizeCurrencyKey(e.currency) == key,
            )
            .toList()
          ..sort((a, b) {
            final c = a.dateIso.compareTo(b.dateIso);
            return c != 0 ? c : (a.id ?? 0).compareTo(b.id ?? 0);
          });
    double signed(JournalEntry e) => normalSide == AccountNormalSide.debit
        ? e.debit - e.credit
        : e.credit - e.debit;
    var opening = 0.0;
    var running = 0.0;
    var td = 0.0, tc = 0.0;
    final rows = <LedgerRow>[];
    for (final e in mine) {
      final d = e.dateIso.length >= 10 ? e.dateIso.substring(0, 10) : e.dateIso;
      if (fromIso != null && d.compareTo(fromIso) < 0) {
        opening += signed(e);
        running = opening;
        continue;
      }
      if (toIso != null && d.compareTo(toIso) > 0) continue;
      running += signed(e);
      td += e.debit;
      tc += e.credit;
      rows.add(
        LedgerRow(
          dateIso: d,
          description: e.description,
          debit: e.debit,
          credit: e.credit,
          balance: _r(running),
          sourceType: e.sourceType,
          sourceId: e.sourceId,
        ),
      );
    }
    return AccountLedger(
      account: account,
      normalSide: normalSide,
      currency: currency,
      opening: _r(opening),
      rows: rows,
      totalDebit: _r(td),
      totalCredit: _r(tc),
    );
  }

  /// العملات الموجودة لحساب معيّن (للاختيار)، الأكثر استخداماً أولاً.
  static List<String> currenciesOf(List<JournalEntry> entries, String account) {
    final count = <String, int>{};
    for (final e in entries) {
      if (e.account != account) continue;
      final k = normalizeCurrencyKey(e.currency);
      count[k] = (count[k] ?? 0) + 1;
    }
    final keys = count.keys.toList()
      ..sort((a, b) => count[b]!.compareTo(count[a]!));
    return keys;
  }

  String toCsv(String accountName) {
    final b = StringBuffer()
      ..write('${VoucherCsv.cell('كشف حساب أستاذ: $accountName')}\r\n')
      ..write('التاريخ,البيان,مدين,دائن,الرصيد,المصدر\r\n')
      ..write(
        '${VoucherCsv.cell('')},${VoucherCsv.cell('رصيد افتتاحي')},,,${opening.toStringAsFixed(2)},\r\n',
      );
    for (final r in rows) {
      b.write(
        '${r.dateIso},${VoucherCsv.cell(r.description)},'
        '${r.debit == 0 ? '' : r.debit.toStringAsFixed(2)},'
        '${r.credit == 0 ? '' : r.credit.toStringAsFixed(2)},'
        '${r.balance.toStringAsFixed(2)},${VoucherCsv.cell(r.sourceType)}\r\n',
      );
    }
    b.write(
      ',${VoucherCsv.cell('الإجمالي')},${totalDebit.toStringAsFixed(2)},'
      '${totalCredit.toStringAsFixed(2)},${closing.toStringAsFixed(2)},\r\n',
    );
    b.write(VoucherCsv.signature());
    return b.toString();
  }
}
